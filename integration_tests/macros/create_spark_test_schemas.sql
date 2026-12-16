{#
Copyright (c) 2026-present Snowplow Analytics Ltd. All rights reserved.
This program is licensed to you under the Snowplow Personal and Academic License Version 1.0,
and you may not use this file except in compliance with the Snowplow Personal and Academic License Version 1.0.
You may obtain a copy of the Snowplow Personal and Academic License Version 1.0 at https://docs.snowplow.io/personal-and-academic-license-1.0/
#}

{% macro create_spark_test_schemas() %}
  {# dbt seed lists model relations before the first model run, and parallel dbt test
     writes to _dbt_test__audit; pre-creating namespaces prevents Glue races/missing-db errors. #}
  {% set schemas = graph.nodes.values() | map(attribute='schema') | list %}
  {% set required_schemas = [target.schema, target.schema ~ '_dbt_test__audit'] + schemas %}
  {% for schema in required_schemas | unique | sort %}
    {% if schema == target.schema or schema.startswith(target.schema ~ '_') %}
      {% do adapter.create_schema(api.Relation.create(schema=schema)) %}
    {% endif %}
  {% endfor %}
{% endmacro %}
