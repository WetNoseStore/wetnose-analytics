-- Grain: 1 row = 1 subscription (subscription_id).
with

source as (
    select * from {{ source('postgres', 'subscriptions') }}
)

select
    subscription_id,
    user_id as customer_id,
    product_id,
    quantity,
    frequency_days,
    discount_pct,
    lower(trim(status)) as subscription_status,
    started_at,
    paused_at,
    cancelled_at,
    next_order_date,
    resume_date,
    -- 'Too Expensive', 'TOO_EXPENSIVE', 'too-expensive' -> 'too_expensive'
    nullif(replace(replace(lower(trim(cancel_reason)), '-', '_'), ' ', '_'), '') as cancel_reason
from source
