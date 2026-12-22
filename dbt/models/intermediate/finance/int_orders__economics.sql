-- Grain: 1 row = 1 order (order_id), all statuses.
-- Order margin waterfall, USD (the store sells in USD only), excluding sales tax (docs/metrics.md §4).
-- Cancelled orders: zero revenue and COGS, fulfillment costs kept (D-015).
with

orders as (
    select * from {{ ref('stg_postgres__orders') }}
),

order_statuses as (
    select * from {{ ref('stg_postgres__order_statuses') }}
),

currencies as (
    select * from {{ ref('stg_postgres__currencies') }}
),

promo_codes as (
    select * from {{ ref('stg_postgres__promo_codes') }}
),

order_items as (
    select * from {{ ref('int_order_items__deduplicated') }}
),

returns as (
    select * from {{ ref('stg_postgres__returns') }}
),

items as (
    select
        order_id,
        count(*) as line_count,
        sum(quantity) as units,
        max(quantity) as max_line_quantity,
        sum(unit_price * quantity) as gmv,
        sum(unit_cost_usd * quantity) as cogs_usd,
        count(case when unit_cost_usd is null then 1 end) as lines_missing_cost
    from order_items
    group by order_id
),

returns_by_order as (
    select
        returns.order_id,
        count(*) as return_count,
        sum(case when returns.return_status != 'rejected' then returns.refund_amount else 0 end) as refunds,
        -- null when any returned line has no price or quantity: the cap is unknown, not zero
        case
            when
                count(
                    case
                        when
                            returns.return_status != 'rejected'
                            and returns.returned_quantity * order_items.unit_price is null
                            then 1
                    end
                ) = 0
                then
                    sum(
                        case
                            when returns.return_status != 'rejected'
                                then returns.returned_quantity * order_items.unit_price
                            else 0
                        end
                    )
        end as returned_items_amount,
        sum(
            case
                when returns.disposition = 'restocked'
                    then returns.returned_quantity * order_items.unit_cost_usd
                else 0
            end
        ) as restocked_cogs_usd,
        sum(
            coalesce(returns.return_shipping_cost_usd, 0) + coalesce(returns.return_handling_cost_usd, 0)
        ) as return_logistics_usd,
        count(
            case
                when
                    returns.return_status != 'rejected'
                    and (returns.return_shipping_cost_usd is null or returns.return_handling_cost_usd is null)
                    then 1
            end
        ) as returns_missing_cost
    from returns
    left join order_items
        on returns.order_item_id = order_items.order_item_id
    group by returns.order_id
),

joined as (
    select
        orders.order_id,
        orders.customer_id,
        order_statuses.order_status,
        order_statuses.order_status != 'cancelled' as is_valid_order,
        currencies.currency_code,
        orders.items_amount,
        coalesce(items.gmv, 0) as gmv,
        coalesce(items.cogs_usd, 0) as cogs_gross_usd,
        coalesce(items.line_count, 0) as line_count,
        coalesce(items.units, 0) as units,
        coalesce(items.max_line_quantity >= {{ var('bulk_line_min_units') }}, false) as is_bulk_order,
        coalesce(orders.shipping_amount, 0) as shipping_amount,
        orders.discount_amount,

        -- discount: keep when within [0, items_amount], otherwise recalculate from the promo code
        case
            when orders.discount_amount between 0 and orders.items_amount then orders.discount_amount
            when promo_codes.promo_code_id is null then 0
            when promo_codes.discount_type = 'percent'
                then round(orders.items_amount * promo_codes.discount_value / 100, 2)
            else least(promo_codes.discount_value, orders.items_amount)
        end as discount_clean,
        not coalesce(orders.discount_amount between 0 and orders.items_amount, false)
        and promo_codes.promo_code_id is not null as is_discount_recalculated,

        coalesce(returns_by_order.return_count, 0) as return_count,
        -- refunds include sales tax, revenue does not: tax is removed at the order's effective rate (D-055)
        coalesce(
            round(
                returns_by_order.refunds * case
                    when orders.tax_amount > 0 and orders.items_amount > coalesce(orders.discount_amount, 0)
                        then
                            (orders.items_amount - coalesce(orders.discount_amount, 0))
                            / (orders.items_amount - coalesce(orders.discount_amount, 0) + orders.tax_amount)
                    else 1
                end, 2
            ), 0
        ) as refunds,
        returns_by_order.returned_items_amount,
        coalesce(returns_by_order.restocked_cogs_usd, 0) as restocked_cogs_usd,
        coalesce(returns_by_order.return_logistics_usd, 0) as return_logistics_usd,

        orders.shipping_cost_usd,
        orders.fulfillment_cost_usd,
        orders.payment_fee_usd,

        -- no lines at all, or a line without unit cost: COGS is unknown, not zero
        items.order_id is null or items.lines_missing_cost > 0 as has_missing_cogs,
        orders.shipping_cost_usd is null
        or orders.fulfillment_cost_usd is null
        or orders.payment_fee_usd is null
        or items.order_id is null
        or items.lines_missing_cost > 0
        or coalesce(returns_by_order.returns_missing_cost, 0) > 0 as has_missing_costs

    from orders
    left join order_statuses on orders.status_id = order_statuses.status_id
    left join currencies on orders.currency_id = currencies.currency_id
    left join promo_codes on orders.promo_code_id = promo_codes.promo_code_id
    left join items on orders.order_id = items.order_id
    left join returns_by_order on orders.order_id = returns_by_order.order_id
),

usd as (
    select
        order_id,
        customer_id,
        order_status,
        is_valid_order,
        currency_code,
        line_count,
        units,
        is_bulk_order,
        return_count,
        has_missing_cogs,
        has_missing_costs,
        is_discount_recalculated,
        abs(gmv - items_amount) > 0.01 as is_items_mismatch,

        case when is_valid_order then gmv else 0 end as gmv_usd,
        case when is_valid_order then discount_clean else 0 end as discount_usd,
        case when is_valid_order then shipping_amount else 0 end as shipping_revenue_usd,
        -- a refund above the discounted price of the returned units is a recording error (D-058);
        -- it stays as recorded when that price is unknown
        case
            when is_valid_order
                then least(
                    refunds,
                    coalesce(
                        round(returned_items_amount * (1 - discount_clean / nullif(items_amount, 0)), 2),
                        refunds
                    )
                )
            else 0
        end as refunds_usd,
        case when is_valid_order then cogs_gross_usd - restocked_cogs_usd else 0 end as cogs_usd,
        coalesce(shipping_cost_usd, 0) as shipping_cost_usd,
        coalesce(fulfillment_cost_usd, 0) as fulfillment_cost_usd,
        coalesce(payment_fee_usd, 0) as payment_fee_usd,
        return_logistics_usd
    from joined
),

waterfall as (
    select
        *,
        gmv_usd - discount_usd + shipping_revenue_usd as net_revenue_usd
    from usd
)

select
    order_id,
    customer_id,
    order_status,
    is_valid_order,
    currency_code,
    line_count,
    units,
    is_bulk_order,
    return_count,

    gmv_usd,
    discount_usd,
    shipping_revenue_usd,
    net_revenue_usd,
    refunds_usd,
    cogs_usd,
    case when not has_missing_cogs then net_revenue_usd - refunds_usd - cogs_usd end as cm1_usd,
    shipping_cost_usd,
    fulfillment_cost_usd,
    payment_fee_usd,
    return_logistics_usd,
    -- orders with missing cost fields are excluded from margin metrics (charter §12)
    case
        when not has_missing_costs
            then
                net_revenue_usd - refunds_usd - cogs_usd
                - shipping_cost_usd - fulfillment_cost_usd - payment_fee_usd - return_logistics_usd
    end as cm2_usd,

    has_missing_costs,
    is_discount_recalculated,
    is_items_mismatch
from waterfall
