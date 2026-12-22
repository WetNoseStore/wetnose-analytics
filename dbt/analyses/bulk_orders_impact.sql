-- Grain: 1 row = bulk or regular valid orders.
-- What bulk orders (a line of 25 units or more, a quantity error) would do to order value and margin.
-- Amounts as recorded, before fct_orders sets them to null (D-057).
select
    is_bulk_order,
    count(*) as orders,
    count(distinct customer_id) as customers,
    round(sum(gmv_usd), 2) as gmv_usd,
    round(sum(net_revenue_usd), 2) as net_revenue_usd,
    round(avg(net_revenue_usd), 2) as aov_usd,
    round(sum(refunds_usd), 2) as refunds_usd,
    -- orders with missing costs have no CM2 and are left out of both CM2 columns
    round(sum(cm2_usd), 2) as cm2_usd,
    round(avg(cm2_usd), 2) as cm2_per_order_usd,
    round(100.0 * count(case when cm2_usd < 0 then 1 end) / nullif(count(cm2_usd), 0), 1) as unprofitable_pct
from {{ ref('int_orders__economics') }}
where is_valid_order
group by is_bulk_order
order by is_bulk_order
