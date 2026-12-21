-- Grain: 1 row = 1 promo code (promo_code_id).
with

source as (
    select * from {{ source('postgres', 'promo_codes') }}
)

select
    promo_code_id,
    upper(trim(code)) as promo_code,
    -- source values are `percentage` / `fixed_amount`; mapped to the short codes used downstream
    case lower(trim(discount_type))
        when 'percentage' then 'percent'
        when 'fixed_amount' then 'fixed'
        else lower(trim(discount_type))
    end as discount_type,
    discount_value,
    min_order_amount as min_order_amount_usd,
    start_date as valid_from,
    end_date as valid_to
from source
