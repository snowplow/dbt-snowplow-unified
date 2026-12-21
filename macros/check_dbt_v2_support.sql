{#
Copyright (c) 2026-present Snowplow Analytics Ltd. All rights reserved.
This program is licensed to you under the Snowplow Personal and Academic License Version 1.0,
and you may not use this file except in compliance with the Snowplow Personal and Academic License Version 1.0.
You may obtain a copy of the Snowplow Personal and Academic License Version 1.0 at https://docs.snowplow.io/personal-and-academic-license-1.0/
#}

{% macro check_dbt_v2_support(manifest_relation=none) %}
  {{ return(adapter.dispatch('check_dbt_v2_support', 'snowplow_unified')(manifest_relation)) }}
{% endmacro %}

{% macro default__check_dbt_v2_support(manifest_relation=none) %}

  {# Skip during parsing so ref(...) stays visible to dbt's dependency resolver without evaluating placeholder relations. #}
  {% if not execute %}
    {{ return('') }}
  {% endif %}

  {% set dbt_major_version = dbt_version.split('.')[0] | int %}

  {% if dbt_major_version < 2 %}
    {{ return('') }}
  {% endif %}

  {% set supported_v2_warehouses = ['snowflake', 'bigquery', 'databricks', 'redshift'] %}
  {% set target_type = (target.type if target.type is defined and target.type is not none else '') | string | trim | lower %}

  {% if target_type not in supported_v2_warehouses %}
    {{ exceptions.raise_compiler_error(
      "Snowplow Error: dbt v2 (Fusion) is not currently supported by snowplow_unified on '"
      ~ (target_type if target_type else 'unknown')
      ~ "'. Supported warehouses on dbt v2 are Snowflake, BigQuery, Databricks (Unity Catalog only), and Redshift. "
      ~ "Please run snowplow_unified on dbt Core 1.x for '"
      ~ (target_type if target_type else 'unknown')
      ~ "'."
    ) }}
  {% endif %}

  {% if target_type == 'databricks' %}
    {% if target.catalog is defined and target.catalog is not none and (target.catalog | string | trim) != '' %}
      {% set raw_target_catalog = target.catalog %}
    {% elif target.database is defined and target.database is not none %}
      {% set raw_target_catalog = target.database %}
    {% else %}
      {% set raw_target_catalog = '' %}
    {% endif %}

    {% set target_catalog = raw_target_catalog | string | trim | replace('`', '') | replace('"', '') | replace("'", '') | trim | lower %}
    {% set raw_source_catalog = var('snowplow__databricks_catalog', 'hive_metastore') %}
    {% set source_catalog = (raw_source_catalog if raw_source_catalog is defined and raw_source_catalog is not none else '') | string | trim | replace('`', '') | replace('"', '') | replace("'", '') | trim | lower %}
    {% set unsupported_catalogs = ['', 'none', 'null', 'hive_metastore', 'spark_catalog'] %}

    {% if target_catalog in unsupported_catalogs or source_catalog in unsupported_catalogs %}
      {{ exceptions.raise_compiler_error(
        "Snowplow Error: dbt v2 (Fusion) is only supported on Databricks with Unity Catalog in snowplow_unified "
        ~ "(legacy hive_metastore and spark_catalog are not supported on dbt v2 due to incremental manifest lookup limitations). "
        ~ "Detected target catalog '" ~ (target_catalog if target_catalog else 'unset')
        ~ "' and var('snowplow__databricks_catalog')='" ~ (source_catalog if source_catalog else 'unset') ~ "'. "
        ~ "To use dbt v2 on Databricks, migrate to Unity Catalog and set both `catalog` in your Databricks profile and `snowplow__databricks_catalog` in dbt_project.yml to your Unity Catalog name. "
        ~ "If you are using legacy hive_metastore or spark_catalog, please continue running snowplow_unified on dbt Core 1.x."
      ) }}
    {% endif %}

    {# Validate the resolved destination catalog of the incremental manifest and all enabled non-ephemeral
       snowplow_unified models, catching model-level +database overrides or custom generate_database_name
       macros routing relations to legacy catalogs. #}
    {% set invalid_model_catalogs = [] %}

    {% if manifest_relation is not none %}
      {% set raw_manifest_catalog = manifest_relation.database if manifest_relation.database is defined and manifest_relation.database is not none else '' %}
      {% set manifest_catalog = raw_manifest_catalog | string | trim | replace('`', '') | replace('"', '') | replace("'", '') | trim | lower %}
      {% if manifest_catalog in unsupported_catalogs %}
        {% do invalid_model_catalogs.append('snowplow_unified_incremental_manifest (' ~ (manifest_catalog if manifest_catalog else 'unset') ~ ')') %}
      {% endif %}
    {% endif %}

    {% if graph is defined and graph.nodes is defined %}
      {% for node in graph.nodes.values() | selectattr("resource_type", "equalto", "model") %}
        {% if node.package_name == 'snowplow_unified' and node.config.enabled and node.config.materialized != 'ephemeral' %}
          {% set raw_node_catalog = node.database if node.database is defined and node.database is not none else '' %}
          {% set node_catalog = raw_node_catalog | string | trim | replace('`', '') | replace('"', '') | replace("'", '') | trim | lower %}
          {% if node_catalog in unsupported_catalogs %}
            {% set entry = node.name ~ ' (' ~ (node_catalog if node_catalog else 'unset') ~ ')' %}
            {% if entry not in invalid_model_catalogs %}
              {% do invalid_model_catalogs.append(entry) %}
            {% endif %}
          {% endif %}
        {% endif %}
      {% endfor %}
    {% endif %}

    {% if invalid_model_catalogs | length > 0 %}
      {{ exceptions.raise_compiler_error(
        "Snowplow Error: dbt v2 (Fusion) is only supported on Databricks with Unity Catalog in snowplow_unified "
        ~ "(legacy hive_metastore and spark_catalog are not supported on dbt v2 due to incremental manifest lookup limitations). "
        ~ "One or more enabled snowplow_unified models resolve to an unsupported catalog: "
        ~ (invalid_model_catalogs | sort | join(', ')) ~ ". "
        ~ "Update any model-level `+database` overrides or custom `generate_database_name` logic to resolve to a Unity Catalog name, "
        ~ "or continue running snowplow_unified on dbt Core 1.x."
      ) }}
    {% endif %}
  {% endif %}

  {{ return('') }}

{% endmacro %}
