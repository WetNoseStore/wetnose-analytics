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

{#- Cast that returns null instead of failing. -#}
{% macro try_cast(expression, type) -%}
    {{ return(adapter.dispatch('try_cast')(expression, type)) }}
{%- endmacro %}

{% macro default__try_cast(expression, type) -%}
    try_cast({{ expression }} as {{ type }})
{%- endmacro %}

{% macro bigquery__try_cast(expression, type) -%}
    safe_cast({{ expression }} as {{ type }})
{%- endmacro %}

{#- Text date or time in ISO or MM/DD/YYYY form as YYYY-MM-DD[ HH:MM[:SS]]. -#}
{% macro iso_text(column) -%}
    case
        when {{ column }} like '__/__/____%'
            then
                substr({{ column }}, 7, 4) || '-' || substr({{ column }}, 1, 2) || '-'
                || substr({{ column }}, 4, 2) || substr({{ column }}, 11)
        else replace(replace({{ column }}, 'T', ' '), 'Z', '')
    end
{%- endmacro %}

{#- Text date to date; null when it cannot be parsed. -#}
{% macro text_to_date(column) -%}
    {{ try_cast('substr(' ~ iso_text(column) ~ ', 1, 10)', 'date') }}
{%- endmacro %}

{#- Text time without an offset to a UTC timestamp (D-062); missing hours or seconds become 0. -#}
{% macro text_to_timestamp(column) -%}
    {%- set iso = iso_text(column) -%}
    {%- set type = 'timestamp' if target.type == 'bigquery' else 'timestamptz' -%}
    {{ try_cast('(' ~ iso ~ ") || substr(' 00:00:00', length(" ~ iso ~ ") - 9) || '+00:00'", type) }}
{%- endmacro %}

{#- New York calendar date of a text time. A value without a time of day is already a calendar date:
    read as midnight UTC it would move to the previous day. -#}
{% macro text_to_local_date(column) -%}
    case
        when length({{ column }}) > 10 then {{ to_local_date(text_to_timestamp(column)) }}
        else {{ text_to_date(column) }}
    end
{%- endmacro %}

{#- Text amount to a number: "$1,234.50" is 1234.50; null when it cannot be parsed. -#}
{% macro text_to_number(column) -%}
    {{ try_cast("replace(replace(trim(" ~ column ~ "), '$', ''), ',', '')", 'numeric') }}
{%- endmacro %}

{#- Rating given as a number ("5", "5 stars", "3/5"), a word ("five") or stars ("★★★★★"). -#}
{% macro text_to_rating(column) -%}
    case lower(trim({{ column }}))
        when 'one' then 1
        when 'two' then 2
        when 'three' then 3
        when 'four' then 4
        when 'five' then 5
        when '★' then 1
        when '★★' then 2
        when '★★★' then 3
        when '★★★★' then 4
        when '★★★★★' then 5
        else {{ try_cast("regexp_extract(trim(" ~ column ~ "), '^-?[0-9]+[.]?[0-9]*')", 'numeric') }}
    end
{%- endmacro %}
