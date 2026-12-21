{#- Adapter-specific SQL used by models. dev = DuckDB, prod = BigQuery. -#}

{#- Calendar date of a UTC timestamp in the reporting time zone. -#}
{% macro to_local_date(ts) -%}
    {{ return(adapter.dispatch('to_local_date')(ts)) }}
{%- endmacro %}

{% macro default__to_local_date(ts) -%}
    cast(timezone('{{ var("reporting_timezone") }}', {{ ts }}) as date)
{%- endmacro %}

{% macro bigquery__to_local_date(ts) -%}
    date({{ ts }}, '{{ var("reporting_timezone") }}')
{%- endmacro %}

{#- Whole days from start_date to end_date (dates). -#}
{% macro days_between(start_date, end_date) -%}
    {{ return(adapter.dispatch('days_between')(start_date, end_date)) }}
{%- endmacro %}

{% macro default__days_between(start_date, end_date) -%}
    date_diff('day', {{ start_date }}, {{ end_date }})
{%- endmacro %}

{% macro bigquery__days_between(start_date, end_date) -%}
    date_diff({{ end_date }}, {{ start_date }}, day)
{%- endmacro %}

{#- First day of the month of a date. -#}
{% macro month_start(d) -%}
    {{ return(adapter.dispatch('month_start')(d)) }}
{%- endmacro %}

{% macro default__month_start(d) -%}
    cast(date_trunc('month', {{ d }}) as date)
{%- endmacro %}

{% macro bigquery__month_start(d) -%}
    date_trunc({{ d }}, month)
{%- endmacro %}
