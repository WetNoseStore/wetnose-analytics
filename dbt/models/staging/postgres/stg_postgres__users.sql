-- Grain: 1 row = 1 signup (customer_id).
-- PII (email, names, phone, password hash) is not selected.
with

source as (
    select * from {{ source('postgres', 'users') }}
),

channel_aliases as (
    select * from {{ ref('channel_aliases') }}
),

renamed as (
    select
        user_id as customer_id,
        created_at as signed_up_at,
        {{ to_local_date('created_at') }} as signup_date,
        nullif(lower(trim(acquisition_channel)), '') as acquisition_channel_raw,
        nullif(replace(lower(trim(utm_campaign)), '-', '_'), '') as utm_campaign
    from source
)

select
    renamed.customer_id,
    renamed.signed_up_at,
    renamed.signup_date,
    renamed.acquisition_channel_raw,
    coalesce(channel_aliases.channel, 'unknown') as acquisition_channel,
    renamed.utm_campaign,
    renamed.signed_up_at > current_timestamp as is_future_signup,
    renamed.signup_date < cast('{{ var("store_launch_date") }}' as date) as is_pre_launch_signup
from renamed
left join channel_aliases
    on renamed.acquisition_channel_raw = channel_aliases.alias
