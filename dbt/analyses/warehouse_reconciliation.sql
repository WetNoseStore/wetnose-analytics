-- Grain: 1 row = 1 metric.
-- Control totals of the built models. Run on both warehouses after loading the same data, results must match:
--   uv run dbt --quiet show --profiles-dir . --target dev --select warehouse_reconciliation --limit 100
--   uv run dbt --quiet show --profiles-dir . --target prod --select warehouse_reconciliation --limit 100
-- Known difference: orders dated in the future at first load (D-052), snapshots start on different days.
{%- set metrics = [
    ('orders', 'fct_orders', 'count(*)'),
    ('orders_distinct', 'fct_orders', 'count(distinct order_id)'),
    ('orders_valid', 'fct_orders', 'sum(case when is_valid_order then 1 else 0 end)'),
    ('orders_invalid_date', 'fct_orders', 'sum(case when has_invalid_date then 1 else 0 end)'),
    ('orders_bulk', 'fct_orders', 'sum(case when is_bulk_order then 1 else 0 end)'),
    ('orders_late', 'fct_orders', 'sum(case when is_late then 1 else 0 end)'),
    ('orders_without_cm2', 'fct_orders', 'sum(case when cm2_usd is null then 1 else 0 end)'),
    ('order_date_days', 'fct_orders', 'count(distinct order_date)'),
    ('gmv_usd', 'fct_orders', 'sum(gmv_usd)'),
    ('net_revenue_usd', 'fct_orders', 'sum(net_revenue_usd)'),
    ('refunds_usd', 'fct_orders', 'sum(refunds_usd)'),
    ('cm1_usd', 'fct_orders', 'sum(cm1_usd)'),
    ('cm2_usd', 'fct_orders', 'sum(cm2_usd)'),
    ('users', 'dim_customers', 'count(*)'),
    ('customers', 'dim_customers', 'sum(case when is_customer then 1 else 0 end)'),
    ('customers_active', 'dim_customers', 'sum(case when is_active then 1 else 0 end)'),
    ('customers_lapsed', 'dim_customers', 'sum(case when lapsed_at is not null then 1 else 0 end)'),
    ('customers_repeat', 'dim_customers', 'count(second_order_date)'),
    ('support_tickets', 'stg_storage__support_tickets', 'count(*)'),
    ('reviews', 'stg_storage__reviews', 'count(*)'),
    ('reviews_rating_total', 'stg_storage__reviews', 'sum(rating)'),
    ('crm_events', 'stg_storage__crm_events', 'count(*)'),
    ('ad_spend_rows', 'stg_sheets__daily_spend', 'count(*)'),
    ('ad_spend_usd', 'stg_sheets__daily_spend', 'sum(spend_usd)'),
] %}
{% for metric, model, expression in metrics %}
select
    {{ loop.index }} as metric_order,
    '{{ metric }}' as metric,
    round(cast({{ expression }} as numeric), 2) as metric_value
from {{ ref(model) }}
{% if not loop.last %}union all{% endif %}
{% endfor %}
order by metric_order
