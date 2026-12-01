{#
Copyright (c) 2026-present Snowplow Analytics Ltd. All rights reserved.
This program is licensed to you under the Snowplow Personal and Academic License Version 1.0,
and you may not use this file except in compliance with the Snowplow Personal and Academic License Version 1.0.
You may obtain a copy of the Snowplow Personal and Academic License Version 1.0 at https://docs.snowplow.io/personal-and-academic-license-1.0/
#}

{# The four-batch fixture reaches March 2 on v1 and March 4 on the first v2 increment. #}
{% macro assert_upgrade_manifest(expected_day) %}
    {% set manifest = ref('snowplow_unified_incremental_manifest') %}
    {% if target.type == 'databricks' %}
        {% set relation = adapter.get_relation(database=manifest.database, schema=manifest.schema, identifier=manifest.identifier, needs_information=true) %}
        {% do log('Databricks manifest relation type: ' ~ (relation.type if relation is not none else 'missing'), info=true) %}
        {% set history = run_query('describe history ' ~ manifest ~ ' limit 6') %}
        {% for operation in history.columns['operation'].values() %}
            {% do log('Databricks manifest operation: ' ~ operation, info=true) %}
        {% endfor %}
    {% endif %}
    {% set query %}
        select model, cast(min(last_success) as date), count(*)
        from {{ manifest }}
        where model in ('snowplow_unified_views', 'snowplow_unified_sessions', 'snowplow_unified_users')
        group by model
        order by model
    {% endset %}
    {% set rows = run_query(query).rows %}
    {% for model, processed_day, row_count in rows %}
        {% do log(model ~ ' last processed ' ~ processed_day, info=true) %}
        {% if row_count != 1 or processed_day | string != expected_day %}
            {% do exceptions.raise_compiler_error('Expected one manifest entry for ' ~ model ~ ' on ' ~ expected_day ~ ', found ' ~ row_count ~ ' on ' ~ processed_day) %}
        {% endif %}
    {% endfor %}
    {% if rows | length != 3 %}
        {% do exceptions.raise_compiler_error('Expected manifest entries for views, sessions and users, found ' ~ rows | length) %}
    {% endif %}
{% endmacro %}
