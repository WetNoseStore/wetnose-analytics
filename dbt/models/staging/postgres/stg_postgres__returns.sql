-- Grain: 1 row = 1 return request (return_id).
with

source as (
    select * from {{ source('postgres', 'returns') }}
)

select
    return_id,
    order_id,
    order_item_id,
    quantity as returned_quantity,
    lower(trim(reason)) as return_reason,
    refund_amount,
    lower(trim(status)) as return_status,
    lower(trim(disposition)) as disposition,
    return_shipping_cost as return_shipping_cost_usd,
    return_handling_cost as return_handling_cost_usd,
    requested_at,
    {{ to_local_date('requested_at') }} as requested_date,
    refunded_at
from source
