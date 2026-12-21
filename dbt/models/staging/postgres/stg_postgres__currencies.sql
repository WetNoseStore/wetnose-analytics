-- Grain: 1 row = 1 currency (currency_id).
with

source as (
    select * from {{ source('postgres', 'currencies') }}
)

select
    currency_id,
    upper(trim(code)) as currency_code,
    coalesce(is_base, false) as is_base
from source
