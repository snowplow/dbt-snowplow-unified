{#
Copyright (c) 2026-present Snowplow Analytics Ltd. All rights reserved.
This program is licensed to you under the Snowplow Personal and Academic License Version 1.0,
and you may not use this file except in compliance with the Snowplow Personal and Academic License Version 1.0.
You may obtain a copy of the Snowplow Personal and Academic License Version 1.0 at https://docs.snowplow.io/personal-and-academic-license-1.0/
#}

{% macro create_spark_test_schemas() %}
  {# dbt seed lists model relations before the first model run; Glue requires those schemas to exist. #}
  {% set schemas = graph.nodes.values() | map(attribute='schema') | list %}
  {% for schema in ([target.schema] + schemas) | unique | sort %}
    {% if schema == target.schema or schema.startswith(target.schema ~ '_') %}
      {% do adapter.create_schema(api.Relation.create(schema=schema)) %}
    {% endif %}
  {% endfor %}
{% endmacro %}
