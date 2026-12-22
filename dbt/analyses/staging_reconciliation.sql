-- Grain: 1 row = 1 file export or workbook tab.
-- What cleaning in staging removed: rows and dollars, source against model (D-061, D-064).
--   uv run dbt show --profiles-dir . --select staging_reconciliation --limit 100 --output json
-- Dollars: agent cost for tickets, ad spend for daily_spend; amounts set to null are not in staging_usd.
{%- set tables = [
    ('storage', 'support_tickets', 'agent_cost_usd'),
    ('storage', 'reviews', none),
    ('storage', 'crm_events', none),
    ('sheets', 'channels', none),
    ('sheets', 'daily_spend', 'spend_usd'),
    ('sheets', 'campaign_events', none),
] %}
{% for source_name, table_name, amount in tables %}
select
    '{{ table_name }}' as table_name,
    source_totals.row_count as source_rows,
    staging_totals.row_count as staging_rows,
    source_totals.row_count - staging_totals.row_count as removed_rows,
    source_totals.usd as source_usd,
    staging_totals.usd as staging_usd
from (
    select
        count(*) as row_count,
        {% if amount %}sum({{ text_to_number(amount) }}){% else %}cast(null as numeric){% endif %} as usd
    from {{ source(source_name, table_name) }}
) as source_totals
cross join (
    select
        count(*) as row_count,
        {% if amount %}sum({{ amount }}){% else %}cast(null as numeric){% endif %} as usd
    from {{ ref('stg_' ~ source_name ~ '__' ~ table_name) }}
) as staging_totals
{% if not loop.last %}union all{% endif %}
{% endfor %}
