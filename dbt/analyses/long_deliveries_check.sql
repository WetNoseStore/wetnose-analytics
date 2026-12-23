-- Are deliveries of 25 days or more real delays or late status updates (D-074)?
-- Grain: 1 row = 1 delivery group. Shares are % of deliveries unless stated otherwise.
-- Real delays: late-delivery tickets about as frequent as for ordinary late orders; returns and reviews follow the
-- recorded delivery.
-- Late status updates: tickets about as frequent as for on-time orders, or returns and reviews before the recorded delivery.
-- A ticket proves that the order was late, not that it took 25 days.
with

deliveries as (
    select
        orders.order_id,
        orders.order_date,
        orders.delivery_days,
        orders.estimated_delivery_date,
        warehouses.warehouse_code,
        {{ to_local_date('orders.delivered_at') }} as delivered_date,
        case
            when orders.delivery_days >= 25 then '3. 25 days or more'
            when orders.is_late then '2. late, under 25 days'
            else '1. on time'
        end as delivery_group
    from {{ ref('fct_orders') }} as orders
    left join {{ ref('stg_postgres__warehouses') }} as warehouses
        on orders.warehouse_id = warehouses.warehouse_id
    where
        orders.is_valid_order
        and orders.is_late is not null
),

tickets as (
    select
        order_id,
        max(case when issue_category = 'late_delivery' then 1 else 0 end) as has_late_ticket,
        min(case when issue_category = 'late_delivery' then created_date end) as late_ticket_date
    from {{ ref('stg_storage__support_tickets') }}
    where order_id is not null
    group by order_id
),

returns as (
    select
        order_id,
        min(requested_date) as return_date
    from {{ ref('stg_postgres__returns') }}
    group by order_id
),

reviews as (
    select
        order_id,
        min(review_date) as review_date
    from {{ ref('stg_storage__reviews') }}
    where order_id is not null
    group by order_id
),

joined as (
    select
        deliveries.*,
        coalesce(tickets.has_late_ticket, 0) as has_late_ticket,
        tickets.order_id is not null as has_ticket,
        tickets.late_ticket_date,
        returns.return_date,
        reviews.review_date
    from deliveries
    left join tickets on deliveries.order_id = tickets.order_id
    left join returns on deliveries.order_id = returns.order_id
    left join reviews on deliveries.order_id = reviews.order_id
)

select
    delivery_group,
    count(*) as deliveries,
    round(100.0 * avg(case when warehouse_code = 'TX-CENTRAL' then 1 else 0 end), 1) as tx_central_pct,
    sum(has_late_ticket) as late_tickets,
    round(100.0 * avg(has_late_ticket), 1) as late_ticket_pct,
    round(100.0 * avg(case when has_ticket then 1 else 0 end), 1) as any_ticket_pct,
    -- a customer who is still waiting writes before the recorded delivery
    count(case when late_ticket_date < delivered_date then 1 end) as late_tickets_before_delivery,
    round(avg({{ days_between('order_date', 'late_ticket_date') }}), 1) as avg_days_order_to_late_ticket,
    -- a return or a review before the recorded delivery means the parcel had already arrived
    count(return_date) as returns,
    count(case when return_date < delivered_date then 1 end) as returns_before_delivery,
    count(review_date) as reviews,
    count(case when review_date < delivered_date then 1 end) as reviews_before_delivery
from joined
group by delivery_group
order by delivery_group
