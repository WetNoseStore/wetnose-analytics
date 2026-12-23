-- Grain: 1 row = 1 order (order_id), all statuses.
with

orders as (
    select * from {{ ref('stg_postgres__orders') }}
),

economics as (
    select * from {{ ref('int_orders__economics') }}
),

promo_codes as (
    select * from {{ ref('stg_postgres__promo_codes') }}
),

payments as (
    select
        order_id,
        min(payment_method) as payment_method,
        max(case when payment_status = 'failed' then 1 else 0 end) = 1 as has_failed_payment
    from {{ ref('stg_postgres__payments') }}
    group by order_id
),

first_seen as (
    select
        order_id,
        min(dbt_valid_from) as first_seen_at
    from {{ ref('snp_postgres__orders') }}
    group by order_id
),

joined as (
    select
        orders.order_id,
        orders.customer_id,
        orders.ordered_at,
        orders.order_date,
        {{ month_start('orders.order_date') }} as order_month,
        -- missing, before the store launch or in the future (D-051); an order seen by a snapshot before
        -- its own date stays invalid after that date passes (D-052)
        orders.ordered_at is null
        or orders.order_date < cast('{{ var("store_launch_date") }}' as date)
        or orders.ordered_at > coalesce(first_seen.first_seen_at, current_timestamp) as has_invalid_date,
        economics.order_status,
        economics.is_valid_order,
        orders.subscription_id,
        orders.subscription_id is not null as is_subscription_order,
        orders.warehouse_id,
        promo_codes.promo_code,
        payments.payment_method,
        coalesce(payments.has_failed_payment, false) as has_failed_payment,
        orders.shipping_state,
        economics.currency_code,
        economics.line_count,
        amounts.units,
        economics.is_bulk_order,

        orders.estimated_delivery_date,
        orders.delivered_at,
        {{ days_between('orders.order_date', 'orders.delivered_date') }} as delivery_days,
        orders.delivered_date > orders.estimated_delivery_date as is_late,
        -- the order was late, but its delivery time is not confirmed: left out of delivery days only (D-074)
        coalesce(
            {{ days_between('orders.order_date', 'orders.delivered_date') }}
            >= {{ var('long_delivery_min_days') }},
            false
        ) as has_unverified_delivery_days,

        amounts.gmv_usd,
        amounts.discount_usd,
        amounts.shipping_revenue_usd,
        amounts.net_revenue_usd,
        amounts.refunds_usd,
        economics.return_count,
        amounts.cogs_usd,
        amounts.cm1_usd,
        amounts.shipping_cost_usd,
        amounts.fulfillment_cost_usd,
        amounts.payment_fee_usd,
        amounts.return_logistics_usd,
        amounts.cm2_usd,
        amounts.cm2_usd / nullif(amounts.net_revenue_usd, 0) as cm2_pct,

        economics.has_missing_costs,
        economics.is_discount_recalculated,
        economics.is_items_mismatch
    from orders
    inner join economics on orders.order_id = economics.order_id
    -- bulk orders are quantity errors: the order counts, its units and amounts are null (D-057)
    left join economics as amounts on orders.order_id = amounts.order_id and not amounts.is_bulk_order
    left join promo_codes on orders.promo_code_id = promo_codes.promo_code_id
    left join payments on orders.order_id = payments.order_id
    left join first_seen on orders.order_id = first_seen.order_id
),

numbered as (
    select
        *,
        case
            when is_valid_order and not has_invalid_date
                then
                    row_number() over (
                        partition by customer_id, is_valid_order, has_invalid_date
                        order by ordered_at, order_id
                    )
        end as order_number
    from joined
)

select
    *,
    coalesce(order_number = 1, false) as is_first_order
from numbered
