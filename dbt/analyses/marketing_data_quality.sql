-- Grain: 1 row = 1 data quality check on the marketing workbook (Google Sheets).
-- Measured shares for docs/data-quality-report.md. Run from dbt/ (dbt show returns 5 rows without --limit):
--   uv run dbt show --profiles-dir . --select marketing_data_quality --limit 100 --output json
-- Check = (source table, relation, name, population, defect): population = rows where the check applies,
-- affected = rows of the population with the defect.
-- affected_usd = spend of the affected rows as recorded; checks overlap, do not add them up.
{%- set checks = [
    ('daily_spend', 'spend_checks', 'duplicate_row', 'true', 'copy_number > 1'),
    ('daily_spend', 'spend_checks', 'date_month_first', 'true', "date_text like '__/__/____%'"),
    ('daily_spend', 'spend_checks', 'date_not_parsed', 'true', 'spend_date is null'),
    ('daily_spend', 'spend_checks', 'channel_id_missing', 'true', 'channel_id is null'),
    ('daily_spend', 'spend_checks', 'channel_id_unknown', 'channel_id is not null', 'not is_known_channel'),
    ('daily_spend', 'spend_checks', 'channel_not_restorable', 'channel_id is null or not is_known_channel', 'campaign_channel_count != 1'),
    ('daily_spend', 'spend_checks', 'spend_as_text', 'true', "spend_text like '$%'"),
    ('daily_spend', 'spend_checks', 'spend_missing', 'true', 'spend_text is null'),
    ('daily_spend', 'spend_checks', 'spend_not_parsed', 'spend_text is not null', 'spend_usd is null'),
    ('daily_spend', 'spend_checks', 'spend_negative', 'true', 'spend_usd < 0'),
    ('daily_spend', 'spend_checks', 'spend_outlier', 'spend_usd is not null', 'spend_usd > 4 * usual_spend_usd'),
    ('daily_spend', 'spend_checks', 'platform_revenue_as_text', 'is_media', "revenue_text like '$%'"),
    ('daily_spend', 'spend_checks', 'platform_revenue_missing', 'is_media', 'revenue_text is null'),
    ('daily_spend', 'spend_checks', 'clicks_above_impressions', 'is_media', 'clicks > impressions'),
    ('daily_spend', 'spend_checks', 'campaign_without_signups', 'is_media', 'not has_signups'),
    ('daily_spend', 'channel_day_checks', 'gap_before_channel_day', 'previous_date is not null', 'missing_days > 0'),
    ('channels', 'channel_checks', 'channel_text_variant', 'true', "utm_source != lower(trim(utm_source)) or channel_name = lower(channel_name)"),
    ('campaign_events', 'campaign_event_checks', 'event_variant', 'true', 'event != lower(trim(event))'),
    ('campaign_events', 'campaign_event_checks', 'date_month_first', 'true', "date like '__/__/____%'"),
    ('campaign_events', 'campaign_event_checks', 'pause_without_reason', "lower(trim(event)) = 'paused'", "nullif(trim(reason), '') is null"),
] %}
with

channels as (
    select distinct trim(channel_id) as channel_id
    from {{ source('sheets', 'channels') }}
),

spend as (
    select
        spend._source_row,
        spend.date as date_text,
        {{ text_to_date('spend.date') }} as spend_date,
        nullif(trim(spend.channel_id), '') as channel_id,
        channels.channel_id is not null as is_known_channel,
        nullif(replace(lower(trim(spend.campaign)), '-', '_'), '') as campaign,
        nullif(trim(spend.spend_usd), '') as spend_text,
        {{ try_cast("replace(replace(trim(spend.spend_usd), '$', ''), ',', '')", 'numeric') }} as spend_usd,
        nullif(trim(spend.platform_reported_revenue), '') as revenue_text,
        {{ try_cast('spend.impressions', 'bigint') }} as impressions,
        {{ try_cast('spend.clicks', 'bigint') }} as clicks,
        -- fixed monthly costs have no impressions
        nullif(trim(spend.impressions), '') is not null as is_media
    from {{ source('sheets', 'daily_spend') }} as spend
    left join channels on trim(spend.channel_id) = channels.channel_id
),

campaign_channels as (
    select
        campaign,
        min(channel_id) as campaign_channel_id,
        count(distinct channel_id) as campaign_channel_count
    from spend
    where is_known_channel
    group by campaign
),

signup_campaigns as (
    select distinct utm_campaign
    from {{ ref('stg_postgres__users') }}
    where utm_campaign is not null
),

spend_checks as (
    select
        spend.*,
        campaign_channels.campaign_channel_id,
        coalesce(campaign_channels.campaign_channel_count, 0) as campaign_channel_count,
        signup_campaigns.utm_campaign is not null as has_signups,
        row_number() over (
            partition by
                spend.spend_date, spend.campaign, spend.channel_id,
                spend.spend_text, spend.impressions, spend.clicks, spend.revenue_text
            order by spend._source_row
        ) as copy_number,
        -- average of the campaign over about two weeks around the day
        avg(spend.spend_usd) over (
            partition by spend.campaign order by spend.spend_date, spend._source_row
            rows between 7 preceding and 7 following
        ) as usual_spend_usd,
        spend.spend_usd as amount_usd
    from spend
    left join campaign_channels on spend.campaign = campaign_channels.campaign
    left join signup_campaigns on spend.campaign = signup_campaigns.utm_campaign
),

-- 1 row = 1 paid channel and day with spend rows; the channel is taken from the campaign
channel_days as (
    select
        campaign_channel_id,
        spend_date,
        lag(spend_date) over (partition by campaign_channel_id order by spend_date) as previous_date
    from spend_checks
    where is_media and spend_date is not null and campaign_channel_id is not null
    group by campaign_channel_id, spend_date
),

channel_day_checks as (
    select
        *,
        {{ days_between('previous_date', 'spend_date') }} - 1 as missing_days,
        cast(null as numeric) as amount_usd
    from channel_days
),

channel_checks as (
    select
        *,
        cast(null as numeric) as amount_usd
    from {{ source('sheets', 'channels') }}
),

campaign_event_checks as (
    select
        *,
        cast(null as numeric) as amount_usd
    from {{ source('sheets', 'campaign_events') }}
),

results as (
    {% for source_table, relation, check_name, population, defect in checks %}
    select
        {{ loop.index }} as check_number,
        '{{ source_table }}' as source_table,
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
    source_table,
    check_name,
    population,
    affected,
    round(100.0 * affected / nullif(population, 0), 2) as affected_pct,
    round(affected_usd, 2) as affected_usd
from results
order by check_number
