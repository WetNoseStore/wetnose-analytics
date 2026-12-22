-- Grain: 1 row = 1 marketing channel (channel_id).
select
    {{ try_cast('channel_id', 'bigint') }} as channel_id,
    lower(trim(utm_source)) as acquisition_channel,
    trim(channel_name) as channel_name,
    lower(trim(channel_type)) as channel_type
from {{ source('sheets', 'channels') }}
