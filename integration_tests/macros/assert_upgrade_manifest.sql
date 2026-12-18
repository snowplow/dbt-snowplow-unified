{#
Copyright (c) 2026-present Snowplow Analytics Ltd. All rights reserved.
This program is licensed to you under the Snowplow Personal and Academic License Version 1.0,
and you may not use this file except in compliance with the Snowplow Personal and Academic License Version 1.0.
You may obtain a copy of the Snowplow Personal and Academic License Version 1.0 at https://docs.snowplow.io/personal-and-academic-license-1.0/
#}

{# Compare stored timestamps in SQL across all enabled snowplow_unified_incremental models so each adapter handles its native timestamp type. #}
{% macro assert_upgrade_manifest(expected_timestamp) %}
    {% set expected_models = snowplow_utils.get_enabled_snowplow_models('snowplow_unified') | sort %}
    {% if expected_models | length == 0 %}
        {% do exceptions.raise_compiler_error('No enabled snowplow_unified_incremental models resolved for manifest assertion.') %}
    {% endif %}

    {% set required_core_models = ['snowplow_unified_views', 'snowplow_unified_sessions', 'snowplow_unified_users', 'snowplow_unified_user_mapping'] %}
    {% for core_model in required_core_models %}
        {% if core_model not in expected_models %}
            {% do exceptions.raise_compiler_error('Expected core incremental model ' ~ core_model ~ ' to be enabled for manifest assertion.') %}
        {% endif %}
    {% endfor %}

    {% set query %}
        select
            model,
            min(last_success),
            max(last_success),
            count(*),
            count(last_success),
            case
                when min(last_success) = cast('{{ expected_timestamp }}' as {{ dbt.type_timestamp() }})
                 and max(last_success) = cast('{{ expected_timestamp }}' as {{ dbt.type_timestamp() }})
                then 1
                else 0
            end
        from {{ ref('snowplow_unified_incremental_manifest') }}
        where model in (
            {%- for model_name in expected_models -%}
                '{{ model_name }}'{% if not loop.last %}, {% endif %}
            {%- endfor -%}
        )
        group by model
        order by model
    {% endset %}

    {% set rows = run_query(query).rows %}
    {% set seen_models = [] %}
    {% for model, min_last_success, max_last_success, row_count, non_null_count, matches_expected in rows %}
        {% do seen_models.append(model) %}
        {% do log(model ~ ' last processed ' ~ min_last_success, info=true) %}
        {% if row_count != 1 or non_null_count != 1 or matches_expected != 1 %}
            {% do exceptions.raise_compiler_error(
                'Expected one non-null manifest entry for ' ~ model ~ ' at ' ~ expected_timestamp
                ~ ', found ' ~ row_count ~ ' row(s) (' ~ non_null_count ~ ' non-null) spanning '
                ~ min_last_success ~ ' .. ' ~ max_last_success
            ) %}
        {% endif %}
    {% endfor %}

    {% set missing_models = [] %}
    {% for model_name in expected_models %}
        {% if model_name not in seen_models %}
            {% do missing_models.append(model_name) %}
        {% endif %}
    {% endfor %}

    {% if missing_models | length > 0 %}
        {% do exceptions.raise_compiler_error(
            'Missing manifest entries for ' ~ (missing_models | length) ~ ' enabled model(s): ' ~ (missing_models | join(', '))
        ) %}
    {% endif %}

    {% do log('Verified all ' ~ (expected_models | length) ~ ' enabled manifest models at ' ~ expected_timestamp, info=true) %}
{% endmacro %}
