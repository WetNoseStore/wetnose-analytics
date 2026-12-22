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
        min(payment_method) as payment_method
    from {{ ref('stg_postgres__payments') }}
    group by order_id
),

joined as (
    select
        orders.order_id,
        orders.customer_id,
        orders.ordered_at,
        orders.order_date,
        {{ month_start('orders.order_date') }} as order_month,
        -- missing, before the store launch or in the future (D-051)
        orders.ordered_at is null
        or orders.order_date < cast('{{ var("store_launch_date") }}' as date)
        or orders.ordered_at > current_timestamp as has_invalid_date,
        economics.order_status,
        economics.is_valid_order,
        orders.subscription_id,
        orders.subscription_id is not null as is_subscription_order,
        orders.warehouse_id,
        promo_codes.promo_code,
        payments.payment_method,
        orders.shipping_state,
        economics.currency_code,
        economics.line_count,
        economics.units,

        orders.estimated_delivery_date,
        orders.delivered_at,
        {{ days_between('orders.order_date', 'orders.delivered_date') }} as delivery_days,
        orders.delivered_date > orders.estimated_delivery_date as is_late,

        economics.gmv_usd,
        economics.discount_usd,
        economics.shipping_revenue_usd,
        economics.net_revenue_usd,
        economics.refunds_usd,
        economics.return_count,
        economics.cogs_usd,
        economics.cm1_usd,
        economics.shipping_cost_usd,
        economics.fulfillment_cost_usd,
        economics.payment_fee_usd,
        economics.return_logistics_usd,
        economics.cm2_usd,
        economics.cm2_usd / nullif(economics.net_revenue_usd, 0) as cm2_pct,

        economics.has_missing_costs,
        economics.is_discount_recalculated,
        economics.is_items_mismatch
    from orders
    inner join economics on orders.order_id = economics.order_id
    left join promo_codes on orders.promo_code_id = promo_codes.promo_code_id
    left join payments on orders.order_id = payments.order_id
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
