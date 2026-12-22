# Data Quality Report

| | |
| --- | --- |
| Version | 0.3 · 2026-12-21 |
| Owner | Daria Natakhina |
| Phase | 2, data quality and modeling |
| Scope | Store database (Postgres), 18 tables, full load of 2026-12-21. File exports and the marketing workbook are added once they are loaded |
| Related documents | [Source audit](source-audit.md) · [Metrics dictionary](metrics.md) · [Decision log](decision-log.md) |

What is wrong in the data, how many rows it touches, which metrics it moves and what the models do
about it. **Measured** values come from the load above. **Estimate** is the expected share from the
[source audit](source-audit.md#3-source-details), kept to show where expectation and data differ.

## 1. Summary

| # | Finding | Size | Status |
| --- | --- | --- | --- |
| 1 | Valid order lines were removed as duplicates by the project's own deduplication rule | GMV understated by $95,367 (7.3%), CM2 by $51,021 (16.8%) | Fixed (D-041) |
| 2 | Order lines and order headers agree after the fix | 0 mismatches in 12,806 orders | Verified |
| 3 | Valid orders without CM2 because a cost is missing | 557 orders (4.71%), $76,708 of GMV (5.8%) | Excluded from margin metrics (D-032); clustering not checked yet |
| 4 | Discounts below zero or above merchandise value | 313 orders (2.44%), $32,465 of GMV (2.5%) | Recalculated from the promo code (D-035) |
| 5 | Orders dated before the 2025-06-01 launch or in the future | 149 and 23 orders, $15,738 of GMV (1.2%) | Flagged; kept in totals, excluded from cohorts and activity (D-051) |
| 6 | Valid orders with a failed payment | 110 orders (0.93%) | Open (O-016): they still count as revenue |
| 7 | Expected defects that are not in the data | Missing unit cost, repeated return requests, duplicate subscriptions, missing fulfillment center: 0 rows each | No rule needed |

## 2. Valid order lines removed as duplicates

This was an error in the transformation logic, not a defect in the source.

**What happened.** The source contains duplicate order lines with a new `order_item_id`. The first
rule kept one line per order and product (D-031). Customers also buy the same product on two lines
of one order, and the rule removed those lines as well.

**Impact**, valid (not cancelled) orders:

| Metric | Before | After | Understated by |
| --- | --- | --- | --- |
| GMV | $1,217,670.17 | $1,313,037.62 | $95,367.45 (7.3%) |
| CM2 | $252,094.21 | $303,114.93 | $51,020.72 (16.8%) |

1,350 of 11,830 valid orders (11.4%) were affected. CM2 excludes orders with missing cost fields on
both sides.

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

Shares come from [`postgres_data_quality`](../dbt/analyses/postgres_data_quality.sql) (check name in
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
| `delivered_status_conflict`, `completed_not_delivered` | Delivery date contradicts the order status | ~2.5% of orders, all status conflicts | 0 of 11,667; 40 of 11,707 (0.34%), $2,942 GMV | On-time rate, delivery days | No rule yet |
| `delivered_before_order` | Delivered earlier than ordered | — | 0 of 11,667 | Delivery days | Not needed |
| `delivery_25_days_or_more` | Delivery took 25 days or longer | ~2% | 253 of 11,667 (2.17%), $27,308 GMV | Delivery days | No rule yet; use medians and percentiles |
| `future_order` | Order dated in the future | — | 23 of 12,806 (0.18%), $2,313 GMV | Active customers, daily series | Flagged, excluded from cohorts and activity (D-051) |
| `order_before_launch` | Order dated before 2025-06-01 | — | 149 of 12,806 (1.16%), $13,425 GMV | Cohorts, retention | Flagged, excluded from cohorts and activity (D-051) |
| `order_before_signup` | First order earlier than signup | — | 9 of 12,806 (0.07%), $650 GMV | 30-day activation | Signup date moved to the first order date and flagged |
| `tax_null` | Sales tax missing | Occasional | 272 of 12,806 (2.12%), $23,977 GMV | None | Tax is excluded from revenue (D-014) |
| `state_null` | Shipping state missing | Occasional | 497 of 12,806 (3.88%), $56,748 GMV | Region breakdowns | Kept as null |
| `warehouse_null` | Fulfillment center missing | — | 0 of 12,806 | Fulfillment center breakdowns | Not needed |
| `partial_day_2026_12_14` | About 6.5 overnight hours missing after an outage | One day | 28 of 12,806 (0.22%), $1,619 GMV | Daily series | Not imputed; day excluded from daily baselines (D-038), under review (O-017) |

**Dates before launch.** The earliest order is dated 2017-01-22, while stock movements and purchase
orders start in June 2025, and all 149 orders have a fulfillment center. This points to wrong dates
rather than real earlier sales; the cause is not confirmed. If such an order was the customer's real
first one, the cohort is taken from the next order; `dim_customers.has_invalid_order_date` marks these
customers for sensitivity checks.

**2026-12-14.** 28 orders were recorded that day, against an average of about 22 per day since launch.
The daily total does not show the outage; the missing hours have to be checked by hour (O-017).

### 4.2 Lines, payments and returns

| Check | Issue | Estimate | Measured | Metrics affected | Treatment |
| --- | --- | --- | --- | --- | --- |
| `duplicate_line` | Duplicate order line with a new ID | — | 352 of 23,692 (1.49%) | GMV, COGS, units | Removed (D-041) |
| `repeated_product_valid` | Same product on several valid lines (not a defect) | — | 1,535 of 23,692 (6.48%) | same | Kept (D-041) |
| `unit_cost_null` | Unit cost missing | 2–3% | 0 of 23,340 | CM1–CM3 | CM1 and CM2 would be null (D-043) |
| `failed_on_valid_order`, `paid_on_cancelled_order` | Payment status contradicts the order status | — | 110 of 11,830 (0.93%); 0 of 976 | GMV, net revenue, CM1–CM3 | Open (O-016): payment status is not used for revenue |
| `amount_mismatch` | Payment amount ≠ order total | — | 0 of 12,806 | None | Payment amount is not used for revenue |
| `repeated_request_for_line` | Several return requests for one line | — | 0 of 1,751 | Refunds, return rate | All kept; rejected requests carry no refund (D-032) |
| `returned_above_ordered` | More units returned than ordered | — | 0 of 1,751 | Refunds, COGS | Not needed |
| `return_line_missing` | Return points to a missing line | — | 0 of 1,751 | COGS | Not needed |
| `requested_before_order` | Return requested before the order | — | 0 of 1,751 | Return timing | Not needed |
| `return_shipping_cost_null` | Return label cost missing | 2–3% | 28 of 1,655 (1.69%) | CM2, CM3 | CM2 is null (D-032) |
| `return_handling_cost_null` | Return handling cost missing | 2–3% | 0 of 1,655 | CM2, CM3 | CM2 is null (D-032, D-050) |

### 4.3 Customers and subscriptions

| Check | Issue | Estimate | Measured | Metrics affected | Treatment |
| --- | --- | --- | --- | --- | --- |
| `signup_in_future`, `signup_before_launch` | Signup date in the future or before launch | ~1% | 25 of 6,081 (0.41%); 29 of 6,081 (0.48%) | Signups, CPL | Flagged and excluded from signup counts |
| `channel_missing` | Acquisition channel empty | ~6% | 343 of 6,081 (5.64%) | CAC, LTV by channel | `unknown` |
| `channel_unmapped` | Channel value not in the mapping | — | 0 of 5,738 | same | `unknown`; add the spelling to `channel_aliases` (D-033) |
| `channel_variant_spelling` | Several spellings of one channel | — | 664 of 5,738 (11.57%) | same | Mapped to one value (D-033) |
| `utm_missing_paid_channel` | Paid signup without a campaign | ~15% | 559 of 3,748 (14.91%) | CPL by campaign | Kept as null |
| `utm_variant_format` | Campaign name in a different format | ~5% | 195 of 3,393 (5.75%) | same | Lowercase, trimmed, `_` as separator |
| `duplicate_subscription` | Same customer, product and start time | Rare | 0 of 902 | Active subscriptions, churn | Not needed |
| `cancel_reason_missing` | Cancelled without a reason | — | 5 of 499 (1.00%) | Cancel reason breakdown | Kept as null |
| `cancelled_at_missing` | Cancelled without a date | — | 0 of 499 | Subscription churn | Not needed |

## 5. Open items

| Item | Next step |
| --- | --- |
| Customers with an invalid order date | Compare retention with and without them; find the cause in the store platform (D-051) |
| Failed payments on valid orders | Measure their GMV; confirm with Finance whether the money was collected (O-016) |
| 2026-12-14 | Compare orders by hour with other days (O-017) |
| Checks marked "No rule yet" | Only `completed_not_delivered` and `delivery_25_days_or_more` have affected rows: decide the rule before delivery metrics are locked |
| Refund amount: tax content and level | O-006, O-008 |
| Missing costs may cluster by fulfillment center or period | Compare orders with and without CM2 before baselines are locked |
| File exports and marketing workbook | Add sections after the first load |

## 6. Reproduce

From `dbt/`, after the Postgres load and `dbt build`:

```bash
uv run dbt show --profiles-dir . --select postgres_data_quality --limit 100 --output json
uv run dbt show --profiles-dir . --select order_items_dedup_impact --output json
```

Row counts, key duplicates, null shares and date ranges for every table: `make profile`.

## Changelog

| Date | Version | Change |
| --- | --- | --- |
| 2026-12-21 | 0.3 | Rule for orders with an invalid date (D-051) |
| 2026-12-21 | 0.2 | Measured shares for all Postgres checks; findings on order dates, failed payments and 2026-12-14 |
| 2026-12-21 | 0.1 | Postgres section: deduplication error with measured impact, passed checks, list of source defects |
