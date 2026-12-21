{#
Copyright (c) 2026-present Snowplow Analytics Ltd. All rights reserved.
This program is licensed to you under the Snowplow Personal and Academic License Version 1.0,
and you may not use this file except in compliance with the Snowplow Personal and Academic License Version 1.0.
You may obtain a copy of the Snowplow Personal and Academic License Version 1.0 at https://docs.snowplow.io/personal-and-academic-license-1.0/
#}

{# Drops only the exact allowlisted schemas created by Unified integration tests on Redshift,
   avoiding wildcard ILIKE pattern matching over unrelated schemas. #}
{% macro cleanup_redshift_ci() %}
  {% if not execute %}
    {{ return('') }}
  {% endif %}

  {% if target.type != 'redshift' %}
    {{ exceptions.raise_compiler_error("cleanup_redshift_ci only supports redshift targets, got '" ~ target.type ~ "'.") }}
  {% endif %}

  {% if target.schema is not defined or target.schema is none %}
    {{ exceptions.raise_compiler_error("cleanup_redshift_ci requires target.schema to be defined.") }}
  {% endif %}

  {% set base_schema = target.schema | string | trim %}
  {% set allowed_ci_schemas = ['gh_sp_unified_dbt_1', 'gh_sp_unified_dbt_2'] %}
  {% if base_schema not in allowed_ci_schemas %}
    {{ exceptions.raise_compiler_error("cleanup_redshift_ci only permits allowlisted CI schemas " ~ allowed_ci_schemas ~ ", got '" ~ base_schema ~ "'.") }}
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
    {% set drop_sql = 'DROP SCHEMA IF EXISTS "' ~ schema_name ~ '" CASCADE' %}
    {% do log("Dropping Redshift integration schema: " ~ schema_name, info=true) %}
    {% do run_query(drop_sql) %}
  {% endfor %}
{% endmacro %}
