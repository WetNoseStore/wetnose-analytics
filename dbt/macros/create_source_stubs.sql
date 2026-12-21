{#-
  Creates every declared source as an empty table with the column types from its YAML.
  Lets CI build all models (`dbt build --empty`) and generate docs without warehouse access.
  DuckDB only; existing tables are left untouched.

  Usage: dbt run-operation create_source_stubs
-#}
{% macro create_source_stubs() %}
    {% if target.type != 'duckdb' %}
        {{ exceptions.raise_compiler_error("create_source_stubs runs on DuckDB targets only") }}
    {% endif %}

    {% for node in graph.sources.values() %}
        {% set columns = node.columns.values() | list %}
        {% if columns | length == 0 %}
            {{ exceptions.raise_compiler_error("Source " ~ node.source_name ~ "." ~ node.name ~ " has no columns declared") }}
        {% endif %}
        {% set column_ddl = [] %}
        {% for column in columns %}
            {% if not column.data_type %}
                {{ exceptions.raise_compiler_error("Column " ~ node.name ~ "." ~ column.name ~ " has no data_type") }}
            {% endif %}
            {% do column_ddl.append(adapter.quote(column.name) ~ " " ~ column.data_type) %}
        {% endfor %}
        {% do run_query("create schema if not exists " ~ node.schema) %}
        {% do run_query("create table if not exists " ~ node.schema ~ "." ~ node.identifier ~ " (" ~ column_ddl | join(", ") ~ ")") %}
    {% endfor %}
    {{ log("Created stubs for " ~ graph.sources | length ~ " sources", info=true) }}
{% endmacro %}
