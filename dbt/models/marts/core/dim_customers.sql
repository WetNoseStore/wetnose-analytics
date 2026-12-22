-- Grain: 1 row = 1 signup (customer_id). A signup becomes a customer with the first valid order.
with

users as (
    select * from {{ ref('stg_postgres__users') }}
),

orders as (
    select * from {{ ref('fct_orders') }}
    where is_valid_order
),

subscriptions as (
    select * from {{ ref('stg_postgres__subscriptions') }}
),

order_stats as (
    select
        customer_id,
        count(*) as valid_order_count,
        -- orders with an invalid date keep their revenue but do not set customer dates (D-051)
        min(case when not has_invalid_date then order_date end) as first_order_date,
        max(case when not has_invalid_date then order_date end) as last_order_date,
        min(case when order_number = 2 then order_date end) as second_order_date,
        sum(net_revenue_usd - refunds_usd) as lifetime_net_revenue_usd,
        sum(cm2_usd) as lifetime_cm2_usd,
        max(case when has_invalid_date then 1 else 0 end) = 1 as has_invalid_order_date,
        max(case when is_bulk_order then 1 else 0 end) = 1 as has_bulk_order
    from orders
    group by customer_id
),

first_orders as (
    select
        customer_id,
        promo_code as first_order_promo_code,
        is_subscription_order as is_first_order_subscription,
        warehouse_id as first_order_warehouse_id
    from orders
    where is_first_order
),

subscription_stats as (
    select
        customer_id,
        count(*) as subscription_count,
        max(case when subscription_status in ('active', 'paused') then 1 else 0 end) = 1
            as has_active_subscription
    from subscriptions
    group by customer_id
),

joined as (
    select
        users.customer_id,
        users.signed_up_at,
        -- order placed before signup: signup date moved to the first order date (metrics §10)
        case
            when order_stats.first_order_date < users.signup_date then order_stats.first_order_date
            else users.signup_date
        end as signup_date,
        coalesce(order_stats.first_order_date < users.signup_date, false) as is_signup_date_adjusted,
        users.is_future_signup,
        users.is_pre_launch_signup,
        users.acquisition_channel,
        users.acquisition_channel_raw,
        users.utm_campaign,

        order_stats.customer_id is not null as is_customer,
        coalesce(order_stats.has_invalid_order_date, false) as has_invalid_order_date,
        coalesce(order_stats.has_bulk_order, false) as has_bulk_order,
        order_stats.first_order_date,
        {{ month_start('order_stats.first_order_date') }} as cohort_month,
        order_stats.second_order_date,
        order_stats.last_order_date,
        coalesce(order_stats.valid_order_count, 0) as valid_order_count,
        first_orders.first_order_promo_code,
        first_orders.is_first_order_subscription,
        first_orders.first_order_warehouse_id,
        -- null for customers with bulk orders only: their revenue is unknown, not zero (D-057)
        case
            when order_stats.customer_id is null then 0
            else order_stats.lifetime_net_revenue_usd
        end as lifetime_net_revenue_usd,
        order_stats.lifetime_cm2_usd,

        coalesce(subscription_stats.subscription_count, 0) as subscription_count,
        coalesce(subscription_stats.has_active_subscription, false) as has_active_subscription,
        {{ days_between('order_stats.last_order_date', to_local_date('current_timestamp')) }}
            as days_since_last_order
    from users
    left join order_stats on users.customer_id = order_stats.customer_id
    left join first_orders on users.customer_id = first_orders.customer_id
    left join subscription_stats on users.customer_id = subscription_stats.customer_id
)

select
    *,
    {{ days_between('signup_date', 'first_order_date') }} as days_to_first_order,
    {{ days_between('first_order_date', 'second_order_date') }} as days_to_second_order,
    coalesce({{ days_between('signup_date', 'first_order_date') }} <= 30, false) as is_activated_30d,
    is_customer and (
        coalesce(days_since_last_order <= {{ var('active_window_days') }}, false) or has_active_subscription
    ) as is_active,
    case
        when
            is_customer
            and days_since_last_order > {{ var('churn_window_days') }}
            and not has_active_subscription
            then last_order_date
    end as churned_at
from joined
