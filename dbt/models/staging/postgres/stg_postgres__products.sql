-- Grain: 1 row = 1 product (product_id).
with

source as (
    select * from {{ source('postgres', 'products') }}
)

select
    product_id,
    category_id,
    upper(trim(sku)) as sku,
    name as product_name,
    lower(trim(pet_type)) as pet_type,
    price as list_price_usd,
    cost_price as unit_cost_usd,
    weight_lb,
    created_at
from source
