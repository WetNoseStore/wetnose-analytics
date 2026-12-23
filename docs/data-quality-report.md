# Data Quality Report

| | |
| --- | --- |
| Version | 1.8 · 2026-12-23 |
| Owner | Daria Natakhina |
| Phase | 2, data quality and modeling |
| Scope | Store database (Postgres), 18 tables, full load of 2026-12-21; support tickets, reviews, CRM events and the marketing workbook, load of 2026-12-22 |
| Related documents | [Source audit](source-audit.md) · [Metrics dictionary](metrics.md) · [Decision log](decision-log.md) |

What is wrong in the data, how many rows it touches, which metrics it moves and what the models do
about it. **Measured** values come from the loads above. **Estimate** is the expected share from the
[source audit](source-audit.md#3-source-details), kept to show where expectation and data differ.

## 1. Summary

| # | Finding | Size | Status |
| --- | --- | --- | --- |
| 1 | Valid order lines were removed as duplicates by the project's own deduplication rule | GMV understated by $95,367 (7.3%), CM2 by $51,021 (16.4%) | Fixed (D-041) |
| 2 | Order lines and order headers agree after the fix | 0 mismatches in 12,806 orders | Verified |
| 3 | Valid orders without CM2 because a cost is missing | 557 orders (4.71%), $76,708 of GMV (5.8%) | Excluded from margin metrics (D-032); no cluster by fulfillment center or month |
| 4 | Discounts below zero or above merchandise value | 313 orders (2.44%), $32,465 of GMV (2.5%) | Recalculated from the promo code (D-035) |
| 5 | Orders dated before the 2025-06-01 launch or in the future | 149 and 23 orders, $15,738 of GMV (1.2%) | Flagged; kept in totals, excluded from cohorts and activity (D-051) |
| 6 | Valid orders with a failed payment | 110 orders (0.93%), $12,176 of GMV (0.9%) | Kept in revenue: Finance confirmed the money was collected (D-053) |
| 7 | Quantity errors: lines of 25 units or more, none with 6–24, stock issued for exactly 20 | 291 lines (1.25%), $391,190, **29.8% of GMV** | Confirmed by Operations; excluded from money metrics, kept for retention (D-057) |
| 8 | Refunds include sales tax and were subtracted from revenue without tax | 1,505 of 1,551 refunds (97.0%) | Fixed: tax removed (D-055); CM2 rose by $6,164 (2.0%) |
| 9 | Most email opens are made by the mail client, not by people | 39,427 of 68,808 opens (57.3%) come within 45 seconds of the send | Excluded; the 10-second limit was too low (D-059) |
| 10 | Google Sheets amounts were read with the wrong decimal separator | $10.3M of ad spend instead of about $125K | Fixed in the loader and verified after the reload: $125,387; a test stops the build if it returns (D-060) |
| 11 | Tickets and reviews: duplicates, scores outside the scale, missing costs | 0.7–3% of rows per check | Cleaned in staging (D-061) |
| 12 | Ad spend rows without a usable amount: missing, negative or outliers | 88 of 5,482 rows (1.6%) | Null with a reason in staging; the campaign average of neighboring days is filled in with the spend model (D-064) |
| 13 | Expected defects that are not in the data | Missing unit cost, repeated return requests, missing fulfillment center, missing ticket time: 0 rows each | No rule needed |

## 2. Valid order lines removed as duplicates

This was an error in the transformation logic, not a defect in the source.

**What happened.** The source contains duplicate order lines with a new `order_item_id`. The first
rule kept one line per order and product (D-031). Customers also buy the same product on two lines
of one order, and the rule removed those lines as well.

**Impact**, valid (not cancelled) orders:

| Metric | Before | After | Understated by |
| --- | --- | --- | --- |
| GMV | $1,217,670.17 | $1,313,037.62 | $95,367.45 (7.3%) |
| CM2 | $259,797.07 | $310,817.79 | $51,020.72 (16.4%) |

1,350 of 11,830 valid orders (11.4%) were affected. CM2 excludes orders with missing cost fields on
both sides. Refunds are net of sales tax and capped (D-055, D-058). The table
includes the bulk orders that were excluded later (D-057).

**How it was fixed.** A repeated line is a duplicate only when it takes the running line total above
`orders.items_amount`; other repeated lines are kept
([`int_order_items__deduplicated`](../dbt/models/intermediate/finance/int_order_items__deduplicated.sql), D-041).

**What guards against it now.** A test compares line totals with the order header for every order.
Reproduce the figures with
[`order_items_dedup_impact`](../dbt/analyses/order_items_dedup_impact.sql).

## 3. Checks passed

`dbt build` on Postgres models and sources: 126 of 126 passed, no warnings.

| Check | Result |
| --- | --- |
| Primary keys unique and not null in all tested tables | No violations |
| Line totals equal `orders.items_amount` within $0.01, after deduplication | 12,806 of 12,806 orders |
| Every order has an existing customer, status and currency | No violations |
| Every order line has an existing order and product, quantity ≥ 1 | No violations |
| Order currency is USD | 12,806 of 12,806 orders |
| Order statuses are known | 5 codes in use, no unknown values |
| At most one payment per order | No violations |
| Discount after cleaning and net revenue are not negative | No violations |

## 4. Source defects

Shares in 4.1–4.3 come from [`postgres_data_quality`](../dbt/analyses/postgres_data_quality.sql) (check name in
the first column): affected rows of the rows where the check applies. GMV covers valid orders only.
Checks overlap, so GMV must not be added up across rows. A dash means the source audit has no estimate.

### 4.1 Orders

| Check | Issue | Estimate | Measured | Metrics affected | Treatment |
| --- | --- | --- | --- | --- | --- |
| `discount_null_with_promo` | Promo code without a discount amount | ~3% of orders have a null discount | 0 of 2,246 | Discounts, net revenue, CM1–CM3 | Recalculated from the promo code (D-035) |
| `discount_negative`, `discount_above_items` | Discount below zero or above merchandise value | — | 89 of 12,806 (0.69%), $10,334 GMV; 224 of 12,806 (1.75%), $22,131 GMV | same | Recalculated from the promo code; 0 without one |
| `total_mismatch` | `total_amount` ≠ items − discount + shipping + tax | ~2% | 48 of 12,233 (0.39%), $4,828 GMV | None | `total_amount` is not used (D-016) |
| `cost_field_null` | Shipping, pick-and-pack or payment cost missing | 2–3% per field | 534 of 11,830 (4.51%), $72,689 GMV | CM2, CM3 | CM2 is null, order excluded from margin metrics (D-032) |
| `cm2_not_computable` | Valid orders without CM2 for any reason | — | 557 of 11,830 (4.71%), $76,708 GMV | CM2, CM3, LTV | Excluded, share reported here |
| `delivered_status_conflict`, `completed_not_delivered` | Delivery date contradicts the order status | ~2.5% of orders, all status conflicts | 0 of 11,667; 40 of 11,707 (0.34%), $2,942 GMV | On-time rate, delivery days | All 40 are returned orders; no delivery date, so excluded from delivery metrics |
| `delivered_within_12_hours` | Delivered within 12 hours of the order | — | 37 of 11,667 (0.32%), $9,430 GMV | Delivery days | Kept: no effect on the median or the late rate |
| `delivered_before_order` | Delivered earlier than ordered | — | 0 of 11,667 | Delivery days | Not needed |
| `delivery_25_days_or_more` | Delivery took 25 days or longer | ~2% | 253 of 11,667 (2.17%), $27,308 GMV | Delivery days | Kept in the late rate, excluded from delivery days (D-074) |
| `future_order` | Order dated in the future | — | 23 of 12,806 (0.18%), $2,313 GMV | Active customers, daily series | Flagged, excluded from cohorts and activity (D-051) |
| `order_before_launch` | Order dated before 2025-06-01 | — | 149 of 12,806 (1.16%), $13,425 GMV | Cohorts, retention | Flagged, excluded from cohorts and activity (D-051) |
| `order_before_signup` | First order earlier than signup | — | 62 of 12,806 (0.48%), $6,323 GMV; 9 of them on an earlier calendar date | 30-day activation | Signup date moved to the first order date and flagged |
| `tax_null` | Sales tax missing | Occasional | 272 of 12,806 (2.12%), $23,977 GMV | None | Tax is excluded from revenue (D-014) |
| `tax_rate_unusual_for_state` | Tax rate differs from the state's usual one | — | 128 of 10,181 (1.26%), $13,207 GMV | None | Tax is excluded from revenue (D-014) |
| `city_variant_format` | City with extra spaces or in one case | ~6% | 690 of 12,806 orders (5.39%); 363 of 7,120 addresses (5.10%) | City breakdowns | Not used in models |
| `state_null` | Shipping state missing | Occasional | 497 of 12,806 (3.88%), $56,748 GMV | Region breakdowns | Kept as null |
| `warehouse_null` | Fulfillment center missing | — | 0 of 12,806 | Fulfillment center breakdowns | Not needed |
| `partial_day_2026_12_14` | About 6.5 overnight hours missing after an outage | One day | 28 of 12,806 (0.22%), $1,619 GMV | Daily series | Not imputed; day excluded from daily baselines (D-038, D-070) |

**Dates before launch.** The earliest order is dated 2017-01-22, while stock movements and purchase
orders start in June 2025, and all 149 orders have a fulfillment center. This points to wrong dates
rather than real earlier sales; the cause is not confirmed. If such an order was the customer's real
first one, the cohort is taken from the next order; `dim_customers.has_invalid_order_date` marks these
customers for sensitivity checks.

**Dates in the future.** An order counts as future-dated if its date is later than the first snapshot
that contains it. The build time alone is not enough: on the same data the count fell from 23 to 22
within half an hour, when the date of one order passed (D-052). For signups the effect is negligible (D-071).

**Deliveries of 25 days or more.** 253 deliveries took 25–46 days, none took 18–24. Customers confirm the delay, but not its length
([`long_deliveries_check`](../dbt/analyses/long_deliveries_check.sql)):

| Deliveries | Orders | With a late-delivery ticket | From TX-CENTRAL | Returns before the recorded delivery | Reviews before it |
| --- | --- | --- | --- | --- | --- |
| On time | 10,219 | 0.0% | 10.0% | 8 of 451 | 3 of 882 |
| Late, under 25 days | 1,195 | 78.8% | 45.9% | 9 of 538 | 0 of 198 |
| 25 days or more | 253 | 90.9% | 14.2% | 2 of 49 | 0 of 29 |

Tickets arrive 3.4 days after the order on average in both late groups, so they do not show when the parcel came. These orders count as late
(late rate 12.4%); their delivery time is left out of delivery days (D-074).

**2026-12-14.** 28 orders were recorded that day, against an average of about 22 per day since launch.
The daily total does not show the outage. Against the previous eight Mondays (37 on average) the day is 24% lower, so it stays excluded (D-070).

### 4.2 Lines, payments and returns

| Check | Issue | Estimate | Measured | Metrics affected | Treatment |
| --- | --- | --- | --- | --- | --- |
| `duplicate_line` | Duplicate order line with a new ID | — | 352 of 23,692 (1.49%) | GMV, COGS, units | Removed (D-041) |
| `repeated_product_valid` | Same product on several valid lines (not a defect) | — | 1,535 of 23,692 (6.48%), $95,367 GMV | same | Kept (D-041) |
| `quantity_25_or_more` | 25 units or more on one line | — | 291 of 23,340 (1.25%), $391,190 GMV | GMV, AOV, CM1–CM3, LTV | Excluded from money metrics (D-057) |
| `unit_cost_null` | Unit cost missing | 2–3% | 0 of 23,340 | CM1–CM3 | CM1 and CM2 would be null (D-043) |
| `failed_on_valid_order`, `paid_on_cancelled_order` | Payment status contradicts the order status | — | 110 of 11,830 (0.93%), $12,176 GMV; 0 of 976 | GMV, net revenue, CM1–CM3 | Flagged (`has_failed_payment`), kept in revenue (D-053) |
| `amount_mismatch` | Payment amount ≠ order total | — | 0 of 12,806 | None | Payment amount is not used for revenue |
| `repeated_request_for_line` | Several return requests for one line | — | 0 of 1,751 | Refunds, return rate | All kept; rejected requests carry no refund (D-032) |
| `returned_above_ordered` | More units returned than ordered | — | 0 of 1,751 | Refunds, COGS | Not needed |
| `return_line_missing` | Return points to a missing line | — | 0 of 1,751 | COGS | Not needed |
| `requested_before_order` | Return requested before the order | — | 0 of 1,751 | Return timing | Not needed |
| `requested_before_delivery` | Return requested before delivery | — | 19 of 1,683 (1.13%) | Return timing | Return kept; to be excluded from return timing |
| `refund_above_paid` | Refund more than 10% above the amount paid | — | 30 of 1,551 (1.93%) | Refunds, CM1–CM3 | Capped at the price paid (D-058): refunds $1,577 lower, of which $679 on orders kept in money metrics |
| `return_shipping_cost_null` | Return label cost missing | 2–3% | 28 of 1,655 (1.69%) | CM2, CM3 | CM2 is null (D-032) |
| `return_handling_cost_null` | Return handling cost missing | 2–3% | 0 of 1,655 | CM2, CM3 | CM2 is null (D-032, D-050) |

**Large quantities.** These quantities are errors. The data pointed to it, and Operations confirmed that
the store does not sell wholesale ([SQ-1](stakeholder-questions.md)).

| Sign | What the data shows |
| --- | --- |
| Gap in quantities | Lines have at most 5 units or at least 25, none has 6–24. Real wholesale demand would normally fill the gap |
| Stock ledger | For all 265 of these lines with a sale movement, exactly 20 units were issued, whatever quantity was ordered |
| Buyers | 261 valid orders come from 252 customers, so almost nobody repeats such an order |
| Payments | Amounts match the order totals, so the error shows only in the quantity |

The ledger does not give the true quantity either: 20 units on every line looks like a cap, so sold
quantities are not corrected from it. Units and amounts of these orders are null in `fct_orders`, and the
orders still count for retention (D-057). What they did to the metrics, as recorded
([`bulk_orders_impact`](../dbt/analyses/bulk_orders_impact.sql)):

| Valid orders | Orders | GMV | AOV | CM2 | CM2 per order | Orders with negative CM2 |
| --- | --- | --- | --- | --- | --- | --- |
| Regular | 11,569 | $906,681 | $78.04 | $194,935 | $17.68 | 14.0% |
| Bulk | 261 (2.2%) | $406,356 (30.9%) | $1,507.72 | $115,883 (37.3%) | $471.07 | 8.1% |

With them AOV was $109.59, 40% too high; without them it is $78.04. GMV here is for whole orders; the
$391,190 above covers only the large lines.

**Prices and costs.** No outliers, so nothing is removed or capped (D-075). Each value is compared with the median of comparable orders
([`cost_outliers`](../dbt/analyses/cost_outliers.sql)), valid orders without bulk orders:

| Field | Rows | Median | 99th percentile | Maximum | Highest ratio to comparable orders | Above 2× |
| --- | --- | --- | --- | --- | --- | --- |
| Unit price | 20,835 | $25.49 | $84.99 | $90.99 | 1.2 | 0 |
| Unit cost | 20,835 | $9.74 | $34.65 | $37.91 | 1.2 | 0 |
| Shipping cost | 11,343 | $10.71 | $67.64 | $133.53 | 2.5 | 62 |
| Fulfillment cost | 11,437 | $2.95 | $6.50 | $9.10 | 2.0 | 0 |
| Payment fee | 11,398 | $2.33 | $9.38 | $15.50 | 1.4 | 0 |
| Return label | 1,464 | $5.32 | $39.59 | $50.81 | 2.2 | 3 |
| Return handling | 1,537 | $2.20 | $2.80 | $3.40 | 1.6 | 0 |

No value is negative or zero (return costs of 0 are valid and left out), above 4 times the usual level or below a quarter of it. 213 shipping costs
(1.9%) have fewer than five comparable orders and are not compared. The largest values do not carry the findings
([`large_values_impact`](../dbt/analyses/large_values_impact.sql)):

| Scenario | CM2 per order | Unprofitable orders | Share of loss on refunded orders | CM2 per order, October and November 2026 |
| --- | --- | --- | --- | --- |
| As recorded | $17.68 | 14.0% | 88.6% | $18.34, $13.67 |
| Order and return costs capped at the 99th percentile | $17.98 | 14.0% | 88.2% | $18.75, $14.33 |
| Without the 1% highest and 1% lowest CM2 | $18.49 | 13.3% | 82.7% | $18.78, $15.18 |

**Stock ledger.** Issued units differ from the order line on 265 of 21,443 lines (1.24%), all of them the
large lines above. Stock was also issued for 313 lines that are duplicates by the order header.
Inventory is out of scope (D-002).

### 4.3 Customers and subscriptions

| Check | Issue | Estimate | Measured | Metrics affected | Treatment |
| --- | --- | --- | --- | --- | --- |
| `signup_in_future`, `signup_before_launch` | Signup date in the future or before launch | ~1% | 25 of 6,081 (0.41%); 29 of 6,081 (0.48%) | Signups, CPL | Flagged and excluded from signup counts |
| `channel_missing` | Acquisition channel empty | ~6% | 343 of 6,081 (5.64%) | CAC, LTV by channel | `unknown` |
| `channel_unmapped` | Channel value not in the mapping | — | 0 of 5,738 | same | `unknown`; add the spelling to `channel_aliases` (D-033) |
| `channel_variant_spelling` | Several spellings of one channel | — | 664 of 5,738 (11.57%) | same | Mapped to one value (D-033) |
| `utm_missing_paid_channel` | Paid signup without a campaign | ~15% | 559 of 3,748 (14.91%) | CPL by campaign | Kept as null |
| `utm_variant_format` | Campaign name in a different format | ~5% | 195 of 3,393 (5.75%) | same | Lowercase, trimmed, `_` as separator |
| `duplicate_subscription` | Same customer and product, started within 48 hours | Rare | 5 of 403 active or paused (1.24%) | Active subscriptions, churn | Earliest copy kept (D-072), applied with the subscription model |
| `cancelled_before_start`, `cancelled_at_differs_from_event` | Cancellation date before the start and different from the event log | — | 8 of 499 (1.60%), the same number in both checks | Subscription lifetime, churn | Date taken from `subscription_events` (D-072), applied with the subscription model |
| `subscription_order_after_cancel` | Subscription order after cancellation | — | 8 of 2,004 (0.40%), $314 GMV | Subscription revenue share | Kept: the order was paid |
| `cancel_reason_variant` | Different spelling of a cancellation reason | — | 18 of 494 (3.64%) | Cancel reason breakdown | Normalized in staging |
| `cancel_reason_missing` | Cancelled without a reason | — | 5 of 499 (1.00%) | Cancel reason breakdown | Kept as null |
| `cancelled_at_missing` | Cancelled without a date | — | 0 of 499 | Subscription churn | Not needed |

### 4.4 Support tickets

File exports are measured by [`storage_data_quality`](../dbt/analyses/storage_data_quality.sql), load of
2026-12-22. Treatment follows D-061 in the `stg_storage__*` models, unless the row
names the marts: links to orders (D-065), averages and timing are handled there.

| Check | Issue | Estimate | Measured | Metrics affected | Treatment |
| --- | --- | --- | --- | --- | --- |
| `duplicate_same_id` | Repeated `ticket_id` | — | 57 of 2,870 (1.99%), $249 | Tickets per 100 orders, support cost | One row per ID |
| `duplicate_new_id` | Same ticket under a new ID within 5 seconds | — | 22 of 2,813 (0.78%), $107 | same | Removed |
| `order_not_found` | Order does not exist | — | 39 of 2,870 (1.36%), $194 | Tickets by order attributes | Ticket kept; order set to null in the marts (D-065) |
| `ticket_before_order` | Ticket earlier than its order | — | 44 of 2,831 (1.55%) | Time from order to ticket | Excluded from timing |
| `csat_missing` | Not rated | ~12% | 308 of 2,870 (10.73%) | CSAT | Kept as null |
| `csat_out_of_range` | Score 0 or 6 | ~2% | 66 of 2,562 (2.58%) | CSAT | Null |
| `handle_minutes_missing`, `agent_cost_missing` | Handling time and cost missing | — | 87 of 2,870 (3.03%), the same number in both checks | Support cost | Null; counted at the average cost |
| `handle_minutes_outlier` | Handling time above 4× the usual for the category and channel | ~0.7% | 18 of 2,783 (0.65%), $752 | Support cost | Time and cost null; counted at the average cost |
| `created_at_missing`, `created_at_month_first` | Time missing or in `MM/DD/YYYY` | ~3% missing | 0 of 2,870 | — | Not needed |
| `category_variant_spelling` | Different spelling of a category | — | 0 of 2,870 | — | Not needed |
| `user_not_found`, `user_differs_from_order` | Unknown customer, or not the customer of the order | — | 0 of 2,870; 0 of 2,831 | — | Not needed |

Amounts are agent cost.

### 4.5 Reviews

| Check | Issue | Estimate | Measured | Metrics affected | Treatment |
| --- | --- | --- | --- | --- | --- |
| `duplicate_same_id`, `duplicate_new_id` | Repeated review with the same or a new ID | — | 16 of 1,177 (1.36%); 11 of 1,161 (0.95%) | Average rating | One row per review |
| `rating_as_text` | `5 stars`, `3/5`, `five` | — | 17 of 1,165 (1.46%) | same | Converted to a number |
| `rating_out_of_range` | Rating outside 1–5 | — | 15 of 1,148 (1.31%) | same | Null |
| `rating_missing` | No rating | — | 12 of 1,177 (1.02%) | same | Kept as null |
| `text_missing` | Rating without text | — | 100 of 1,177 (8.50%) | Text analysis | Kept as null |
| `text_padded`, `text_all_caps`, `text_broken_encoding` | Text format | — | 42 (3.90%), 4 (0.37%) and 1 (0.09%) of 1,077 | Text analysis | Text stays in raw (D-065) |
| `date_month_first` | Date in `MM/DD/YYYY` | — | 31 of 1,177 (2.63%) | Rating trend | Parsed; no time of day |
| `review_before_delivery` | Review earlier than delivery | — | 3 of 1,105 (0.27%) | Time from delivery to review | Excluded from timing |
| `order_not_found` | Order does not exist | — | 19 of 1,177 (1.61%) | Rating by order attributes | Review kept; order set to null in the marts (D-065) |
| `user_id_missing` | No customer | — | 19 of 1,177 (1.61%) | Rating by customer segment | Taken from the order in the marts (D-065) |
| `product_not_in_order`, `ticket_not_found` | Product or ticket does not match | — | 0 of 1,158; 0 of 325 | — | Not needed |

### 4.6 CRM events

| Check | Issue | Estimate | Measured | Metrics affected | Treatment |
| --- | --- | --- | --- | --- | --- |
| `open_within_45_seconds` | Automated open by the mail client | — | 39,427 of 68,808 (57.30%) | Human open rate, CTOR | Kept in staging, excluded in `fct_crm_events` (D-059) |
| `duplicate_event_id` | Repeated event | ~1% | 2,077 of 213,134 (0.97%) | All CRM metrics | One row per ID |
| `event_type_variant` | Different spelling of an event type | ~4% | 8,510 of 213,134 (3.99%); unknown types: 0 | All CRM metrics | Mapped to one value |
| `time_month_first` | `MM/DD/YYYY HH:MM`, no seconds | ~5% | 10,697 of 213,134 (5.02%) | Delay between send and open | Parsed; open delay not reliable below one minute |
| `user_id_missing` | Anonymous open or click | — | 784 of 213,134 (0.37%) | Metrics by customer | Customer taken from the send with the same `message_id` |
| `click_without_open` | Email click without an open | — | 68 of 4,689 (1.45%) | CTOR | Not a defect: images are blocked, the click is real |
| `user_not_found`, `related_order_not_found`, `attributed_order_not_found` | Link to a missing record | — | 0 | — | Not needed |
| `event_without_send`, `event_before_send`, `activity_after_bounce`, `sent_after_unsubscribe` | Impossible order of events | — | 0 | — | Not needed |
| `sent_before_signup`, `attributed_order_outside_48_hours` | Time outside the expected range | — | 0 of 131,681; 0 of 1,196 | — | Confirms UTC (D-062) |

**Automated opens.** The delay between send and open has two separate groups
([`crm_open_delay`](../dbt/analyses/crm_open_delay.sql), events with seconds, without duplicates):

| Delay | Opens | Share |
| --- | --- | --- |
| Up to 41 seconds | 39,047 | 57.3% |
| 41–60 seconds | 14 | 0.0% |
| Over 1 minute | 29,095 | 42.7% |

The earlier limit of 10 seconds caught only 11.7% of opens. Counting the rest as human would have more
than doubled the open rate.

### 4.7 Marketing workbook

Ad spend comes from the `daily_spend` tab, measured by
[`marketing_data_quality`](../dbt/analyses/marketing_data_quality.sql), load of 2026-12-22: 5,482 rows and
$125,387 as recorded. Treatment follows D-064: `stg_sheets__daily_spend` cleans the rows, missing
amounts and days are filled in with the spend model. The source audit has no
estimates for these checks. Amounts are recorded spend.

| Check | Issue | Measured | Metrics affected | Treatment |
| --- | --- | --- | --- | --- |
| `duplicate_row` | Repeated row | 41 of 5,482 (0.75%), $914 | Spend, CAC, CPL, ROAS | One row kept |
| `spend_missing` | No amount | 56 of 5,482 (1.02%) | same | Campaign average of neighboring days, flagged |
| `spend_negative` | Amount below zero | 13 of 5,482 (0.24%), −$37 | same | same |
| `spend_outlier` | Amount above 4× the campaign's usual level | 19 of 5,426 (0.35%), $3,826 | same | same |
| `gap_before_channel_day` | Days without spend rows in a channel | 7 of 1,493 (0.47%) | same | Filled only if `campaign_events` shows the campaign live |
| `channel_id_missing`, `channel_id_unknown` | Channel empty or `99` | 105 of 5,482 (1.92%), $2,655; 17 of 5,377 (0.32%), $340 | CAC, CPL, ROAS by channel | Taken from the campaign |
| `channel_not_restorable` | The same, but the campaign name is used by several channels, e.g. `retargeting` | 20 of 122 (16.39%), $374 | same | `unknown`, kept in total spend |
| `spend_as_text`, `platform_revenue_as_text` | `$1,234.50` | 99 of 5,482 (1.81%), $2,421; 53 of 4,469 (1.19%) | Spend, Platform ROAS | Parsed; 0 amounts not parsed |
| `platform_revenue_missing` | No platform revenue | 35 of 4,469 (0.78%) | Platform ROAS | Kept as null |
| `date_month_first` | Date in `MM/DD/YYYY` | 115 of 5,482 (2.10%), $2,421; `campaign_events`: 1 of 84 | Daily spend | Parsed; 0 dates not parsed |
| `channel_text_variant`, `event_variant` | Extra spaces or a different case | 2 of 6 channels; 6 of 84 events (7.14%) | Channel names, campaign status | Trimmed, one spelling |
| `pause_without_reason` | Pause without a reason | 3 of 28 (10.71%) | None | Kept as null |
| `clicks_above_impressions`, `campaign_without_signups` | More clicks than impressions; campaign without any signup | 0 of 4,469 each | — | Not needed |

**Effect on CAC.** Duplicates and outliers raise recorded spend, missing and negative amounts lower it.
88 rows (1.6%) have no usable amount. After staging
the total falls from $125,387 to $120,684 (−$4,703, 3.8%): outliers −$3,826, duplicates −$914, negative amounts
+$37. This is a lower bound: the 88 amounts are null until the spend model fills them in.

### 4.8 Cleaning result

Source against staging models, load of 2026-12-22
([`staging_reconciliation`](../dbt/analyses/staging_reconciliation.sql)). Removed rows are duplicates only and
match the checks above.

| Table | Source rows | Staging rows | Removed | Amount before | Amount after |
| --- | --- | --- | --- | --- | --- |
| `support_tickets` | 2,870 | 2,791 | 79 | $13,928 agent cost | $12,821 |
| `reviews` | 1,177 | 1,150 | 27 | — | — |
| `crm_events` | 213,134 | 211,057 | 2,077 | — | — |
| `daily_spend` | 5,482 | 5,441 | 41 | $125,387 spend | $120,684 |
| `campaign_events` | 84 | 84 | 0 | — | — |
| `channels` | 6 | 6 | 0 | — | — |

## 5. Open items

Questions already answered by the business: [stakeholder questions](stakeholder-questions.md).

| Item | Next step |
| --- | --- |
| Customers with an invalid order date | Compare retention with and without them; find the cause in the store platform (D-051) |
| Subscription conflicts | Apply D-072 in the subscription model |
| Cleaned ad spend | Total after filling in the 88 missing amounts: with the spend model (D-064) |

## 6. Reproduce

From `dbt/`, after the load and `dbt build`:

```bash
uv run dbt show --profiles-dir . --select postgres_data_quality --limit 100 --output json
uv run dbt show --profiles-dir . --select order_items_dedup_impact --output json
uv run dbt show --profiles-dir . --select bulk_orders_impact --output json
uv run dbt show --profiles-dir . --select storage_data_quality --limit 100 --output json
uv run dbt show --profiles-dir . --select crm_open_delay --limit 100 --output json
uv run dbt show --profiles-dir . --select marketing_data_quality --limit 100 --output json
uv run dbt show --profiles-dir . --select staging_reconciliation --limit 100 --output json
uv run dbt show --profiles-dir . --select cost_outliers --limit 100 --output json
uv run dbt show --profiles-dir . --select large_values_impact --limit 100 --output json
```

Row counts, key duplicates, null shares and date ranges for every table: `make profile`.

## Changelog

| Date | Version | Change |
| --- | --- | --- |
| 2026-12-23 | 1.8 | Prices and costs checked for outliers, none found (D-075) |
| 2026-12-23 | 1.7 | Rule for deliveries of 25 days or more (D-074) |
| 2026-12-22 | 1.6 | Open items checked in the EDA: missing costs, 2026-12-14, future signups, repeated subscriptions (D-070–D-072); long deliveries (O-021) |
| 2026-12-22 | 1.5 | Cleaning result: rows and amounts before and after staging |
| 2026-12-22 | 1.4 | Cleaning of file exports and the workbook applied in staging; links to orders resolved in the marts (D-065) |
| 2026-12-22 | 1.3 | Marketing workbook: measured shares and spend rules (D-064) |
| 2026-12-22 | 1.2 | Support tickets, reviews and CRM events; automated opens (D-059); Google Sheets amounts (D-060) |
| 2026-12-21 | 1.1 | CM2 restated after the refund cap (D-058) |
| 2026-12-21 | 1.0 | Answers from Operations and Finance: bulk orders excluded from money metrics (D-057), refunds capped (D-058), failed payments confirmed (D-053) |
| 2026-12-21 | 0.9 | Questions the data cannot answer moved to working assumptions, with the effect if wrong |
| 2026-12-21 | 0.8 | Signs of quantity errors and regular vs bulk comparison (D-056); CM2 restated after D-055; tax rate check measured |
| 2026-12-21 | 0.7 | Measured shares for the added checks; bulk orders (D-056), tax in refunds (D-055), subscription conflicts |
| 2026-12-21 | 0.6 | Checks extended to quantities, tax, refunds, subscription dates, addresses and stock movements |
| 2026-12-21 | 0.5 | Rule for failed payments (D-053) |
| 2026-12-21 | 0.4 | GMV of orders with a failed payment; stable rule for future dates (D-052) |
| 2026-12-21 | 0.3 | Rule for orders with an invalid date (D-051) |
| 2026-12-21 | 0.2 | Measured shares for all Postgres checks; findings on order dates, failed payments and 2026-12-14 |
| 2026-12-21 | 0.1 | Postgres section: deduplication error with measured impact, passed checks, list of source defects |
