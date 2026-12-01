{#
Copyright (c) 2026-present Snowplow Analytics Ltd. All rights reserved.
This program is licensed to you under the Snowplow Personal and Academic License Version 1.0,
and you may not use this file except in compliance with the Snowplow Personal and Academic License Version 1.0.
You may obtain a copy of the Snowplow Personal and Academic License Version 1.0 at https://docs.snowplow.io/personal-and-academic-license-1.0/
#}

{# Compare stored timestamps in SQL so each adapter handles its native timestamp type. #}
{% macro assert_upgrade_manifest(expected_timestamp) %}
    {% set query %}
        select
            model,
            min(last_success),
            count(*),
            case when min(last_success) = cast('{{ expected_timestamp }}' as {{ dbt.type_timestamp() }}) then 1 else 0 end
        from {{ ref('snowplow_unified_incremental_manifest') }}
        where model in ('snowplow_unified_views', 'snowplow_unified_sessions', 'snowplow_unified_users')
        group by model
        order by model
    {% endset %}
    {% set rows = run_query(query).rows %}
    {% for model, last_success, row_count, matches_expected in rows %}
        {% do log(model ~ ' last processed ' ~ last_success, info=true) %}
        {% if row_count != 1 or matches_expected != 1 %}
            {% do exceptions.raise_compiler_error('Expected one manifest entry for ' ~ model ~ ' at ' ~ expected_timestamp ~ ', found ' ~ row_count ~ ' at ' ~ last_success) %}
        {% endif %}
    {% endfor %}
    {% if rows | length != 3 %}
        {% do exceptions.raise_compiler_error('Expected manifest entries for views, sessions and users, found ' ~ rows | length) %}
    {% endif %}
{% endmacro %}
