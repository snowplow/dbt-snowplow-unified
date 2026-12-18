#!/bin/bash

# Expected input:
# -d (database) target database for dbt

while getopts 'd:' opt
do
  case $opt in
    d) DATABASE=$OPTARG
  esac
done

declare -a SUPPORTED_DATABASES=("bigquery" "postgres" "databricks" "redshift" "snowflake" "spark_iceberg")

# set to lower case
DATABASE="$(echo $DATABASE | tr '[:upper:]' '[:lower:]')"

if [[ $DATABASE == "all" ]]; then
  DATABASES=( "${SUPPORTED_DATABASES[@]}" )
else
  DATABASES=($DATABASE)
fi

# Stage all source tables once after seeding; subsequent phases only rebuild
# source models whose SQL switches based on vars (events_stg, and on
# postgres/redshift page_view_context_stg when CWV toggles).
stage_all_sources() {
  dbt run --select path:models/source --vars "$1" --target "$db"
}

stage_dynamic_sources() {
  local vars="$1"
  local include_page_view="${2:-false}"
  if [[ "$include_page_view" == "true" && ( "$db" == "postgres" || "$db" == "redshift" ) ]]; then
    dbt run --select snowplow_unified_events_stg snowplow_unified_page_view_context_stg --vars "$vars" --target "$db"
  else
    dbt run --select snowplow_unified_events_stg --vars "$vars" --target "$db"
  fi
}

# Run package models only, avoiding rebuilding static expected_stg, actual,
# source, and late-enabled-context harness models on intermediate phases.
run_pkg_models() {
  dbt run --exclude path:models/source path:models/expected path:models/actual test_late_enabled_contexts "$@"
}

for db in "${DATABASES[@]}"; do

  echo "Snowplow unified integration tests: Seeding data"
  dbt seed --full-refresh --target "$db" || exit 1

  if [[ $db == "spark_iceberg" ]]; then
    echo "Snowplow unified integration tests: Generate Spark catalog"
    # Catalog metadata does not render the nested Jinja in the fixture's atomic schema variable.
    catalog_vars=$(dbt --quiet ls --target "$db" --resource-type seed --select snowplow_unified_events --output json --output-keys schema |
      python -c 'import json, sys; print(json.dumps({"snowplow__atomic_schema": json.load(sys.stdin)["schema"]}))') || exit 1
    # Exercise source/model database consistency without compiling unbuilt models.
    dbt docs generate --no-compile --target "$db" --vars "$catalog_vars" || exit 1
  fi

  stage_all_sources '{snowplow__enable_cwv: false}' || exit 1

  echo "Snowplow unified integration tests: Try run without data"
  run_pkg_models --full-refresh --vars '{snowplow__allow_refresh: true, snowplow__backfill_limit_days: 1, snowplow__enable_cwv: false, snowplow__start_date: 2010-01-01}' --target "$db" || exit 1

  echo "Snowplow unified integration tests: Try run without data for browser_context_2 only enabled"
  # Browser context flags only affect the events -> views chain.
  run_pkg_models --full-refresh --select +snowplow_unified_views --vars '{snowplow__allow_refresh: true, snowplow__enable_browser_context: false, snowplow__enable_browser_context_2: true, snowplow__backfill_limit_days: 1, snowplow__enable_cwv: false, snowplow__start_date: 2010-01-01}' --target "$db" || exit 1

  echo "Snowplow unified integration tests: Try run without data for browser_context_2 and browser_context enabled"
  run_pkg_models --full-refresh --select +snowplow_unified_views --vars '{snowplow__allow_refresh: true, snowplow__enable_browser_context: true, snowplow__enable_browser_context_2: true, snowplow__backfill_limit_days: 1, snowplow__enable_cwv: false, snowplow__start_date: 2010-01-01}' --target "$db" || exit 1

  echo "Snowplow unified integration tests: Conversions"
  run_pkg_models --full-refresh --select +snowplow_unified_conversions --vars '{snowplow__allow_refresh: true, snowplow__backfill_limit_days: 220, snowplow__enable_cwv: false, snowplow__enable_conversions: true}' --target "$db" || exit 1

  echo "Snowplow unified integration tests: Late enabled contexts"
  dbt run --full-refresh --select +test_late_enabled_contexts --exclude path:models/source --vars '{snowplow__allow_refresh: true, snowplow__backfill_limit_days: 220, snowplow__enable_cwv: false, snowplow__enable_mobile_context: false, snowplow__enable_geolocation_context: false, snowplow__enable_application_context: false, snowplow__enable_screen_context: false, snowplow__enable_app_errors: false, snowplow__enable_deep_link_context: false, snowplow__enable_iab: false, snowplow__enable_ua: false, snowplow__enable_browser_context: false, snowplow__enable_browser_context_2: false, snowplow__enable_consent: false}' --target "$db" || exit 1

  dbt run --select +test_late_enabled_contexts --exclude path:models/source --vars '{snowplow__allow_refresh: true, snowplow__backfill_limit_days: 250, snowplow__enable_cwv: false}' --target "$db" || exit 1
  echo "Snowplow unified integration tests: Late enabled contexts test passed"

  echo "Snowplow unified integration tests: Execute models (all contexts except for cwv) - run 1/3"
  if [[ "${REQUIRE_V1_BOOTSTRAP:-false}" == "true" ]]; then
    if [[ -z "${DBT_INITIAL_RUN:-}" || ! -x "${DBT_INITIAL_RUN}" ]]; then
      echo "ERROR: REQUIRE_V1_BOOTSTRAP=true but DBT_INITIAL_RUN is unset or not executable."
      exit 1
    fi
    initial_version=$("${DBT_INITIAL_RUN}" --version 2>&1 || true)
    if ! echo "$initial_version" | grep -Eq "installed:[[:space:]]*1\." || echo "$initial_version" | grep -Eq "^dbt 2\."; then
      echo "ERROR: Expected DBT_INITIAL_RUN to be dbt Core 1.x, got:"
      echo "$initial_version"
      exit 1
    fi
  fi

  # The v2 jobs resume from a manifest and derived tables built with dbt v1.
  "${DBT_INITIAL_RUN:-dbt}" run --exclude path:models/source path:models/expected path:models/actual test_late_enabled_contexts --full-refresh --vars '{snowplow__allow_refresh: true, snowplow__backfill_limit_days: 243, snowplow__enable_cwv: false}' --target "$db" || exit 1
  if [[ -n "${DBT_INITIAL_RUN:-}" ]]; then
    dbt run-operation assert_upgrade_manifest --args '{"expected_timestamp":"2021-03-02 23:57:07.557"}' --vars '{snowplow__enable_cwv: false}' --target "$db" || exit 1
  fi

  echo "Snowplow unified integration tests: Execute models (all contexts except for cwv) - run 2/3"
  run_pkg_models --vars '{snowplow__enable_cwv: false}' --target "$db" || exit 1
  if [[ -n "${DBT_INITIAL_RUN:-}" ]]; then
    dbt run-operation assert_upgrade_manifest --args '{"expected_timestamp":"2021-03-04 22:59:29.753"}' --vars '{snowplow__enable_cwv: false}' --target "$db" || exit 1
  fi

  # Final incremental idempotency run also builds expected_stg and actual models once right before dbt test.
  echo "Snowplow unified integration tests: Execute models (all contexts except for cwv) - run 3/3"
  dbt run --exclude path:models/source test_late_enabled_contexts --vars '{snowplow__enable_cwv: false}' --target "$db" || exit 1
  if [[ -n "${DBT_INITIAL_RUN:-}" ]]; then
    dbt run-operation assert_upgrade_manifest --args '{"expected_timestamp":"2021-03-04 22:59:29.753"}' --vars '{snowplow__enable_cwv: false}' --target "$db" || exit 1
  fi

  echo "Snowplow unified integration tests: Test models"
  dbt test --exclude snowplow_unified_web_vital_measurements snowplow_unified_web_vital_measurements_actual snowplow_unified_web_vital_events_this_run snowplow_unified_views_mobile_screen_engagement_actual test_name:not_null --vars '{store_failures: true}' --target "$db" || exit 1

  echo "Snowplow unified integration tests: All non-CWV tests passed"

  echo "Snowplow unified integration tests - Core Web Vitals: Execute models"
  stage_dynamic_sources '{snowplow__enable_cwv: true}' true || exit 1
  dbt run --select +snowplow_unified_web_vital_measurements_actual snowplow_unified_web_vital_measurements_expected_stg --exclude path:models/source --full-refresh --vars '{snowplow__allow_refresh: true, snowplow__start_date: "2023-03-01", snowplow__backfill_limit_days: 50, snowplow__cwv_days_to_measure: 99999, snowplow__enable_mobile: false, snowplow__enable_mobile_context: false, snowplow__enable_geolocation_context: false, snowplow__enable_application_context: false, snowplow__enable_screen_context: false, snowplow__enable_app_errors: false, snowplow__enable_deep_link_context: false, snowplow__enable_ua: false, snowplow__enable_browser_context: false, snowplow__enable_browser_context_2: false, snowplow__enable_consent: false}' --target "$db" || exit 1
  dbt test --select snowplow_unified_web_vital_measurements_actual --vars '{store_failures: true}' --target "$db" || exit 1

  echo "Snowplow unified integration tests: Execute web (all web contexts except for cwv)"
  stage_dynamic_sources '{snowplow__enable_cwv: false}' true || exit 1
  run_pkg_models --full-refresh --select +snowplow_unified_users --vars '{snowplow__allow_refresh: true, snowplow__backfill_limit_days: 9999, snowplow__enable_mobile: false, snowplow__enable_mobile_context: false, snowplow__enable_geolocation_context: false, snowplow__enable_application_context: false, snowplow__enable_screen_context: false, snowplow__enable_app_errors: false, snowplow__enable_deep_link_context: false, snowplow__enable_cwv: false}' --target "$db" || exit 1

  echo "Snowplow unified integration tests: Execute mobile (all mobile contexts)"
  run_pkg_models --full-refresh --select +snowplow_unified_users --vars '{snowplow__allow_refresh: true, snowplow__backfill_limit_days: 9999, snowplow__enable_web: false, snowplow__enable_iab: false, snowplow__enable_ua: false, snowplow__enable_browser_context: false, snowplow__enable_browser_context_2: false, snowplow__enable_consent: false, snowplow__enable_cwv: false}' --target "$db" || exit 1

  echo "Snowplow unified integration tests: All CWV tests passed"

  echo "Snowplow unified integration tests: Test mobile screen engagement"
  stage_dynamic_sources '{snowplow__enable_cwv: false, snowplow__enable_screen_summary_context: true}' false || exit 1
  dbt run --select +snowplow_unified_views_mobile_screen_engagement_actual snowplow_unified_views_mobile_screen_engagement_expected_stg --exclude path:models/source --full-refresh --vars '{snowplow__allow_refresh: true, snowplow__start_date: "2023-12-19", snowplow__backfill_limit_days: 50, snowplow__enable_cwv: false, snowplow__enable_screen_summary_context: true, snowplow__enable_ua: false, snowplow__enable_iab: false, snowplow__enable_web: false, snowplow__enable_browser_context: false, snowplow__enable_browser_context_2: false, snowplow__enable_consent: false, snowplow__enable_yauaa: false, snowplow__enable_geolocation_context: false, snowplow__enable_deep_link_context: false, snowplow__enable_app_errors: false}' --target "$db" || exit 1
  dbt test --select snowplow_unified_views_mobile_screen_engagement_actual --vars '{snowplow__enable_screen_summary_context: true, snowplow__enable_web: false, snowplow__enable_cwv: false, snowplow__enable_ua: false, snowplow__enable_iab: false, snowplow__enable_browser_context: false, snowplow__enable_browser_context_2: false, snowplow__enable_consent: false, snowplow__enable_yauaa: false, snowplow__enable_geolocation_context: false, snowplow__enable_deep_link_context: false, snowplow__enable_app_errors: false, store_failures: true}' --target "$db" || exit 1

  echo "Snowplow unified integration tests: Mobile screen engagement tests passed"

done
