{#
Copyright (c) 2023-present Snowplow Analytics Ltd. All rights reserved.
This program is licensed to you under the Snowplow Personal and Academic License Version 1.0,
and you may not use this file except in compliance with the Snowplow Personal and Academic License Version 1.0.
You may obtain a copy of the Snowplow Personal and Academic License Version 1.0 at https://docs.snowplow.io/personal-and-academic-license-1.0/
#}

{% macro get_batch_size() %}
  {# Wide event/expected CSVs stay at 100 rows to respect bind-param and SQL size limits;
     narrow static dimension and context seeds use larger batches to avoid dozens of slow INSERT commits. #}
  {%- set seed_name = model.get('name', '') if model is defined and model is mapping else '' -%}
  {%- if seed_name.startswith('snowplow_unified_dim_') -%}
    {%- if target.type == 'databricks' -%}
      {{ return(2500) }}
    {%- else -%}
      {{ return(1000) }}
    {%- endif -%}
  {%- elif seed_name in [
    'snowplow_unified_cwv',
    'snowplow_unified_spider_context',
    'snowplow_unified_yauaa_context',
    'snowplow_unified_ua_context',
    'snowplow_unified_session_context',
    'snowplow_unified_screen_view_event',
    'snowplow_unified_geolocation_context',
    'snowplow_unified_consent_preferences',
    'snowplow_unified_consent_cmp_visible'
  ] -%}
    {{ return(500) }}
  {%- else -%}
    {{ return(100) }}
  {%- endif -%}
{% endmacro %}
