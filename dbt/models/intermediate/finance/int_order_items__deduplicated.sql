-- Grain: 1 row = 1 valid order line (order_item_id).
-- A repeated product within an order is not a duplicate by itself: customers buy the same SKU on
-- several lines, and those lines are part of orders.items_amount. A line is a duplicate only when it
-- repeats an earlier product and takes the running total above the order header (D-041).
with

order_items as (
    select * from {{ ref('stg_postgres__order_items') }}
),

orders as (
    select * from {{ ref('stg_postgres__orders') }}
),

sequenced as (
    select
        order_items.*,
        orders.items_amount,
        row_number() over (
            partition by order_items.order_id, order_items.product_id
            order by order_items.order_item_id
        ) as product_line_number,
        sum(order_items.unit_price * order_items.quantity) over (
            partition by order_items.order_id
            order by order_items.order_item_id
        ) as running_amount
    from order_items
    left join orders on order_items.order_id = orders.order_id
)

select
    order_item_id,
    order_id,
    product_id,
    quantity,
    unit_price,
    unit_cost_usd
from sequenced
where
    product_line_number = 1
    or running_amount <= items_amount + 0.01
