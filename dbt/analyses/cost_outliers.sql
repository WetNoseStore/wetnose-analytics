-- Grain: 1 row = 1 price, cost or weight field.
-- Are there unusually large or small values among the inputs of CM2?
-- Run from dbt/: uv run dbt show --profiles-dir . --select cost_outliers --limit 100 --output json
-- Usual value = median of comparable rows:
--   prices, unit costs, return labels: same product
--   shipping: same fulfillment center, state, number of parcels and weight band
--   shipped weight: same weight band of the ordered items
--   packing: same number of units; payment fee: same payment method and order size
-- Outlier = above 4 times the usual value (as for ad spend, D-064) or below a quarter of it.
-- Valid orders without bulk orders (D-057) and without duplicate lines (D-041).
with

orders as (
    select
        orders.*,
        fct_orders.payment_method
    from {{ ref('stg_postgres__orders') }} as orders
    inner join {{ ref('fct_orders') }} as fct_orders on orders.order_id = fct_orders.order_id
    where fct_orders.is_valid_order and not fct_orders.is_bulk_order
),

lines as (
    select
        items.*,
        products.weight_lb
    from {{ ref('int_order_items__deduplicated') }} as items
    inner join orders on items.order_id = orders.order_id
    left join {{ ref('stg_postgres__products') }} as products on items.product_id = products.product_id
),

order_lines as (
    select
        order_id,
        sum(quantity) as units,
        sum(quantity * weight_lb) as items_weight_lb
    from lines
    group by order_id
),

-- rejected requests cost nothing (D-032)
returned_lines as (
    select
        returns.*,
        lines.product_id
    from {{ ref('stg_postgres__returns') }} as returns
    inner join lines on returns.order_item_id = lines.order_item_id
    where returns.return_status != 'rejected'
),

-- a band is about 1.6 times wide: ln * 2 rounded to a whole number
measured as (
    select
        'unit_price' as field,
        cast(product_id as {{ dbt.type_string() }}) as peer_group,
        unit_price as amount
    from lines
    union all
    select
        'unit_cost' as field,
        cast(product_id as {{ dbt.type_string() }}) as peer_group,
        unit_cost_usd as amount
    from lines
    union all
    select
        'unit_cost_to_price' as field,
        'all' as peer_group,
        unit_cost_usd / nullif(unit_price, 0) as amount
    from lines
    union all
    select
        'shipped_weight_lb' as field,
        cast(round(2 * ln(1 + order_lines.items_weight_lb)) as {{ dbt.type_string() }}) as peer_group,
        orders.shipped_weight_lb as amount
    from orders
    left join order_lines on orders.order_id = order_lines.order_id
    union all
    select
        'shipping_cost' as field,
        concat(
            cast(warehouse_id as {{ dbt.type_string() }}), '|',
            coalesce(shipping_state, '?'), '|',
            cast(parcel_count as {{ dbt.type_string() }}), '|',
            cast(round(2 * ln(1 + shipped_weight_lb)) as {{ dbt.type_string() }})
        ) as peer_group,
        shipping_cost_usd as amount
    from orders
    union all
    select
        'fulfillment_cost' as field,
        cast(order_lines.units as {{ dbt.type_string() }}) as peer_group,
        orders.fulfillment_cost_usd as amount
    from orders
    left join order_lines on orders.order_id = order_lines.order_id
    union all
    select
        'payment_fee' as field,
        concat(
            payment_method, '|',
            cast(round(2 * ln(1 + total_amount)) as {{ dbt.type_string() }})
        ) as peer_group,
        payment_fee_usd as amount
    from orders
    union all
    select
        'return_shipping_cost' as field,
        cast(product_id as {{ dbt.type_string() }}) as peer_group,
        -- 0 = no label paid by the store, a valid value
        nullif(return_shipping_cost_usd, 0) as amount
    from returned_lines
    union all
    select
        'return_handling_cost' as field,
        'all' as peer_group,
        nullif(return_handling_cost_usd, 0) as amount
    from returned_lines
),

ranked as (
    select
        *,
        row_number() over (partition by field order by amount) as field_rank,
        count(*) over (partition by field) as field_rows,
        row_number() over (partition by field, peer_group order by amount) as peer_rank,
        count(*) over (partition by field, peer_group) as peer_rows
    from measured
    where amount is not null
),

compared as (
    select
        *,
        -- with fewer than 5 comparable rows the median says little
        case
            when peer_rows >= 5
                then max(case when peer_rank = ceil(peer_rows / 2.0) then amount end)
                    over (partition by field, peer_group)
        end as usual_amount
    from ranked
)

select
    field,
    count(*) as filled_rows,
    count(case when usual_amount is null then 1 end) as not_compared,
    count(case when amount < 0 then 1 end) as negative,
    count(case when amount = 0 then 1 end) as zero,
    round(min(amount), 2) as minimum,
    round(max(case when field_rank = ceil(field_rows / 2.0) then amount end), 2) as median,
    round(max(case when field_rank = ceil(field_rows * 0.99) then amount end), 2) as p99,
    round(max(amount), 2) as maximum,
    round(max(amount / nullif(usual_amount, 0)), 2) as max_to_usual,
    count(case when amount > 2 * usual_amount then 1 end) as above_2x,
    count(case when amount > 4 * usual_amount then 1 end) as above_4x,
    count(case when amount > 0 and amount < usual_amount / 4 then 1 end) as below_quarter,
    round(
        sum(case when amount > 4 * usual_amount then amount - usual_amount else 0 end), 2
    ) as above_4x_excess
from compared
group by field
order by field
