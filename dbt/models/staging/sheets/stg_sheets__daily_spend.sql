-- Grain: 1 row = 1 day, channel and campaign with spend; fixed monthly costs are spread by day.
-- Paused days and days missing from the export have no row.
with

source as (
    select * from {{ source('sheets', 'daily_spend') }}
),

typed as (
    select
        _source_row,
        {{ text_to_date('date') }} as spend_date,
        -- 99 is the export's code for an unknown channel
        nullif({{ try_cast('channel_id', 'bigint') }}, 99) as channel_id,
        nullif(replace(lower(trim(campaign)), '-', '_'), '') as campaign,
        -- fixed costs (email platform, SEO retainer) have no impressions
        coalesce(trim(impressions), '') = '' as is_fixed_cost,
        {{ try_cast('impressions', 'bigint') }} as impressions,
        {{ try_cast('clicks', 'bigint') }} as clicks,
        {{ text_to_number('spend_usd') }} as spend_usd,
        {{ try_cast('platform_reported_signups', 'bigint') }} as platform_reported_signups,
        {{ text_to_number('platform_reported_revenue') }} as platform_reported_revenue_usd
    from source
),

numbered as (
    select
        *,
        row_number() over (
            partition by
                spend_date, channel_id, campaign, impressions, clicks,
                spend_usd, platform_reported_signups, platform_reported_revenue_usd
            order by _source_row
        ) as copy_number,
        min(channel_id) over (partition by campaign) as campaign_min_channel_id,
        max(channel_id) over (partition by campaign) as campaign_max_channel_id
    from typed
),

deduplicated as (
    select
        *,
        -- a missing channel is restored only when the campaign runs in one channel
        coalesce(
            channel_id,
            case when campaign_min_channel_id = campaign_max_channel_id then campaign_min_channel_id end
        ) as resolved_channel_id
    from numbered
    where copy_number = 1
),

with_usual_spend as (
    select
        *,
        -- average over about two weeks around the day
        avg(spend_usd) over (
            partition by campaign, resolved_channel_id
            order by spend_date, _source_row
            rows between 7 preceding and 7 following
        ) as usual_spend_usd
    from deduplicated
),

checked as (
    select
        *,
        case
            when spend_usd is null then 'missing'
            when spend_usd < 0 then 'negative'
            when spend_usd > 4 * usual_spend_usd then 'outlier'
        end as spend_issue
    from with_usual_spend
)

select
    spend_date,
    resolved_channel_id as channel_id,
    campaign,
    is_fixed_cost,
    impressions,
    clicks,
    -- unknown, not zero: the campaign did run that day (D-064)
    case when spend_issue is null then spend_usd end as spend_usd,
    spend_usd as recorded_spend_usd,
    spend_issue,
    platform_reported_signups,
    platform_reported_revenue_usd
from checked
