-- Grain: 1 row = 1 payment (payment_id).
with

source as (
    select * from {{ source('postgres', 'payments') }}
)

select
    payment_id,
    order_id,
    amount,
    lower(trim(payment_method)) as payment_method,
    lower(trim(status)) as payment_status,
    created_at as paid_at
from source
