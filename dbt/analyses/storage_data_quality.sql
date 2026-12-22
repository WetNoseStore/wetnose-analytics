-- Grain: 1 row = 1 data quality check on the file exports (Supabase Storage).
-- Measured shares for docs/data-quality-report.md. Run from dbt/ (dbt show returns 5 rows without --limit):
--   uv run dbt show --profiles-dir . --select storage_data_quality --limit 100 --output json
-- Check = (source file, relation, name, population, defect): population = rows where the check applies,
-- affected = rows of the population with the defect.
-- affected_usd = agent cost of the affected tickets as recorded; checks overlap, do not add them up.
{%- set checks = [
    ('support_tickets', 'ticket_checks', 'duplicate_same_id', 'true', 'id_copy_number > 1'),
    ('support_tickets', 'ticket_checks', 'duplicate_new_id', 'id_copy_number = 1', 'is_repeat_with_new_id'),
    ('support_tickets', 'ticket_checks', 'created_at_missing', 'true', 'created_at_text is null'),
    ('support_tickets', 'ticket_checks', 'created_at_month_first', 'created_at_text is not null', "created_at_text like '__/__/____%'"),
    ('support_tickets', 'ticket_checks', 'created_at_not_parsed', 'created_at_text is not null', 'created_at is null'),
    ('support_tickets', 'ticket_checks', 'created_at_in_future', 'created_at is not null', 'created_at > loaded_at'),
    ('support_tickets', 'ticket_checks', 'order_id_missing', 'true', 'order_id is null'),
    ('support_tickets', 'ticket_checks', 'order_not_found', 'order_id is not null', 'found_order_id is null'),
    ('support_tickets', 'ticket_checks', 'user_not_found', 'true', 'found_user_id is null'),
    ('support_tickets', 'ticket_checks', 'user_differs_from_order', 'found_order_id is not null', 'user_id != order_customer_id'),
    ('support_tickets', 'ticket_checks', 'ticket_before_order', 'found_order_id is not null and created_at is not null', 'created_at < ordered_at'),
    ('support_tickets', 'ticket_checks', 'csat_missing', 'true', 'csat_text is null'),
    ('support_tickets', 'ticket_checks', 'csat_out_of_range', 'csat_text is not null', 'csat_score is null or csat_score not between 1 and 5'),
    ('support_tickets', 'ticket_checks', 'category_variant_spelling', 'issue_category is not null', "issue_category != replace(replace(lower(trim(issue_category)), ' ', '_'), '-', '_')"),
    ('support_tickets', 'ticket_checks', 'handle_minutes_missing', 'true', 'handle_minutes is null'),
    ('support_tickets', 'ticket_checks', 'agent_cost_missing', 'true', 'agent_cost_usd is null'),
    ('support_tickets', 'ticket_checks', 'handle_minutes_outlier', 'handle_minutes is not null', 'handle_minutes > 4 * usual_minutes'),
    ('reviews', 'review_checks', 'duplicate_same_id', 'true', 'id_copy_number > 1'),
    ('reviews', 'review_checks', 'duplicate_new_id', 'id_copy_number = 1', 'content_copy_number > 1'),
    ('reviews', 'review_checks', 'rating_missing', 'true', 'rating_text is null'),
    ('reviews', 'review_checks', 'rating_as_text', 'rating_text is not null', 'rating is null'),
    ('reviews', 'review_checks', 'rating_out_of_range', 'rating is not null', 'rating not between 1 and 5'),
    ('reviews', 'review_checks', 'text_missing', 'true', 'review_text is null'),
    ('reviews', 'review_checks', 'text_padded', 'review_text is not null', 'source_text != review_text'),
    ('reviews', 'review_checks', 'text_all_caps', 'review_text is not null', 'review_text = upper(review_text)'),
    ('reviews', 'review_checks', 'text_broken_encoding', 'review_text is not null', "review_text like '%â€%'"),
    ('reviews', 'review_checks', 'date_month_first', 'date_text is not null', "date_text like '__/__/____%'"),
    ('reviews', 'review_checks', 'date_not_parsed', 'true', 'reviewed_at is null'),
    ('reviews', 'review_checks', 'user_id_missing', 'true', 'user_id is null'),
    ('reviews', 'review_checks', 'order_not_found', 'true', 'found_order_id is null'),
    ('reviews', 'review_checks', 'user_differs_from_order', 'found_order_id is not null and user_id is not null', 'user_id != order_customer_id'),
    ('reviews', 'review_checks', 'product_not_in_order', 'found_order_id is not null and product_id is not null', 'not is_product_in_order'),
    ('reviews', 'review_checks', 'review_before_delivery', "delivered_at is not null and date_text not like '__/__/____%'", 'reviewed_at < delivered_at'),
    ('reviews', 'review_checks', 'ticket_not_found', 'ticket_id is not null', 'not is_ticket_found'),
    ('crm_events', 'crm_checks', 'duplicate_event_id', 'true', 'id_copy_number > 1'),
    ('crm_events', 'crm_checks', 'event_type_variant', 'true', 'source_event_type != event_type'),
    ('crm_events', 'crm_checks', 'event_type_unknown', 'true', 'not is_known_event_type'),
    ('crm_events', 'crm_checks', 'time_month_first', 'true', 'not has_seconds'),
    ('crm_events', 'crm_checks', 'time_not_parsed', 'true', 'event_at is null'),
    ('crm_events', 'crm_checks', 'user_id_missing', 'true', 'user_id is null'),
    ('crm_events', 'crm_checks', 'user_not_found', 'user_id is not null', 'found_user_id is null'),
    ('crm_events', 'crm_checks', 'related_order_not_found', 'related_order_id is not null', 'found_related_order_id is null'),
    ('crm_events', 'crm_checks', 'sent_before_signup', "event_type = 'sent' and found_user_id is not null", 'event_at < signed_up_at'),
    ('crm_events', 'crm_checks', 'event_without_send', "event_type != 'sent'", 'sent_at is null'),
    ('crm_events', 'crm_checks', 'event_before_send', "event_type != 'sent' and has_seconds and sent_has_seconds", 'event_at < sent_at'),
    ('crm_events', 'crm_checks', 'activity_after_bounce', "event_type in ('opened', 'clicked')", 'is_bounced'),
    ('crm_events', 'crm_checks', 'click_without_open', "event_type = 'clicked' and channel = 'email'", 'not is_opened'),
    ('crm_events', 'crm_checks', 'sent_after_unsubscribe', "event_type = 'sent' and user_id is not null", 'event_at > unsubscribed_at'),
    ('crm_events', 'crm_checks', 'open_within_10_seconds', "event_type = 'opened' and has_seconds and sent_has_seconds", 'event_at < sent_at + interval 10 second'),
    ('crm_events', 'crm_checks', 'open_within_45_seconds', "event_type = 'opened' and has_seconds and sent_has_seconds", 'event_at < sent_at + interval 45 second'),
    ('crm_events', 'crm_checks', 'attributed_order_not_found', 'attributed_order_id is not null', 'found_attributed_order_id is null'),
    ('crm_events', 'crm_checks', 'attributed_order_outside_48_hours', 'found_attributed_order_id is not null and has_seconds', 'attributed_ordered_at < event_at or attributed_ordered_at > event_at + interval 48 hour'),
] %}
with

orders as (
    select
        order_id,
        customer_id,
        ordered_at,
        delivered_at
    from {{ ref('stg_postgres__orders') }}
),

users as (
    select
        customer_id,
        signed_up_at
    from {{ ref('stg_postgres__users') }}
),

tickets as (
    select
        _source_row,
        _loaded_at as loaded_at,
        ticket_id,
        issue_category,
        contact_channel,
        reopen_count,
        nullif(trim(created_at), '') as created_at_text,
        {{ text_to_timestamp('created_at') }} as created_at,
        nullif(trim(csat_score), '') as csat_text,
        {{ try_cast('user_id', 'bigint') }} as user_id,
        {{ try_cast('order_id', 'bigint') }} as order_id,
        {{ try_cast('csat_score', 'numeric') }} as csat_score,
        {{ try_cast('handle_minutes', 'numeric') }} as handle_minutes,
        {{ try_cast('agent_cost_usd', 'numeric') }} as agent_cost_usd
    from {{ source('storage', 'support_tickets') }}
),

tickets_numbered as (
    select
        *,
        row_number() over (partition by ticket_id order by _source_row) as id_copy_number,
        lag(ticket_id) over (
            partition by user_id, order_id, issue_category, contact_channel, handle_minutes
            order by created_at, _source_row
        ) as previous_ticket_id,
        lag(created_at) over (
            partition by user_id, order_id, issue_category, contact_channel, handle_minutes
            order by created_at, _source_row
        ) as previous_created_at,
        avg(handle_minutes) over (partition by issue_category, contact_channel, reopen_count) as usual_minutes
    from tickets
),

ticket_checks as (
    select
        tickets.*,
        orders.order_id as found_order_id,
        orders.customer_id as order_customer_id,
        orders.ordered_at,
        users.customer_id as found_user_id,
        coalesce(
            tickets.previous_ticket_id != tickets.ticket_id
            and tickets.created_at <= tickets.previous_created_at + interval 5 second, false
        ) as is_repeat_with_new_id,
        tickets.agent_cost_usd as amount_usd
    from tickets_numbered as tickets
    left join orders on tickets.order_id = orders.order_id
    left join users on tickets.user_id = users.customer_id
),

reviews as (
    select
        _source_row,
        review_id,
        review_text as source_text,
        nullif(trim(review_text), '') as review_text,
        nullif(trim(rating), '') as rating_text,
        nullif(trim(review_date), '') as date_text,
        {{ text_to_timestamp('review_date') }} as reviewed_at,
        nullif(trim(ticket_id), '') as ticket_id,
        {{ try_cast('order_id', 'bigint') }} as order_id,
        {{ try_cast('user_id', 'bigint') }} as user_id,
        {{ try_cast('product_id', 'bigint') }} as product_id,
        {{ try_cast('rating', 'numeric') }} as rating
    from {{ source('storage', 'reviews') }}
),

order_products as (
    select distinct
        order_id,
        product_id
    from {{ ref('stg_postgres__order_items') }}
),

ticket_ids as (
    select distinct ticket_id from tickets
),

review_checks as (
    select
        reviews.*,
        row_number() over (partition by reviews.review_id order by reviews._source_row) as id_copy_number,
        row_number() over (
            partition by
                reviews.order_id, reviews.user_id, reviews.product_id,
                reviews.date_text, reviews.rating_text, reviews.source_text
            order by reviews._source_row
        ) as content_copy_number,
        orders.order_id as found_order_id,
        orders.customer_id as order_customer_id,
        orders.delivered_at,
        order_products.product_id is not null as is_product_in_order,
        ticket_ids.ticket_id is not null as is_ticket_found,
        cast(null as numeric) as amount_usd
    from reviews
    left join orders on reviews.order_id = orders.order_id
    left join order_products
        on reviews.order_id = order_products.order_id and reviews.product_id = order_products.product_id
    left join ticket_ids on reviews.ticket_id = ticket_ids.ticket_id
),

crm_typed as (
    select
        _source_row,
        event_id,
        message_id,
        channel,
        event_type as source_event_type,
        case
            when lower(trim(event_type)) in ('sent', 'send') then 'sent'
            when lower(trim(event_type)) in ('opened', 'open') then 'opened'
            when lower(trim(event_type)) in ('clicked', 'click') then 'clicked'
            when lower(trim(event_type)) in ('unsubscribed', 'unsubscribe', 'unsub') then 'unsubscribed'
            else lower(trim(event_type))
        end as event_type,
        {{ text_to_timestamp('event_time') }} as event_at,
        -- MM/DD/YYYY HH:MM values are rounded down to the minute
        event_time not like '__/__/____%' as has_seconds,
        {{ try_cast('user_id', 'bigint') }} as user_id,
        {{ try_cast('related_order_id', 'bigint') }} as related_order_id,
        {{ try_cast('attributed_order_id', 'bigint') }} as attributed_order_id,
        row_number() over (partition by event_id order by _source_row) as id_copy_number
    from {{ source('storage', 'crm_events') }}
),

-- 1 row = 1 message
messages as (
    select
        message_id,
        min(case when event_type = 'sent' then event_at end) as sent_at,
        min(case when event_type = 'sent' and has_seconds then 1 end) = 1 as sent_has_seconds,
        max(case when event_type = 'bounced' then 1 else 0 end) = 1 as is_bounced,
        max(case when event_type = 'opened' then 1 else 0 end) = 1 as is_opened
    from crm_typed
    where id_copy_number = 1
    group by message_id
),

unsubscribes as (
    select
        user_id,
        channel,
        min(event_at) as unsubscribed_at
    from crm_typed
    where event_type = 'unsubscribed' and user_id is not null
    group by user_id, channel
),

crm_checks as (
    select
        crm.*,
        crm.event_type in (
            'sent', 'opened', 'clicked', 'unsubscribed', 'bounced', 'spam_complaint'
        ) as is_known_event_type,
        users.customer_id as found_user_id,
        users.signed_up_at,
        related_orders.order_id as found_related_order_id,
        attributed_orders.order_id as found_attributed_order_id,
        attributed_orders.ordered_at as attributed_ordered_at,
        messages.sent_at,
        messages.sent_has_seconds,
        messages.is_bounced,
        messages.is_opened,
        unsubscribes.unsubscribed_at,
        cast(null as numeric) as amount_usd
    from crm_typed as crm
    left join messages on crm.message_id = messages.message_id
    left join users on crm.user_id = users.customer_id
    left join orders as related_orders on crm.related_order_id = related_orders.order_id
    left join orders as attributed_orders on crm.attributed_order_id = attributed_orders.order_id
    left join unsubscribes on crm.user_id = unsubscribes.user_id and crm.channel = unsubscribes.channel
),

results as (
    {% for source_file, relation, check_name, population, defect in checks %}
    select
        {{ loop.index }} as check_number,
        '{{ source_file }}' as source_file,
        '{{ check_name }}' as check_name,
        count(*) as population,
        count(case when {{ defect }} then 1 end) as affected,
        sum(case when {{ defect }} then amount_usd end) as affected_usd
    from {{ relation }}
    where {{ population }}
    {% if not loop.last %}union all{% endif %}
    {% endfor %}
)

select
    source_file,
    check_name,
    population,
    affected,
    round(100.0 * affected / nullif(population, 0), 2) as affected_pct,
    round(affected_usd, 2) as affected_usd
from results
order by check_number
