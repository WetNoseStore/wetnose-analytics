-- Grain: 1 row = 1 source order line (order_item_id), duplicates included.
with

source as (
    select * from {{ source('postgres', 'order_items') }}
)

select
    order_item_id,
    order_id,
    product_id,
    quantity,
    unit_price,
    unit_cost as unit_cost_usd
from source
