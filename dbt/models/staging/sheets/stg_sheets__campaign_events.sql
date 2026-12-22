-- Grain: 1 row = 1 campaign event (event_date, channel_id, campaign, campaign_event).
select
    {{ text_to_date('date') }} as event_date,
    {{ try_cast('channel_id', 'bigint') }} as channel_id,
    nullif(replace(lower(trim(campaign)), '-', '_'), '') as campaign,
    lower(trim(event)) as campaign_event,
    nullif(trim(reason), '') as event_reason
from {{ source('sheets', 'campaign_events') }}
