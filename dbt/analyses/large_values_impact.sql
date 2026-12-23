-- Grain: 1 row = 1 scenario.
-- Do the EDA findings on margin depend on a few very large values?
-- Run from dbt/: uv run dbt show --profiles-dir . --select large_values_impact --limit 100 --output json
-- as_recorded: valid orders with known CM2, as in the EDA.
-- costs_capped: shipping, packing, fee and return logistics above their 99th percentile are set to it.
-- without_extreme_cm2: the 1% of orders with the highest CM2 and the 1% with the lowest are left out.
{%- set capped_costs = ['shipping_cost_usd', 'fulfillment_cost_usd', 'payment_fee_usd', 'return_logistics_usd'] %}
{%- set scenarios = [
    ('1. as_recorded', 'cm2_usd', 'true'),
    ('2. costs_capped', 'capped_cm2_usd', 'true'),
    ('3. without_extreme_cm2', 'cm2_usd', 'cm2_rank > 0.01 * orders and cm2_rank <= 0.99 * orders'),
] %}
with

ranked as (
    select
        orders.*,
        warehouses.warehouse_code,
        customers.acquisition_channel,
        customers.first_order_date,
        row_number() over (order by orders.cm2_usd, orders.order_id) as cm2_rank,
        {%- for cost in capped_costs %}
        row_number() over (order by orders.{{ cost }}, orders.order_id) as {{ cost }}_rank,
        {%- endfor %}
        count(*) over () as orders
    from {{ ref('fct_orders') }} as orders
    left join {{ ref('stg_postgres__warehouses') }} as warehouses
        on orders.warehouse_id = warehouses.warehouse_id
    left join {{ ref('dim_customers') }} as customers on orders.customer_id = customers.customer_id
    where orders.is_valid_order and orders.cm2_usd is not null
),

caps as (
    select
        {%- for cost in capped_costs %}
        max(case when {{ cost }}_rank = ceil(0.99 * orders) then {{ cost }} end) as {{ cost }}_cap{{ ',' if not loop.last }}
        {%- endfor %}
    from ranked
),

capped as (
    select
        ranked.*,
        ranked.cm2_usd
        {%- for cost in capped_costs %}
        + greatest(ranked.{{ cost }} - caps.{{ cost }}_cap, 0)
        {%- endfor %} as capped_cm2_usd
    from ranked
    cross join caps
),

scenarios as (
    {%- for scenario, cm2, population in scenarios %}
    select
        '{{ scenario }}' as scenario,
        {{ cm2 }} as cm2,
        refunds_usd > 0 as is_refunded,
        warehouse_code = 'TX-CENTRAL' as is_tx_central,
        order_month,
        has_invalid_date,
        acquisition_channel,
        first_order_date,
        {{ days_between('first_order_date', 'order_date') }} as days_since_first_order
    from capped
    where {{ population }}
    {%- if not loop.last %}
    union all
    {%- endif %}
    {%- endfor %}
)

select
    scenario,
    count(*) as orders,
    round(avg(cm2), 2) as cm2_per_order,
    round(100.0 * avg(case when cm2 < 0 then 1 else 0 end), 1) as unprofitable_pct,
    round(100.0 * avg(case when is_tx_central then case when cm2 < 0 then 1 else 0 end end), 1)
        as tx_central_unprofitable_pct,
    round(-sum(case when cm2 < 0 then cm2 else 0 end), 0) as loss_usd,
    round(
        100.0 * sum(case when cm2 < 0 and is_refunded then cm2 else 0 end)
        / nullif(sum(case when cm2 < 0 then cm2 else 0 end), 0), 1
    ) as refunded_share_of_loss_pct,
    -- August-November, the comparable months of both years
    round(
        100.0 * sum(case when order_month between '2026-08-01' and '2026-11-01' then cm2 else 0 end)
        / nullif(sum(case when order_month between '2025-08-01' and '2025-11-01' then cm2 else 0 end), 0) - 100, 1
    ) as cm2_growth_pct,
    round(avg(case when order_month = '2026-10-01' then cm2 end), 2) as cm2_per_order_2026_10,
    round(avg(case when order_month = '2026-11-01' then cm2 end), 2) as cm2_per_order_2026_11,
    -- customers with 180 days of history; numerator of CM2 / CAC in the EDA, section 7
    {%- for channel in ['google', 'instagram', 'tiktok'] %}
    round(sum(
        case
            when
                acquisition_channel = '{{ channel }}'
                and first_order_date between '2025-07-01' and '2026-05-31'
                and not has_invalid_date
                and days_since_first_order between 0 and 180
                then cm2
            else 0
        end
    ), 0) as {{ channel }}_cm2_180d{{ ',' if not loop.last }}
    {%- endfor %}
from scenarios
group by scenario
order by scenario
