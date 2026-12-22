{#- Fails on text values that are filled in but come out as null after parsing (staging parses with try_cast).
    parser: date, timestamp, number, integer or rating, the same macros the staging models use. -#}
{% test parses_as(model, column_name, parser) %}
    {%- set parsed = {
        'date': text_to_date(column_name),
        'timestamp': text_to_timestamp(column_name),
        'number': text_to_number(column_name),
        'integer': try_cast(column_name, 'bigint'),
        'rating': text_to_rating(column_name),
    } %}
    select {{ column_name }}
    from {{ model }}
    where trim({{ column_name }}) != '' and {{ parsed[parser] }} is null
{% endtest %}
