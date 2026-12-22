-- Grain: 1 row = 1 support ticket (ticket_id).
-- order_id is kept as recorded: some orders do not exist, the warn test in the YAML counts them (D-065).
with

source as (
    select * from {{ source('storage', 'support_tickets') }}
),

typed as (
    select
        _source_row,
        {{ try_cast('ticket_id', 'bigint') }} as ticket_id,
        {{ try_cast('user_id', 'bigint') }} as customer_id,
        {{ try_cast('order_id', 'bigint') }} as order_id,
        replace(replace(lower(trim(issue_category)), ' ', '_'), '-', '_') as issue_category,
        lower(trim(contact_channel)) as contact_channel,
        {{ try_cast('csat_score', 'numeric') }} as csat_score,
        {{ try_cast('handle_minutes', 'numeric') }} as handle_minutes,
        {{ try_cast('reopen_count', 'bigint') }} as reopen_count,
        {{ text_to_number('agent_cost_usd') }} as agent_cost_usd,
        {{ text_to_timestamp('created_at') }} as created_at,
        {{ text_to_local_date('created_at') }} as created_date
    from source
),

id_copies as (
    select
        *,
        row_number() over (partition by ticket_id order by _source_row) as id_copy_number
    from typed
),

content_copies as (
    select
        *,
        lag(created_at) over (
            partition by customer_id, order_id, issue_category, contact_channel, handle_minutes
            order by created_at, _source_row
        ) as previous_created_at
    from id_copies
    where id_copy_number = 1
),

deduplicated as (
    select
        *,
        -- a ticket left open: more than 4 times the usual time for its category, channel and reopen count
        coalesce(
            handle_minutes > 4 * avg(handle_minutes) over (
                partition by issue_category, contact_channel, reopen_count
            ), false
        ) as is_handle_time_outlier
    from content_copies
    -- the same ticket exported again under a new ID within 5 seconds
    where
        previous_created_at is null
        or created_at is null
        or created_at > previous_created_at + interval 5 second
)

select
    ticket_id,
    customer_id,
    order_id,
    issue_category,
    contact_channel,
    case when csat_score between 1 and 5 then csat_score end as csat_score,
    -- cost follows handling time, so both are unknown for an outlier
    case when not is_handle_time_outlier then handle_minutes end as handle_minutes,
    case when not is_handle_time_outlier then agent_cost_usd end as agent_cost_usd,
    is_handle_time_outlier,
    reopen_count,
    created_at,
    created_date
from deduplicated
