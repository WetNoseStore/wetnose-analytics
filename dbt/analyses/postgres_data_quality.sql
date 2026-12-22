-- Grain: 1 row = 1 data quality check on the store database.
-- Measured shares for docs/data-quality-report.md. Run from dbt/ (dbt show returns 5 rows without --limit):
--   uv run dbt show --profiles-dir . --select postgres_data_quality --limit 100 --output json
-- Check = (source table, relation, name, population, defect): population = rows where the check applies,
-- affected = rows of the population with the defect.
-- affected_gmv_usd = GMV of the affected orders, order, line and payment checks only; checks overlap, do not add them up.
{%- set checks = [
    ('orders', 'order_checks', 'discount_null_with_promo', 'has_promo', 'discount_amount is null'),
    ('orders', 'order_checks', 'discount_negative', 'true', 'discount_amount < 0'),
    ('orders', 'order_checks', 'discount_above_items', 'true', 'discount_amount > items_amount'),
    ('orders', 'order_checks', 'total_mismatch', 'expected_total is not null', 'abs(total_amount - expected_total) > 0.01'),
    ('orders', 'order_checks', 'tax_null', 'true', 'tax_amount is null'),
    ('orders', 'order_checks', 'state_null', 'true', 'shipping_state is null'),
    ('orders', 'order_checks', 'warehouse_null', 'true', 'warehouse_id is null'),
    ('orders', 'order_checks', 'cost_field_null', 'is_valid_order', 'has_null_cost'),
    ('orders', 'order_checks', 'cm2_not_computable', 'is_valid_order', 'has_missing_costs'),
    ('orders', 'order_checks', 'future_order', 'true', 'has_invalid_date and not is_before_launch'),
    ('orders', 'order_checks', 'order_before_launch', 'true', 'is_before_launch'),
    ('orders', 'order_checks', 'order_before_signup', 'true', 'ordered_at < signed_up_at'),
    ('orders', 'order_checks', 'delivered_before_order', 'delivered_at is not null', 'delivered_at < ordered_at'),
    ('orders', 'order_checks', 'delivered_status_conflict', 'delivered_at is not null', "order_status in ('processing', 'shipped', 'cancelled')"),
    ('orders', 'order_checks', 'completed_not_delivered', "order_status in ('completed', 'returned')", 'delivered_at is null'),
    ('orders', 'order_checks', 'returned_not_delivered', "order_status = 'returned'", 'delivered_at is null'),
    ('orders', 'order_checks', 'delivered_within_12_hours', 'delivered_at is not null', 'delivered_at < ordered_at + interval 12 hour'),
    ('orders', 'order_checks', 'delivery_25_days_or_more', 'delivered_at is not null', 'delivery_days >= 25'),
    ('orders', 'order_checks', 'partial_day_2026_12_14', 'true', "order_date = cast('2026-12-14' as date)"),
    ('orders', 'tax_checks', 'tax_rate_unusual_for_state', 'true', 'abs(tax_rate - usual_tax_rate) > 0.001'),
    ('orders', 'order_checks', 'city_variant_format', 'true', 'city != trim(city) or city in (upper(city), lower(city))'),
    ('order_items', 'line_checks', 'duplicate_line', 'true', 'is_duplicate'),
    ('order_items', 'line_checks', 'repeated_product_valid', 'true', 'is_repeated_product and not is_duplicate'),
    ('order_items', 'line_checks', 'unit_cost_null', 'not is_duplicate', 'unit_cost_usd is null'),
    ('order_items', 'line_checks', 'quantity_6_to_24', 'not is_duplicate', 'quantity between 6 and 24'),
    ('order_items', 'line_checks', 'quantity_25_or_more', 'not is_duplicate', 'quantity >= 25'),
    ('order_items', 'line_checks', 'repeated_product_25_or_more', 'is_repeated_product and not is_duplicate', 'quantity >= 25'),
    ('payments', 'payment_checks', 'failed_on_valid_order', 'is_valid_order', "payment_status = 'failed'"),
    ('payments', 'payment_checks', 'paid_on_cancelled_order', 'not is_valid_order', "payment_status = 'paid'"),
    ('payments', 'payment_checks', 'amount_mismatch', 'true', 'abs(amount - total_amount) > 0.01'),
    ('returns', 'return_checks', 'repeated_request_for_line', 'true', 'request_number > 1'),
    ('returns', 'return_checks', 'returned_above_ordered', 'true', 'returned_quantity > quantity'),
    ('returns', 'return_checks', 'return_line_missing', 'true', 'line_id is null'),
    ('returns', 'return_checks', 'return_shipping_cost_null', "return_status != 'rejected'", 'return_shipping_cost_usd is null'),
    ('returns', 'return_checks', 'return_handling_cost_null', "return_status != 'rejected'", 'return_handling_cost_usd is null'),
    ('returns', 'return_checks', 'requested_before_order', 'true', 'requested_at < ordered_at'),
    ('returns', 'return_checks', 'requested_before_delivery', 'delivered_at is not null', 'requested_at < delivered_at'),
    ('returns', 'return_checks', 'refund_equals_paid_with_tax', 'paid_with_tax is not null', 'abs(refund_amount - paid_with_tax) <= 0.05'),
    ('returns', 'return_checks', 'refund_above_paid', 'paid_with_tax is not null', 'refund_amount > 1.1 * paid_with_tax'),
    ('subscriptions', 'subscription_checks', 'duplicate_subscription', "subscription_status != 'cancelled'", 'started_at <= previous_started_at + interval 48 hour'),
    ('subscriptions', 'subscription_checks', 'cancelled_before_start', "subscription_status = 'cancelled'", 'cancelled_at < started_at'),
    ('subscriptions', 'subscription_checks', 'cancelled_at_differs_from_event', 'event_cancelled_at is not null', 'cancelled_at is null or cancelled_at != event_cancelled_at'),
    ('orders', 'order_checks', 'subscription_order_after_cancel', 'event_cancelled_at is not null', 'ordered_at > event_cancelled_at'),
    ('subscriptions', 'subscription_checks', 'cancel_reason_missing', "subscription_status = 'cancelled'", 'cancel_reason is null'),
    ('subscriptions', 'subscription_checks', 'cancel_reason_variant', 'cancel_reason is not null', 'source_cancel_reason != cancel_reason'),
    ('subscriptions', 'subscription_checks', 'cancelled_at_missing', "subscription_status = 'cancelled'", 'cancelled_at is null'),
    ('users', 'user_checks', 'signup_in_future', 'true', 'is_future_signup'),
    ('users', 'user_checks', 'signup_before_launch', 'true', 'is_pre_launch_signup'),
    ('users', 'user_checks', 'channel_missing', 'true', 'acquisition_channel_raw is null'),
    ('users', 'user_checks', 'channel_unmapped', 'acquisition_channel_raw is not null', "acquisition_channel = 'unknown'"),
    ('users', 'user_checks', 'channel_variant_spelling', 'acquisition_channel_raw is not null', "source_channel != acquisition_channel and acquisition_channel != 'unknown'"),
    ('users', 'user_checks', 'utm_missing_paid_channel', "acquisition_channel in ('google', 'instagram', 'tiktok')", 'utm_campaign is null'),
    ('users', 'user_checks', 'utm_variant_format', 'utm_campaign is not null', 'source_utm_campaign != utm_campaign'),
    ('addresses', 'address_checks', 'city_variant_format', 'true', 'city != trim(city) or city in (upper(city), lower(city))'),
    ('inventory_movements', 'sale_checks', 'sale_units_differ_from_line', 'true', 'sold_units != quantity'),
    ('inventory_movements', 'sale_checks', 'bulk_line_issued_20_units', 'quantity >= 25', 'sold_units = 20'),
    ('inventory_movements', 'sale_checks', 'sale_for_duplicate_line', 'true', 'is_duplicate'),
] %}
with

cancellations as (
    select
        subscription_id,
        max(event_at) as event_cancelled_at
    from {{ source('postgres', 'subscription_events') }}
    where event_type = 'cancelled'
    group by subscription_id
),

order_checks as (
    select
        orders.*,
        fct_orders.order_status,
        fct_orders.is_valid_order,
        fct_orders.has_missing_costs,
        fct_orders.delivery_days,
        fct_orders.has_invalid_date,
        orders.order_date < cast('{{ var("store_launch_date") }}' as date) as is_before_launch,
        economics.gmv_usd,
        users.signed_up_at,
        cancellations.event_cancelled_at,
        source_orders.shipping_city as city,
        orders.promo_code_id is not null as has_promo,
        orders.shipping_cost_usd is null
        or orders.fulfillment_cost_usd is null
        or orders.payment_fee_usd is null as has_null_cost,
        -- null when a component is missing: the total cannot be checked
        orders.items_amount - orders.discount_amount + orders.shipping_amount + orders.tax_amount as expected_total
    from {{ ref('stg_postgres__orders') }} as orders
    inner join {{ ref('fct_orders') }} as fct_orders on orders.order_id = fct_orders.order_id
    -- amounts as recorded: fct_orders has none for bulk orders
    inner join {{ ref('int_orders__economics') }} as economics on orders.order_id = economics.order_id
    inner join {{ source('postgres', 'orders') }} as source_orders on orders.order_id = source_orders.order_id
    left join {{ ref('stg_postgres__users') }} as users on orders.customer_id = users.customer_id
    left join cancellations on orders.subscription_id = cancellations.subscription_id
),

-- effective rate against the most frequent rate of the shipping state; small orders are skipped, where
-- rounding to cents moves the rate
tax_rates as (
    select
        *,
        round(tax_amount / (items_amount - discount_amount), 4) as tax_rate
    from order_checks
    where
        tax_amount is not null
        and shipping_state is not null
        and discount_amount >= 0
        and items_amount - discount_amount >= 20
),

state_rates as (
    select
        shipping_state,
        tax_rate as usual_tax_rate,
        row_number() over (partition by shipping_state order by count(*) desc, tax_rate) as rate_rank
    from tax_rates
    group by shipping_state, tax_rate
),

tax_checks as (
    select
        tax_rates.*,
        state_rates.usual_tax_rate
    from tax_rates
    inner join state_rates
        on tax_rates.shipping_state = state_rates.shipping_state and state_rates.rate_rank = 1
),

line_checks as (
    select
        lines.*,
        case
            when order_checks.is_valid_order and valid_lines.order_item_id is not null
                then lines.unit_price * lines.quantity
        end as gmv_usd,
        valid_lines.order_item_id is null as is_duplicate,
        row_number() over (
            partition by lines.order_id, lines.product_id order by lines.order_item_id
        ) > 1 as is_repeated_product
    from {{ ref('stg_postgres__order_items') }} as lines
    left join {{ ref('int_order_items__deduplicated') }} as valid_lines
        on lines.order_item_id = valid_lines.order_item_id
    left join order_checks on lines.order_id = order_checks.order_id
),

payment_checks as (
    select
        payments.*,
        order_checks.is_valid_order,
        order_checks.total_amount,
        order_checks.gmv_usd
    from {{ ref('stg_postgres__payments') }} as payments
    inner join order_checks on payments.order_id = order_checks.order_id
),

return_checks as (
    select
        returns.*,
        lines.order_item_id as line_id,
        lines.quantity,
        orders.ordered_at,
        orders.delivered_at,
        -- amount paid for the returned units after discount, sales tax included; null when it cannot be derived
        case
            when
                returns.return_status != 'rejected'
                and orders.tax_amount is not null
                and orders.discount_amount >= 0
                and orders.discount_amount < orders.items_amount
                then
                    lines.unit_price * returns.returned_quantity
                    * (orders.items_amount - orders.discount_amount + orders.tax_amount) / orders.items_amount
        end as paid_with_tax,
        cast(null as numeric) as gmv_usd,
        row_number() over (partition by returns.order_item_id order by returns.requested_at, returns.return_id)
            as request_number
    from {{ ref('stg_postgres__returns') }} as returns
    left join {{ ref('stg_postgres__order_items') }} as lines on returns.order_item_id = lines.order_item_id
    left join {{ ref('stg_postgres__orders') }} as orders on returns.order_id = orders.order_id
),

subscription_checks as (
    select
        subscriptions.*,
        source_subscriptions.cancel_reason as source_cancel_reason,
        cancellations.event_cancelled_at,
        cast(null as numeric) as gmv_usd,
        lag(subscriptions.started_at) over (
            partition by
                subscriptions.customer_id,
                subscriptions.product_id,
                subscriptions.subscription_status = 'cancelled'
            order by subscriptions.started_at, subscriptions.subscription_id
        ) as previous_started_at
    from {{ ref('stg_postgres__subscriptions') }} as subscriptions
    inner join {{ source('postgres', 'subscriptions') }} as source_subscriptions
        on subscriptions.subscription_id = source_subscriptions.subscription_id
    left join cancellations on subscriptions.subscription_id = cancellations.subscription_id
),

user_checks as (
    select
        users.*,
        source_users.acquisition_channel as source_channel,
        source_users.utm_campaign as source_utm_campaign,
        cast(null as numeric) as gmv_usd
    from {{ ref('stg_postgres__users') }} as users
    inner join {{ source('postgres', 'users') }} as source_users on users.customer_id = source_users.user_id
),

address_checks as (
    select
        city,
        cast(null as numeric) as gmv_usd
    from {{ source('postgres', 'addresses') }}
),

sales as (
    select
        order_item_id,
        -sum(quantity) as sold_units
    from {{ source('postgres', 'inventory_movements') }}
    where movement_type = 'sale'
    group by order_item_id
),

-- 1 row = 1 order line with stock issued for it
sale_checks as (
    select
        sales.sold_units,
        line_checks.quantity,
        line_checks.is_duplicate,
        cast(null as numeric) as gmv_usd
    from sales
    inner join line_checks on sales.order_item_id = line_checks.order_item_id
),

results as (
    {% for source_table, relation, check_name, population, defect in checks %}
    select
        {{ loop.index }} as check_number,
        '{{ source_table }}' as source_table,
        '{{ check_name }}' as check_name,
        count(*) as population,
        count(case when {{ defect }} then 1 end) as affected,
        sum(case when {{ defect }} then gmv_usd end) as affected_gmv_usd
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
    round(affected_gmv_usd, 2) as affected_gmv_usd
from results
order by check_number
