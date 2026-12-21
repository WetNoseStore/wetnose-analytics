-- Grain: 1 row = 1 order status (status_id).
with

source as (
    select * from {{ source('postgres', 'order_statuses') }}
)

select
    status_id,
    lower(trim(code)) as order_status
from source
