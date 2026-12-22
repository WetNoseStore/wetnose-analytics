-- Grain: 1 row = 1 email or SMS event (event_id).
with

source as (
    select * from {{ source('storage', 'crm_events') }}
),

typed as (
    select
        _source_row,
        event_id,
        message_id,
        {{ try_cast('user_id', 'bigint') }} as customer_id,
        case
            when lower(trim(event_type)) in ('sent', 'send') then 'sent'
            when lower(trim(event_type)) in ('opened', 'open') then 'opened'
            when lower(trim(event_type)) in ('clicked', 'click') then 'clicked'
            when lower(trim(event_type)) in ('unsubscribed', 'unsubscribe', 'unsub') then 'unsubscribed'
            else lower(trim(event_type))
        end as event_type,
        lower(trim(channel)) as message_channel,
        lower(trim(campaign_type)) as campaign_type,
        lower(trim(campaign_name)) as campaign_name,
        {{ try_cast('related_order_id', 'bigint') }} as related_order_id,
        {{ try_cast('subscription_id', 'bigint') }} as subscription_id,
        nullif(upper(trim(promo_code)), '') as promo_code,
        {{ try_cast('attributed_order_id', 'bigint') }} as attributed_order_id,
        {{ text_to_timestamp('event_time') }} as event_at,
        {{ text_to_local_date('event_time') }} as event_date,
        -- MM/DD/YYYY HH:MM values are rounded down to the minute
        length(event_time) > 16 as has_seconds
    from source
),

deduplicated as (
    select
        *,
        row_number() over (partition by event_id order by _source_row) as id_copy_number
    from typed
)

select
    event_id,
    message_id,
    -- some opens and clicks arrive without a customer: taken from the send of the same message
    coalesce(
        customer_id,
        max(case when event_type = 'sent' then customer_id end) over (partition by message_id)
    ) as customer_id,
    event_type,
    message_channel,
    campaign_type,
    campaign_name,
    related_order_id,
    subscription_id,
    promo_code,
    attributed_order_id,
    event_at,
    event_date,
    has_seconds
from deduplicated
where id_copy_number = 1
