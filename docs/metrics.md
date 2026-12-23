# WetNose Metrics Dictionary

| | |
| --- | --- |
| Version | 1.13 · 2026-12-23 |
| Owner | Daria Natakhina |
| Related documents | [Charter](charter.md) · [Source audit](source-audit.md) · [ADRs](decisions/) |

The single source of truth for metric definitions across SQL, notebooks, and the web app. Any metric
shown in a report or dashboard must reference a row in this dictionary and be computed in the dbt
model listed for it. When a definition changes, it changes here first (with a changelog entry),
then in code.

## Metric tree

Every metric in this dictionary rolls up to CM3, contribution margin after marketing (the North Star).
Read left to right: from the goal to its drivers to the operational metrics we can actually move.
Dotted lines point to guardrail metrics that recommendations must not make worse.

```mermaid
flowchart LR
    CM3["<b>Monthly CM3</b><br/>North Star"]

    CM3 --> CM2T["Total order CM2"]
    CM3 --> MKT["Marketing spend"]
    CM2T --> ORD["Valid orders"]
    CM2T --> UNIT["CM2 per order<br/>split: first / repeat"]

    %% Acquisition: first orders
    ORD --> NB["First orders<br/>= new customers"]
    NB --> REG["Signups"]
    NB --> ACT["30-day activation"]
    REG --> CPL["CPL"]

    %% Retention: repeat orders
    ORD --> REP["Repeat orders"]
    REP --> BASE["Active customers"]
    REP --> FREQ["Order frequency"]
    BASE --> RET["Retention Mk ·<br/>Revenue retention Mk"]
    RET --> RR["Repeat rate 90d / 180d ·<br/>Time to 2nd order"]
    BASE --> REACT["Reactivation"]
    BASE --> CHURN["Churn · Survival S(t)"]

    CHURN --> SUB["Subscriptions"]
    SUB --> SUB1["Subscription churn rate ·<br/>Subscription lifetime"]
    SUB --> SUB2["Soft signals ·<br/>Signal lead time"]
    SUB --> SUB3["Post-cancel retention 90d ·<br/>Subscription revenue share"]
    CHURN --> LOG["Delivery experience"]
    LOG --> LOG1["On-time rate ·<br/>Delivery days"]
    LOG --> LOG2["Cancellation rate"]
    CHURN --> CRM["CRM"]
    CRM --> CRM1["Human open rate ·<br/>CTR · CTOR"]
    CRM --> CRM2["Incremental lift ·<br/>Attributed orders"]
    CHURN --> SUP["Support and reviews"]
    SUP --> SUP1["Tickets per 100 orders ·<br/>Average review rating"]

    %% Order economics
    UNIT --> CM1["CM1 = net revenue −<br/>refunds − COGS"]
    CM1 --> REV["Net revenue · AOV ·<br/>Discount rate"]
    CM1 --> REF["Customer refunds ·<br/>Refund rate"]
    UNIT --> FUL["Shipping · packaging ·<br/>payment fees · return logistics"]
    UNIT --> LOSS["CM2 % ·<br/>Unprofitable order share"]
    UNIT --> CANC["Cost of cancelled orders ·<br/>Support cost per order"]

    %% Marketing
    MKT --> SPEND["Spend by channel"]
    SPEND --> ROAS["Real ROAS 7d<br/>vs Platform ROAS"]
    ROAS --> INFL["ROAS inflation"]
    MKT --> CAC["Paid CAC · Blended CAC"]
    CAC --> PAY["LTV:CAC · Payback period"]
    PAY --> LTV["12-month LTV"]

    %% Guardrails
    subgraph GR["Guardrail metrics: must not get worse"]
        G1["Late rate"]
        G2["CSAT"]
        G3["Return rate ·<br/>Return costs"]
        G4["Unsubscribe rate"]
    end
    LOG1 -.-> G1
    SUP1 -.-> G2
    REF -.-> G3
    CRM1 -.-> G4

    classDef ns fill:#1f4e79,color:#fff,stroke:#1f4e79
    classDef l1 fill:#dbe9f6,stroke:#1f4e79
    classDef guard fill:#fdecea,stroke:#c0392b
    class CM3 ns
    class CM2T,MKT l1
    class G1,G2,G3,G4 guard
    style GR fill:#fff8f7,stroke:#c0392b,stroke-dasharray: 4 3
```

Every recommendation in this project must move at least one node of the tree and come with a
predicted CM3 impact. Metrics that are not in the tree do not go into reports.

## 1. General conventions

| Convention | Decision |
| --- | --- |
| Currency | USD. The store is in New York and sells only in the US; a non-USD order is not converted: it fails the currency test on `int_orders__economics` and stops the build (D-042) |
| Reporting time zone | America/New_York (headquarters). Timestamps are stored in UTC; days, weeks, and months are cut in New York time |
| Week | ISO week, starting Monday |
| Order date | `orders.created_at` |
| Sales tax | Not revenue: collected on behalf of the state and excluded from all monetary metrics |
| Incomplete periods | The current month and cohorts that have not yet lived through a metric's full window are flagged and excluded from summary averages |
| Invalid signup dates | Signups dated in the future or before the store launch are flagged in `stg_postgres__users` (`is_future_signup`, `is_pre_launch_signup`) and excluded from signup counts |
| Invalid order dates | Orders dated before the store launch or in the future (`fct_orders.has_invalid_date`) stay in revenue and margin totals and are excluded from first and repeat orders, cohorts, activity, churn and time series (D-051, D-052) |
| Money | Rounded for display only; calculations keep full precision |

## 2. Core entities

| Entity | Definition | Model |
| --- | --- | --- |
| Signup | A row in `users` after cleaning; date = `users.created_at` | `dim_customers` |
| Valid order | An order with status `processing`, `shipped`, `completed`, or `returned`. `cancelled` orders do not count as customer orders, but their costs are included in the economics | `fct_orders` |
| Customer | A signup with at least one valid order | `dim_customers` |
| First order | A customer's earliest valid order with a valid date | `fct_orders.is_first_order` |
| Repeat order | Any valid order with a valid date after the first, including subscription orders | `fct_orders.order_number > 1` |
| Subscription order | An order with a non-null `subscription_id` | `fct_orders.is_subscription_order` |
| Cohort | Customers who placed their first order in the same calendar month | `dim_customers.cohort_month` |
| Acquisition channel | `users.acquisition_channel` mapped to the channel reference (google, instagram, tiktok, organic, direct, offline_store, unknown) | `dim_channel` |
| Late delivery | Delivered after the promised date: `delivered_at` (New York date) > `estimated_delivery_date` | `fct_orders.is_late` |

## 3. Customers and retention

| Metric | Definition | Formula | Dimensions | Model |
| --- | --- | --- | --- | --- |
| New customers | Customers who placed their first order in the period | `count(distinct customer_id) where is_first_order` | channel, promo code, first-order type | `fct_orders` |
| 30-day activation | Share of signups who purchase within 30 days | customers with first order ≤ 30 days after signup / signups | channel, signup month | `dim_customers` |
| Repeat rate 90d / 180d | Share of customers who place a second order within 90 / 180 days of the first | customers with a 2nd order in window / cohort customers | cohort, channel, promo code, first-order fulfillment center | `dim_customers` |
| Time to 2nd order | Median days from first to second order | Kaplan–Meier median (accounts for customers who have not returned yet) | as above | notebook 01 |
| Retention Mk | Share of a cohort with at least one valid order in month k after the first (M0 = first-order month) | cohort customers with an order in Mk / cohort size | cohort × k | `mart_cohort_retention` |
| Revenue retention Mk | Cohort revenue in Mk relative to M0 | cohort net revenue in Mk / cohort net revenue in M0 | cohort × k | `mart_cohort_retention` |
| Survival S(t) | Probability that a customer is still active (not lapsed) t days after the first order | Kaplan–Meier estimate, event = lapse | first-order type, channel, fulfillment center | notebooks 01–02 |
| Active customer | A customer with a valid order in the last 90 days, or with an active or paused subscription | | | `dim_customers.is_active` |
| Lapsed customer | A customer with no valid order for 120 days and no active subscription: the trigger for win-back, not a lost customer. Lapse date = last order date | | | `dim_customers.lapsed_at` |
| Reactivation | An order from a customer previously classified as lapsed | | return channel, CRM touch | `fct_orders` |

Why 120 days: without a subscription, 34% of customers silent for 120 days still order within the next 180 days, and the return curve
has no break, so no threshold separates lost customers. 120 days leaves time to act; p90 of the intervals (259 days) would leave most
cohorts without a result. Retention is therefore judged by Retention Mk and repeat rate, not by the number of lapsed customers
([EDA](../analysis/00_eda.ipynb), D-073).

## 4. Revenue and unit economics

Order-level margin waterfall (`int_orders__economics`):

```
Gross merchandise value     = Σ (order_items.unit_price × quantity)
− Discounts                 = orders.discount_amount (promo code, sale)
+ Shipping paid by customer = orders.shipping_amount
= Net revenue               (excluding tax)
− Customer refunds          = Σ returns.refund_amount without sales tax, capped at the price paid (D-055, D-058)
= Net revenue after refunds
− COGS                      = Σ (order_items.unit_cost × quantity), less units restocked
= CM1
− Carrier shipping          = orders.shipping_cost
− Packaging and pick/pack   = orders.fulfillment_cost
− Payment processing        = orders.payment_fee
− Return logistics          = Σ (returns.return_shipping_cost + return_handling_cost)
= CM2
− Marketing                 (at customer and channel level, not per order)
= CM3
```

| Metric | Definition | Formula | Model |
| --- | --- | --- | --- |
| Net revenue | Revenue excluding tax, after discounts, including shipping paid by the customer | see waterfall | `fct_orders` |
| AOV | Average order value | net revenue / valid orders without bulk orders (D-057) | `fct_orders` |
| Discount rate | Discounts as a share of GMV | discounts / GMV | `fct_orders` |
| Refund rate | Share of revenue refunded | customer refunds / net revenue | `fct_orders` |
| CM1, CM2 | Order margin per the waterfall | see waterfall | `int_orders__economics` |
| CM2 % | Order margin rate | CM2 / net revenue | `fct_orders` |
| Unprofitable order share | Orders with CM2 < 0 | count(CM2 < 0) / valid orders with CM2 | `fct_orders` |
| Cost of cancelled orders | Costs of `cancelled` orders cancelled in transit (zero revenue, costs remain) | Σ (shipping_cost + fulfillment_cost + payment_fee) | `fct_orders` |
| CM3 | Margin after marketing, the North Star. Reported as recorded and adjusted, always with the share of valid orders that have CM2 (D-076) | recorded: Σ CM2 − marketing spend for the period; adjusted: valid orders without CM2 count at the month's average CM2 | `mart_channel_unit_economics` |
| Customer CM2 | Cumulative CM2 of a customer since the first order | Σ CM2 of the customer's orders | `dim_customers` |

## 5. Marketing and payback

| Metric | Definition | Formula | Model |
| --- | --- | --- | --- |
| Spend | Cleaned spend from the marketing workbook: no duplicates; missing, negative and outlier amounts replaced with the campaign average of neighboring days (D-064) | Σ spend | `fct_marketing_spend` |
| CPL | Cost per signup | channel spend / channel signups | `mart_channel_unit_economics` |
| Paid CAC | Cost of a new customer in a paid channel | monthly channel spend / new customers from the channel that month | same |
| Blended CAC | Average cost of a new customer across all channels | total spend (including fixed costs: CRM platform, SEO) / all new customers | same |
| Platform ROAS | Return on ad spend as reported by the ad platform | platform_reported_revenue / spend | same |
| Real ROAS 7d | Return on ad spend from store data, same window | net revenue from the channel's customers within 7 days of signup / spend | same |
| ROAS inflation | How much the platform overstates results | Platform ROAS / Real ROAS − 1 | same |
| 12-month LTV | Expected customer CM2 over 12 months from the first order | actuals for cohorts older than 12 months; BG/NBD + Gamma-Gamma forecast for younger ones | `mart_customer_ltv` |
| LTV:CAC | How many times a customer pays back their acquisition cost | 12-month LTV / paid CAC | `mart_channel_unit_economics` |
| Payback period | Months until CAC is recovered | first month k where the cohort's cumulative customer CM2 ≥ CAC | same |

Attribution: last touch, based on the signup's `acquisition_channel` and `utm_campaign`. Organic,
direct, and offline_store have no CAC and are compared on LTV only.

## 6. Subscriptions

| Metric | Definition | Formula | Model |
| --- | --- | --- | --- |
| Active subscriptions | Subscriptions with status `active` or `paused` at period end | | `fct_subscriptions` |
| Subscription churn rate | Share of subscriptions cancelled during the month | cancellations in month / active at start of month | `fct_subscriptions` |
| Subscription lifetime | Median days from start to cancellation | Kaplan–Meier; active subscriptions are censored | notebook 03 |
| Soft signal rate | Subscriptions with `skipped`, `interval_lengthened`, or `quantity_decreased` events before cancellation | | `fct_subscription_events` |
| Signal lead time | Days from the first soft signal to cancellation | median | notebook 03 |
| Post-cancel retention 90d | Share of cancelled subscribers who place a one-off order within 90 days of cancelling | | `dim_customers` |
| Subscription revenue share | | net revenue from subscription orders / total net revenue | `fct_orders` |

## 7. Fulfillment and delivery

| Metric | Definition | Formula | Model |
| --- | --- | --- | --- |
| On-time rate | Share of orders delivered on time | delivered without delay / delivered | `fct_orders` |
| Late rate | Share of late deliveries | 1 − on-time rate; always reported by fulfillment center and month | `fct_orders` |
| Delivery days | Days from order to delivery, without deliveries of 25 days or more: they count as late, but their time is not confirmed (D-074) | median and p90 where not `has_unverified_delivery_days` | `fct_orders` |
| Cancellation rate | Share of orders cancelled, split into pre-shipment and in-transit (see edge cases); reported by order creation month | cancellations / all orders created | `fct_orders` |
| Return rate | Share of orders with a return, and share of units returned | | `fct_orders` |
| Return costs | Refunds plus return logistics | Σ refund + return shipping + handling | `fct_orders` |

## 8. CRM

| Metric | Definition | Formula | Model |
| --- | --- | --- | --- |
| Delivered | Messages sent, excluding `bounced` | sent − bounced | `fct_crm_events` |
| Human open rate | Unique opens by people. Opens within 45 seconds of sending are treated as automated (Apple Mail Privacy Protection) and excluded (D-059) | unique human opens / delivered | `fct_crm_events` |
| CTR | Unique clicks / delivered | | `fct_crm_events` |
| CTOR | Unique clicks / unique human opens | | `fct_crm_events` |
| Unsubscribe rate | Unsubscribes / delivered | | `fct_crm_events` |
| Attributed orders | Orders placed within 48 hours of clicking a message | | `fct_crm_events` |
| Incremental lift | Difference in repeat rate between message recipients and comparable non-recipients | difference adjusted via matching, or measured against a holdout in an A/B test | notebook 07 |

Attributed orders are not the effect of CRM: some of those customers would have bought anyway.
Decisions are based on incremental lift only.

## 9. Support and voice of the customer

| Metric | Definition | Formula | Model |
| --- | --- | --- | --- |
| Tickets per 100 orders | Support load | tickets / valid orders × 100 | `fct_support_tickets` |
| CSAT | Average score across rated tickets | avg(csat_score) | `fct_support_tickets` |
| Support cost per order | Tickets without a valid cost count at the average cost (D-061) | avg(agent_cost_usd) × tickets / valid orders | `fct_support_tickets` |
| Average review rating | | avg(rating), also by product | `fct_reviews` |

## 10. Edge cases

| Case | Decision |
| --- | --- |
| Partial return | The order stays valid; the refund amount and return logistics cost are subtracted |
| Full return | A valid order for retention (the customer did purchase), but net revenue after refunds ≈ 0 |
| Negative discount, or discount not subtracted from total | Discount is recalculated from GMV and the promo code; `total_amount` is not used as a revenue source |
| Missing tax | Tax is restored using the shipping state's rate; no effect on revenue |
| Inconsistent channel spelling (`Google`, ` google `, `google_ads`) | Mapped to the channel reference in staging; unrecognized values → `unknown` |
| `channel_id = 99` and missing days in spend | Channel taken from the campaign when it belongs to one channel, otherwise `unknown`: not in channel metrics, kept in total spend and Blended CAC. Missing days are filled only when `campaign_events` shows the campaign live (D-064) |
| Duplicate CRM events | Deduplicated on `event_id`; metrics count unique messages, so a repeated open or click does not change them (D-061) |
| Order with a line of 25 units or more | Quantity error (`is_bulk_order`): units and amounts are null and left out of every money metric; the order counts as a purchase for customers, cohorts and retention (D-057). LTV of these customers misses that order; `dim_customers.has_bulk_order` marks them for sensitivity checks |
| Refund above the amount paid | Capped at the discounted price of the returned units (D-058) |
| Valid order with a failed payment | Counts in revenue, flagged as `has_failed_payment` (D-053) |
| Order placed before signup | Signup date is moved to the first order date and the record is flagged |
| Pre-shipment vs in-transit cancellation | The source has no shipment timestamp: a cancelled order with `shipping_cost > 0` counts as cancelled in transit. Replaced by status history from snapshots once available (D-036, O-013) |
| Order with a percentage promo code and an invalid discount | Discount recalculated as `items_amount × discount_value / 100`; fixed codes apply `discount_value` capped at `items_amount` (D-035) |

## Changelog

| Date | Version | Change |
| --- | --- | --- |
| 2026-12-19 | 1.0 | Initial version |
| 2026-12-19 | 1.1 | USD only, no currency conversion; invalid signup dates flagged instead of a generic test-record rule |
| 2026-12-19 | 1.2 | After the source audit: in-transit cancellation rule, cancellation rate by creation month, promo discount recalculation by code type |
| 2026-12-21 | 1.3 | Repeated lines of one product count unless they exceed the order header (D-041); CM1 null when unit cost is missing (D-043); non-USD order stops the build (D-042) |
| 2026-12-21 | 1.4 | Orders with an invalid date excluded from cohorts, activity and time series (D-051) |
| 2026-12-21 | 1.5 | Orders with a failed payment stay in revenue and are flagged (D-053) |
| 2026-12-21 | 1.6 | Refunds without sales tax (D-055); bulk orders reported separately (D-056) |
| 2026-12-21 | 1.7 | Bulk orders excluded from money metrics (D-057); refunds capped at the price paid (D-058) |
| 2026-12-22 | 1.8 | Automated opens: 45 seconds instead of 10 (D-059); support cost per order with missing costs (D-061) |
| 2026-12-22 | 1.9 | Spend cleaning rules (D-064) |
| 2026-12-22 | 1.10 | CRM events deduplicated on `event_id` only (D-061) |
| 2026-12-23 | 1.11 | Churned customer renamed to lapsed customer, 120 days confirmed (D-073) |
| 2026-12-23 | 1.12 | Deliveries of 25 days or more stay in the late rate and leave delivery days (D-074) |
| 2026-12-23 | 1.13 | CM3 reported as recorded and adjusted for orders without CM2 (D-076) |
