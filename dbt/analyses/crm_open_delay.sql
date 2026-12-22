-- Grain: 1 row = 1 range of the delay between sending an email and opening it.
-- Evidence for the automated-open threshold (D-059): automated opens come within seconds of the send.
-- Only events with seconds in both times; MM/DD/YYYY HH:MM values are too coarse.
with

events as (
    select distinct
        event_id,
        message_id,
        lower(trim(event_type)) as event_type,
        {{ text_to_timestamp('event_time') }} as event_at
    from {{ source('storage', 'crm_events') }}
    where channel = 'email' and event_time not like '__/__/____%'
),

sends as (
    select
        message_id,
        min(event_at) as sent_at
    from events
    where event_type in ('sent', 'send')
    group by message_id
),

opens as (
    select
        case
            when events.event_at < sends.sent_at then '00 before send'
            when events.event_at < sends.sent_at + interval 5 second then '01 under 5 s'
            when events.event_at < sends.sent_at + interval 10 second then '02 5-10 s'
            when events.event_at < sends.sent_at + interval 20 second then '03 10-20 s'
            when events.event_at < sends.sent_at + interval 30 second then '04 20-30 s'
            when events.event_at < sends.sent_at + interval 41 second then '05 30-40 s'
            when events.event_at < sends.sent_at + interval 60 second then '06 41-60 s'
            when events.event_at < sends.sent_at + interval 2 minute then '07 1-2 min'
            when events.event_at < sends.sent_at + interval 5 minute then '08 2-5 min'
            when events.event_at < sends.sent_at + interval 60 minute then '09 5-60 min'
            when events.event_at < sends.sent_at + interval 24 hour then '10 1-24 h'
            else '11 over 24 h'
        end as open_delay
    from events
    inner join sends on events.message_id = sends.message_id
    where events.event_type in ('opened', 'open')
)

select
    open_delay,
    count(*) as opens,
    round(100.0 * count(*) / sum(count(*)) over (), 2) as opens_pct
from opens
group by open_delay
order by open_delay
