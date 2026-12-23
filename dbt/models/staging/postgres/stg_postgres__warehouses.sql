-- Grain: 1 row = 1 fulfillment center (warehouse_id).
with

source as (
    select * from {{ source('postgres', 'warehouses') }}
)

select
    warehouse_id,
    upper(trim(code)) as warehouse_code,
    nullif(upper(trim(province_state)), '') as warehouse_state
from source
