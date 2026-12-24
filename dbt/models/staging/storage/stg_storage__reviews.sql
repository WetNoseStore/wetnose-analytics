-- Grain: 1 row = 1 review (review_id).
-- The review text can contain names or addresses and is not selected.
-- order_id is kept as recorded: some orders do not exist, the warn test in the YAML counts them (D-065).
with

-- not named source: the export has a column source, and BigQuery would read it as the whole row
reviews as (
    select * from {{ source('storage', 'reviews') }}
),

typed as (
    select
        _source_row,
        review_text,
        rating as rating_text,
        review_date as review_date_text,
        {{ try_cast('review_id', 'bigint') }} as review_id,
        {{ try_cast('order_id', 'bigint') }} as order_id,
        {{ try_cast('user_id', 'bigint') }} as customer_id,
        {{ try_cast('product_id', 'bigint') }} as product_id,
        {{ try_cast('ticket_id', 'bigint') }} as ticket_id,
        {{ text_to_rating('rating') }} as rating,
        coalesce(trim(review_text) != '', false) as has_review_text,
        lower(trim(source)) as review_source,
        {{ try_cast('helpful_votes', 'bigint') }} as helpful_votes,
        -- unknown when the export has the date only
        case when length(review_date) > 10 then {{ text_to_timestamp('review_date') }} end as reviewed_at,
        {{ text_to_local_date('review_date') }} as review_date,
        {{ text_to_timestamp('collected_at') }} as collected_at
    from reviews
),

id_copies as (
    select
        *,
        row_number() over (partition by review_id order by _source_row) as id_copy_number
    from typed
),

content_copies as (
    select
        *,
        -- the same review exported again under a new ID
        row_number() over (
            partition by order_id, customer_id, product_id, review_date_text, rating_text, review_text
            order by _source_row
        ) as content_copy_number
    from id_copies
    where id_copy_number = 1
)

select
    review_id,
    order_id,
    customer_id,
    product_id,
    ticket_id,
    case when rating between 1 and 5 then rating end as rating,
    has_review_text,
    review_source,
    helpful_votes,
    reviewed_at,
    review_date,
    collected_at
from content_copies
where content_copy_number = 1
