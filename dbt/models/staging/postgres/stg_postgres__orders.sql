-- Grain: 1 row = 1 order (order_id).
with

source as (
    select * from {{ source('postgres', 'orders') }}
),

renamed as (
    select
        order_id,
        user_id as customer_id,
        status_id,
        currency_id,
        promo_code_id,
        subscription_id,
        warehouse_id,

        -- USD
        items_amount,
        discount_amount,
        shipping_amount,
        tax_amount,
        total_amount,

        shipping_cost as shipping_cost_usd,
        fulfillment_cost as fulfillment_cost_usd,
        payment_fee as payment_fee_usd,

        parcel_count,
        shipped_weight_lb,
        nullif(upper(trim(shipping_province_state)), '') as shipping_state,
        upper(trim(shipping_country)) as shipping_country,

        created_at as ordered_at,
        {{ to_local_date('created_at') }} as order_date,
        estimated_delivery_date,
        delivered_at,
        {{ to_local_date('delivered_at') }} as delivered_date

    from source
)

select * from renamed
