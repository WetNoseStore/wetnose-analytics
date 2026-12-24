-- Grain: 1 row = 1 recorded amount of a day, channel and campaign (SCD2).
{% snapshot snp_sheets__daily_spend %}
{{
    config(
        unique_key=['spend_date', 'channel_id', 'campaign'],
        strategy='check',
        check_cols=['recorded_spend_usd'],
        hard_deletes='invalidate'
    )
}}

select
    spend_date,
    -- a null key never matches itself and would add a version on every run: 99 is the export's code for unknown
    coalesce(channel_id, 99) as channel_id,
    campaign,
    -- the amount before the outlier rule: that rule looks at neighboring days, so its result can change
    -- without a change in the workbook
    sum(recorded_spend_usd) as recorded_spend_usd
from {{ ref('stg_sheets__daily_spend') }}
group by 1, 2, 3

{% endsnapshot %}
