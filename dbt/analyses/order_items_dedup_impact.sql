-- Grain: 1 row = all valid orders.
-- Effect of D-041: what GMV and CM2 were when every repeated product line was dropped (D-031).
-- Amounts as recorded, bulk orders included (D-057).
with

items as (
    select
        *,
        row_number() over (partition by order_id, product_id order by order_item_id) as product_line_number
    from {{ ref('int_order_items__deduplicated') }}
),

restocked as (
    select
        order_item_id,
        sum(returned_quantity) as restocked_quantity
    from {{ ref('stg_postgres__returns') }}
    where disposition = 'restocked'
    group by order_item_id
),

-- valid lines that the old rule removed; their restocked units were not credited to COGS either
restored as (
    select
        items.order_id,
        sum(items.unit_price * items.quantity) as gmv_usd,
        sum(
            items.unit_price * items.quantity
            - items.unit_cost_usd * (items.quantity - coalesce(restocked.restocked_quantity, 0))
        ) as cm2_usd
    from items
    left join restocked on items.order_item_id = restocked.order_item_id
    where items.product_line_number > 1
    group by items.order_id
),

totals as (
    select
        count(*) as valid_orders,
        count(restored.order_id) as affected_orders,
        sum(orders.gmv_usd) as gmv_usd,
        sum(orders.cm1_usd) as cm1_usd,
        sum(orders.cm2_usd) as cm2_usd,
        sum(orders.gmv_usd - coalesce(restored.gmv_usd, 0)) as gmv_before_usd,
        -- null cm2 (missing costs) stays excluded on both sides
        sum(orders.cm2_usd - coalesce(restored.cm2_usd, 0)) as cm2_before_usd
    from {{ ref('int_orders__economics') }} as orders
    left join restored on orders.order_id = restored.order_id
    where orders.is_valid_order
)

select
    valid_orders,
    affected_orders,
    round(gmv_usd, 2) as gmv_usd,
    round(cm1_usd, 2) as cm1_usd,
    round(cm2_usd, 2) as cm2_usd,
    round(gmv_before_usd, 2) as gmv_before_usd,
    round(cm2_before_usd, 2) as cm2_before_usd,
    round(100 * (1 - gmv_before_usd / gmv_usd), 1) as gmv_understated_pct,
    round(100 * (1 - cm2_before_usd / cm2_usd), 1) as cm2_understated_pct
from totals
