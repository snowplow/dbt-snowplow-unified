{#
Copyright (c) 2026-present Snowplow Analytics Ltd. All rights reserved.
This program is licensed to you under the Snowplow Personal and Academic License Version 1.0,
and you may not use this file except in compliance with the Snowplow Personal and Academic License Version 1.0.
You may obtain a copy of the Snowplow Personal and Academic License Version 1.0 at https://docs.snowplow.io/personal-and-academic-license-1.0/
#}

{# Drops only the exact catalog-qualified schemas created by Unified integration tests on Databricks Unity Catalog. #}
{% macro cleanup_databricks_uc_ci() %}
  {% if target.type != 'databricks' %}
    {{ exceptions.raise_compiler_error("cleanup_databricks_uc_ci only supports databricks targets, got '" ~ target.type ~ "'.") }}
  {% endif %}

  {% if target.catalog is defined and target.catalog is not none and (target.catalog | string | trim) != '' %}
    {% set raw_catalog = target.catalog %}
  {% elif target.database is defined and target.database is not none %}
    {% set raw_catalog = target.database %}
  {% else %}
    {% set raw_catalog = '' %}
  {% endif %}

  {% set catalog = raw_catalog | string | trim | replace('`', '') | replace('"', '') | trim %}
  {% set catalog_lower = catalog | lower %}
  {% if catalog_lower in ['', 'none', 'hive_metastore', 'spark_catalog'] %}
    {{ exceptions.raise_compiler_error("cleanup_databricks_uc_ci requires a Unity Catalog target catalog, got '" ~ (catalog if catalog else 'unset') ~ "'.") }}
  {% endif %}

  {% set base_schema = (target.schema | string | trim | replace('`', '') | replace('"', '') | trim) %}
  {% if base_schema == '' %}
    {{ exceptions.raise_compiler_error("cleanup_databricks_uc_ci requires a non-empty target.schema.") }}
  {% endif %}

  {% set schemas_to_drop = [
    base_schema,
    base_schema ~ '_snplw_unified_int_tests',
    base_schema ~ '_snowplow_manifest',
    base_schema ~ '_scratch',
    base_schema ~ '_derived',
    base_schema ~ '_dbt_test__audit'
  ] %}

  {% for schema_name in schemas_to_drop %}
    {% set drop_sql = "DROP SCHEMA IF EXISTS `" ~ catalog ~ "`.`" ~ schema_name ~ "` CASCADE" %}
    {% do log("Dropping UC integration schema: " ~ catalog ~ "." ~ schema_name, info=true) %}
    {% do run_query(drop_sql) %}
  {% endfor %}
{% endmacro %}
