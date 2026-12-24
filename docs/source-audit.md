# Source Audit

| | |
| --- | --- |
| Version | 1.4 · 2026-12-23 |
| Owner | Daria Natakhina |
| Phase | 1, framing and data ingestion |
| Related documents | [Charter](charter.md) · [Metrics dictionary](metrics.md) · [Decision log](decision-log.md) · [Data quality report](data-quality-report.md) · [ADRs](decisions/) |

What each source contains, who owns it, how it is accessed and refreshed, what it can and cannot
support in the [metrics dictionary](metrics.md), and what has to be fixed or decided before
baselines are locked in Phase 2. The column-level contract for every raw table is the dbt source
YAML in [`dbt/models/staging/`](../dbt/models/staging/); this document does not repeat it.

**Measurement status.** Postgres volumes and defect shares come from the full load of 2026-12-21, file
exports and the marketing workbook from the load of 2026-12-22. `make profile` reproduces row counts,
duplicate keys, null shares and date ranges from the raw layer.

## 1. Summary

Three sources, 24 raw tables, about 18 months of history since the 2025-06-01 store launch.
Every metric in the dictionary has a source. Two rely on a proxy, one (CRM incremental lift)
cannot be computed as defined, and one defect in the existing models was found and fixed.

| # | Finding | Impact | Resolution |
| --- | --- | --- | --- |
| 1 | `promo_codes.discount_type` holds `percentage` / `fixed_amount`; order economics expected `percent`, so every percentage code would have been applied as a fixed $10/$15/$20 discount when the order discount had to be recalculated | Discounts, net revenue, CM1–CM3 on recalculated orders | Fixed: mapped in staging, `accepted_values` test and unit test ([D-035](decision-log.md#data-modeling)) |
| 2 | Orders and subscriptions are overwritten in place: no status history, no `shipped_at` or `cancelled_at` | Cancellation timing, in-transit vs pre-shipment split, warehouse vs carrier delay, point-in-time active subscriptions | Daily SCD2 snapshots from the first production run ([D-036](decision-log.md#data-modeling)); proxy for history before that (G-02) |
| 3 | Some test fixtures did not match the real export layout, so the loader was tested against a different file | Contract drift would pass CI | Fixtures aligned; a contract test now compares fixture headers with the source YAML ([D-037](decision-log.md#architecture-and-tooling)) |
| 4 | CRM events cover only customers with marketing consent (~88%); no consent or suppression list is exported | Incremental lift: recipients vs non-recipients is confounded with consent | Holdout in the pilot (D-023) or a consent export ([O-012](decision-log.md#open-decisions)) |
| 5 | In `daily_spend` a missing day and a paused campaign look the same | Spend, CAC, CM3 | Days filled only when `campaign_events` shows the campaign live ([D-064](decision-log.md#data-modeling)) |
| 6 | File-source freshness is measured on `_loaded_at`, i.e. load time: a stale upstream file passes | Silent staleness of tickets, reviews, CRM, spend | Recency tests on business timestamps in staging ([D-066](decision-log.md#data-modeling)) |
| 7 | Storage was read with the Supabase service-role key (full project admin) | Security: the pipeline could write and delete in the store project | Done: dedicated read-only user for the bucket ([D-079](decision-log.md#data-loading-and-security)) |
| 8 | 2026-12-14: about 6.5 overnight hours of store activity are missing after an upstream outage, not backfilled | Daily series, anomaly baselines | Day flagged as partial, not imputed ([D-038](decision-log.md#data-modeling)) |

## 2. Source inventory

| Source | System and content | Business owner | Access | Raw dataset | Load | Upstream refresh (UTC) |
| --- | --- | --- | --- | --- | --- | --- |
| Store database | Supabase Postgres, schema `public`: customers, catalog, orders, payments, returns, subscriptions, fulfillment centers, inventory, purchasing | Head of Operations (orders, fulfillment, returns, inventory); CMO (signup channel, promo codes); CRM Manager (subscriptions); Finance (costs). System owner: Engineering | Read-only role `analytics_reader` via Session pooler; secret `ANALYTICS_DB_URI` ([Setup](setup.md#read-only-postgres-role)) | `raw_postgres`, native types | dlt `sql_table`: replace or merge with lookback ([ADR 0003](decisions/0003-load-strategies.md)) | Daily batch from 13:23, catches up to 7 missed days |
| File exports | Supabase Storage, private bucket `wn_support`: helpdesk tickets, reviews, ESP event log | Head of Operations (tickets); CRM Manager (reviews, CRM events) | Read-only Supabase Auth user, one bucket ([D-079](decision-log.md#data-loading-and-security)) | `raw_storage`, all business columns as text ([ADR 0002](decisions/0002-raw-as-text.md)) | Whole file, replace | Tickets and reviews with the store batch (13:23); CRM 14:07 |
| Marketing workbook | Google Sheets, tabs `channels`, `daily_spend`, `campaign_events` | CMO | Service account with Viewer access; `GOOGLE_SHEET_ID`, `GOOGLE_SERVICE_ACCOUNT_JSON` | `raw_sheets`, cell values as text (D-060) | Whole tab, replace | 13:53 |

All upstream refreshes finish by about 14:10 UTC. ELT runs at 14:45 UTC, full raw reload on Sundays
([elt.yml](../.github/workflows/elt.yml)). Money is in USD; database timestamps are UTC.

## 3. Source details

Legend. **Load:** `R` full replace; `M60` merge by primary key with a 60-day lookback on the cursor
column; `M8` the same with 8 days. **Volume:** `~` owner estimate (2026-12-15), no mark = measured (Postgres on
2026-12-21, file exports and Google Sheets on 2026-12-22). **PII:** direct (identifies a person), quasi (identifies in
combination), none.

### 3.1 Store database (Postgres)

No table has `updated_at`; mutable tables are merged with a lookback window and fully reloaded weekly.
Foreign keys are enforced except `inventory_movements.order_id`, `order_item_id`, `return_id`.

| Table | Grain | Keys | Load | Volume | Fields used by metrics | Known quality issues | PII |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `users` | Signup | PK `user_id`; unique `email` | R | 6,081 | `created_at`, `acquisition_channel`, `utm_campaign` | Signup dates in the future (0.4%) or before launch (0.5%); `acquisition_channel` 5.6% null, 11.6% of the rest in a variant spelling; `utm_campaign` missing for 14.9% of paid signups, 5.7% of values in another format; `phone` 10.0% null | Direct: `email`, `first_name`, `last_name`, `phone`; secret: `password_hash` |
| `addresses` | Address version per user | PK `address_id`; FK `user_id` | R | 7,120 | `province_state` (region fallback) | City misspelled or wrong case (~6%); several rows per user, current = latest default | Direct: `street`; quasi: `city`, `postal_code` |
| `orders` | Order | PK `order_id`; FK `user_id`, `status_id`, `currency_id`, `promo_code_id`, `subscription_id`, `warehouse_id` | M60 on `created_at` | 12,806, +17–24/day | `created_at`, `status_id`, `promo_code_id`, `subscription_id`, `warehouse_id`, `items_amount`, `discount_amount`, `shipping_amount`, `estimated_delivery_date`, `delivered_at`, `shipping_province_state`, `shipping_cost`, `fulfillment_cost`, `payment_fee` | Status overwritten, no status timestamps; `discount_amount` negative (0.7%) or above items (1.7%), null only without a promo code (2.4%); `total_amount` mismatches (0.4%, not used); completed or returned without a delivery date (0.3%); delivery of 25 days or longer (2.2%); null `shipping_cost` 2.0%, `payment_fee` 1.5%, `fulfillment_cost` 1.1%, `tax_amount` 2.1%, `shipping_province_state` 3.9%; order dates in the future (0.2%, D-051) or before launch (1.2%) | Direct: `shipping_street`; quasi: `shipping_city`, `shipping_postal_code` |
| `order_items` | Order line | PK `order_item_id`; FK `order_id`, `product_id` | R | 23,692 | `quantity`, `unit_price`, `unit_cost` | Duplicate lines with a new ID, not in order totals; the same product can also be on several valid lines (D-041): 1.5% and 6.5% of lines; `unit_cost` has no nulls | None |
| `payments` | Payment, one per order | PK `payment_id`; FK `order_id` | M60 on `created_at` | 12,806 | `payment_method` (dimension only) | Status `failed` on 0.9% of valid orders; not used for revenue or fees | None |
| `returns` | Return request per order line | PK `return_id`; FK `order_id`, `order_item_id` | M60 on `requested_at` | 1,751 | `refund_amount`, `status`, `requested_at`, `return_shipping_cost`, `return_handling_cost`, `disposition`, `reason` | `refund_amount` includes sales tax (D-055), 1.9% of refunds exceed the amount paid; `return_shipping_cost` null on 1.7% of non-rejected returns, `return_handling_cost` on none; a return requested more than 60 days after its order is picked up only by the weekly reload | None |
| `subscriptions` | Subscription (current state) | PK `subscription_id`; FK `user_id`, `product_id` | R | 902 | `status`, `started_at`, `cancelled_at`, `cancel_reason`, `frequency_days` | State overwritten; `cancel_reason` in variant spellings, empty for 1.0% of cancelled | None |
| `subscription_events` | Subscription event | PK `event_id`; FK `subscription_id` | M8 on `event_at` | 2,206 | `event_type`, `event_at`, `old_value`, `new_value` | Rows can arrive up to 7 days late (upstream catch-up) | None |
| `products` | SKU (current) | PK `product_id`; unique `sku` | R | 48 | `category_id`, `pet_type`, `weight_lb` | `price`, `cost_price` are current values; historical values are on `order_items` | None |
| `categories` | Category, two levels | PK `category_id`; FK `parent_id` | R | 8 | `name`, `parent_id` | — | None |
| `promo_codes` | Promo code | PK `promo_code_id`; unique `code` | R | 4 | `code`, `discount_type`, `discount_value` | `discount_type` values differ from the earlier model assumption (finding 1, fixed) | None |
| `currencies` | Currency | PK `currency_id`; unique `code` | R | 2 (USD, CAD) | `code` | CAD present but unused; a non-USD order stops the build (D-042) | None |
| `order_statuses` | Status | PK `status_id`; unique `code` | R | 8 | `code` | 5 of 8 codes are used: `completed` 10,993, `cancelled` 976, `returned` 714, `shipped` 74, `processing` 49 orders; `pending`, `paid`, `delivered` have none (D-048) | None |
| `warehouses` | Fulfillment center | PK `warehouse_id`; unique `code` | R | 3 | `code` | — | None |
| `inventory` | Product × fulfillment center (current stock) | PK (`product_id`, `warehouse_id`) | R | 144 | — | Current state only; history comes from `inventory_movements` | None |
| `purchase_orders` | Supplier PO | PK `po_id` | R | 1,247 | `expected_at`, `received_at`, `received_qty` | ~10% arrive 5–14 days late, ~5% short-shipped (business behavior, not defects) | None |
| `inventory_lots` | Received lot | PK `lot_id` | R | 2,075 | `expires_at`, `on_hold` | — | None |
| `inventory_movements` | Stock movement | PK `movement_id` | M8 on `occurred_at` | 25,105 | `movement_type`, `quantity` (stockouts: `stock_hold` / `stock_release`, negative stock) | Rows up to 7 days late | None |

**Known incident.** 2026-12-14: about 6.5 overnight hours of store activity (signups, orders,
subscription events, tickets, reviews) are missing; the gap was not backfilled (D-038).

### 3.2 File exports (Supabase Storage)

Each file is rewritten in full upstream and replaced in raw. All business columns land as text;
parsing and typing happen in staging. Timestamps carry no offset and are UTC (D-062).

| File → table | Grain | Keys | Mechanics | Volume | Fields used by metrics | Known quality issues | PII |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `support_tickets.json` → `support_tickets` | Ticket | `ticket_id`; joins `user_id`, `order_id` | Helpdesk export, daily append, file rewritten | 2,870 | `issue_category`, `csat_score`, `created_at`, `agent_cost_usd`, `handle_minutes` | Duplicates with the same or a new `ticket_id`; `order_id` pointing to non-existent orders; ticket earlier than its order (1.6%); `csat_score` null (10.7%) or out of range 0/6 (2.6%); `handle_minutes` and `agent_cost_usd` null together (3.0%) or outliers (0.7%) | None (pseudonymous IDs) |
| `reviews.csv` → `reviews` | Review | `review_id`; joins `order_id`, `user_id`, `product_id`, `ticket_id` | Reviews export, daily append, file rewritten | 1,177 | `rating`, `review_date`, `product_id` | Duplicates with the same or a new `review_id` (2.3%); rating as text (1.5%), out of range (1.3%) or missing (1.0%); missing text (8.5%); `MM/DD/YYYY` dates (2.6%); self-selected reviewers (J-shaped ratings) | Quasi: `review_text` (free text may contain names or addresses) |
| `crm_events.csv` → `crm_events` | Email or SMS event | `event_id` (dedupe), `message_id` (one send); joins `user_id`, `related_order_id`, `subscription_id`, `attributed_order_id` | ESP export, file rebuilt daily; past events keep their IDs, new events are added | 213,134 | `event_type`, `event_time`, `message_id`, `campaign_type`, `channel`, `attributed_order_id` | ~1% duplicate `event_id` (`warn` test, D-013); ~5% `MM/DD/YYYY HH:MM` times; ~4% variant `event_type`; anonymous opens and clicks (null `user_id`); automated opens by Apple Mail Privacy Protection within 41 s of send (57% of opens); clicks without an open; consenting customers only | None (pseudonymous IDs) |

### 3.3 Marketing workbook (Google Sheets)

The source of ad spend. Each tab is read in full on every run as cell values through the Sheets API
(D-060). Defect shares: [data quality report](data-quality-report.md#47-marketing-workbook).

| Tab → table | Grain | Keys | Volume | Fields used by metrics | Known quality issues and notes | PII |
| --- | --- | --- | --- | --- | --- | --- |
| `channels` → `channels` | Channel | `channel_id`; `utm_source` ↔ cleaned `users.acquisition_channel` | 6 | `utm_source`, `channel_type` | Padding in `utm_source`, case in `channel_name`. 1 google (paid_search), 2 instagram, 3 tiktok (paid_social), 4 organic (SEO agency retainer), 5 direct (email platform), 6 offline_store | None |
| `daily_spend` → `daily_spend` | Day × channel × campaign | (`date`, `channel_id`, `campaign`) after cleaning | 5,482 | `spend_usd`, `platform_reported_signups`, `platform_reported_revenue` | Text amounts (`$1,234.50`), nulls, negative credits, outliers; `MM/DD/YYYY` dates; duplicate rows; missing days; `channel_id` null or `99`; no row on days a campaign is paused or not yet launched; fixed costs (`email_platform`, `content_seo_retainer`) mixed with media; platform numbers overstated by design | None |
| `campaign_events` → `campaign_events` | Campaign event | (`date`, `channel_id`, `campaign`, `event`) | 84 | `event`, `date` (explains days without spend) | Variant case and padding in `event`; pause reason missing (10.7%); one `MM/DD/YYYY` date; campaign versions (`_v2`, `_v3`) replace each other with a one-week overlap | None |

Channel history limits comparisons: Instagram spend starts 2025-07-11, TikTok 2025-10-29, the email
platform fee on day 30 and the SEO retainer on day 75 after launch. CRM flows start about 30 days
after launch, so the first month of signups received no welcome series.

## 4. Objects not loaded

| Object | Type | Reason |
| --- | --- | --- |
| `order_economics` | View | Order economics is rebuilt and tested in dbt (D-011). Used once, read-only, to reconcile CM2 (A-6) |
| `inventory_position`, `inventory_losses_monthly` | Views | Derivable from `inventory_movements` and `inventory_lots`; inventory management is out of scope |
| `supply_state` | Table | Technical batch watermark, not business data |

## 5. PII inventory

| Location | Columns | Class | Handling |
| --- | --- | --- | --- |
| `raw_postgres.users` | `email`, `first_name`, `last_name`, `phone` | Direct | Stops at the source layer; staging keeps `user_id`, dates, channel (D-030) |
| `raw_postgres.users` | `password_hash` | Secret | Not granted to `analytics_reader`, not loaded (D-045) |
| `raw_postgres.addresses`, `raw_postgres.orders` | `street`, `shipping_street` | Direct | Not selected past the source layer |
| same | `city`, `postal_code`, `shipping_city`, `shipping_postal_code` | Quasi | Staging keeps state only |
| `raw_storage.reviews` | `review_text` | Quasi (free text) | Not used in metrics; text analysis, if any, runs in notebooks on raw with no export |
| All `user_id` columns | — | Pseudonymous | Kept; required for joins |

Access policy: raw datasets are readable only by the ELT service account and the analysis owner. Source tables with
PII are tagged `contains_pii` in the dbt source YAML and show it in dbt docs.

## 6. Metric coverage matrix

**Coverage:** Full (source supports the definition as written), Partial (usable with a known loss
or cleaning rule), Proxy (definition approximated), Gap (cannot be computed as defined).

### Customers and retention

| Metric | Source fields | Coverage | Risk |
| --- | --- | --- | --- |
| Signups | `users.user_id`, `created_at` | Partial | 0.9% invalid dates flagged and excluded; 2026-12-14 partial |
| New customers | `orders.user_id`, `created_at`, `status_id` | Full | — |
| 30-day activation | `users.created_at`, first valid order | Full | Orders before signup: signup date moved (metrics §10) |
| Repeat rate 90d / 180d, Time to 2nd order | `orders.user_id`, `created_at`, `status_id` | Full | Right-censoring for recent cohorts (KM handles it) |
| Retention Mk, Revenue retention Mk | `orders`, `order_items`, discounts, refunds | Full | Inherits discount and refund issues (G-05, G-06) |
| Survival S(t), Lapsed customer, Reactivation | `orders`, `subscriptions.status`, `subscription_events` | Partial | "No active subscription" at a past date must be rebuilt from `subscription_events`; `subscriptions` holds current state only (G-02) |
| Active customer | as above | Partial | Same as above |
| Dimension: acquisition channel | `users.acquisition_channel` → `channel_aliases` seed | Partial | 5.6% null → `unknown` |
| Dimension: promo code, first-order type | `orders.promo_code_id`, `subscription_id` | Full | — |
| Dimension: fulfillment center | `orders.warehouse_id` → `warehouses.code` | Partial | Null before fulfillment centers opened |
| Dimension: region | `orders.shipping_province_state`, fallback `addresses.province_state` valid at order time | Partial | Occasional nulls; fallback needs the address valid on the order date |

### Revenue and unit economics

| Metric | Source fields | Coverage | Risk |
| --- | --- | --- | --- |
| GMV | `order_items.quantity × unit_price` | Full | After line deduplication (D-041) |
| Discounts | `orders.discount_amount`, `promo_codes.discount_type`, `discount_value` | Partial | 2.4% negative or above items, recalculated from the promo code; recalculation was wrong for percentage codes until D-035 |
| Shipping paid by customer | `orders.shipping_amount` | Full | — |
| Customer refunds, Refund rate | `returns.refund_amount`, `status` | Full | Tax removed at the order's effective rate (D-055) |
| COGS | `order_items.unit_cost`, `returns.disposition`, `quantity` | Full | `unit_cost` has no nulls; a null would make CM null (D-043) |
| Carrier shipping, pick/pack, payment fees | `orders.shipping_cost`, `fulfillment_cost`, `payment_fee` | Partial | Null on 4.5% of valid orders → `cm2_usd` null (D-032); excluded share reported in the data quality report |
| Return logistics | `returns.return_shipping_cost`, `return_handling_cost` | Partial | Label cost null on 1.7% of non-rejected returns |
| Net revenue, AOV, Discount rate | derived | Partial | Inherit discount issues |
| CM1, CM2, CM2 %, Unprofitable order share, Customer CM2 | derived | Partial | Orders with missing costs excluded; bias if missingness clusters by fulfillment center or period (check in Phase 2) |
| Cost of cancelled orders | `orders.status_id` = cancelled, cost fields | Proxy | No shipment timestamp: in-transit = cancelled with `shipping_cost > 0` (G-02) |
| CM3 | Σ CM2, spend | Partial | 1.6% of spend rows without a usable amount are imputed (D-064); inherits CM2 issues |
| Support cost per order | `support_tickets.agent_cost_usd` | Partial | Duplicates, ×10 outliers |

### Marketing and payback

| Metric | Source fields | Coverage | Risk |
| --- | --- | --- | --- |
| Spend | `daily_spend.spend_usd` | Partial | Text amounts, negatives, outliers, duplicates, missing days, `channel_id` 99: D-064 |
| CPL | spend, `users.acquisition_channel` | Full by channel, Partial by campaign | `utm_campaign` missing for 14.9% of paid signups; campaign versions merged by stripping `_vN` |
| Paid CAC | media spend (fixed costs excluded), new customers by channel | Full | Fixed-cost campaigns must be excluded explicitly |
| Blended CAC | all spend incl. fixed costs, all new customers | Full | Retail store operating cost is not in any source; offline_store has no spend |
| Platform ROAS | `platform_reported_revenue`, spend | Full | Overstated by design; reported, never used for payback (D-019) |
| Real ROAS 7d, ROAS inflation | net revenue of channel customers within 7 days of signup, spend | Full | — |
| 12-month LTV | customer CM2 by cohort | Partial | Only cohorts from before 2025-12 have 12 months of actuals; younger cohorts use BG/NBD + Gamma-Gamma |
| LTV:CAC, Payback period | derived | Partial | Inherit LTV and spend risks |

### Subscriptions

| Metric | Source fields | Coverage | Risk |
| --- | --- | --- | --- |
| Active subscriptions (period end) | `subscription_events` (`started`, `paused`, `resumed`, `cancelled`) | Partial | Point-in-time state rebuilt from events; snapshots exist only from the first production run |
| Subscription churn rate, Subscription lifetime | `subscriptions.started_at`, `cancelled_at`, events | Full | Rare duplicate subscription rows |
| Soft signal rate, Signal lead time | `subscription_events.event_type`, `event_at` | Full | Late-arriving events covered by the 8-day window |
| Post-cancel retention 90d | `cancelled_at`, one-off orders | Full | — |
| Subscription revenue share | `orders.subscription_id`, net revenue | Full | — |
| Dimension: cancel reason | `subscriptions.cancel_reason`, `subscription_events.new_value` | Partial | Variant spellings, empty values |

### Fulfillment and delivery

| Metric | Source fields | Coverage | Risk |
| --- | --- | --- | --- |
| On-time rate, Late rate | `orders.delivered_at`, `estimated_delivery_date`, `warehouse_id` | Partial | Delivery of 25 days or longer (2.2%); no delivery date on 0.3% of completed orders; orders in transit are censored |
| Delivery days | `orders.created_at`, `delivered_at` | Partial | Order-to-door only: without `shipped_at`, warehouse handling time cannot be separated from carrier transit, which limits H2 (G-02) |
| Cancellation rate (pre-shipment / in-transit) | `orders.status_id`, `shipping_cost` | Proxy | Split by `shipping_cost > 0`; cancellation date unknown, rate is reported by order creation month |
| Return rate, Return costs | `returns`, `order_items` | Full / Partial | Return cost nulls; returns later than 60 days arrive with the weekly reload |

### CRM

| Metric | Source fields | Coverage | Risk |
| --- | --- | --- | --- |
| Delivered | `crm_events` `sent` − `bounced`, by `message_id` | Full | After deduplication on `event_id` |
| Human open rate | `opened` vs `sent` time per `message_id` | Full | Automated opens cut at 45 s (D-059); anonymous opens joined by `message_id` |
| CTR, CTOR | `clicked`, `opened`, `message_id` | Full | Clicks without an open are valid; count unique `message_id` |
| Unsubscribe rate | `unsubscribed` | Full | — |
| Attributed orders | `attributed_order_id` | Full | Reported only (D-021) |
| Incremental lift | recipients vs comparable non-recipients | Gap | Non-recipients are mostly non-consenting customers, and consent is not exported: comparison is confounded. Needs the pilot holdout or a consent export (O-012) |

### Support and voice of the customer

| Metric | Source fields | Coverage | Risk |
| --- | --- | --- | --- |
| Tickets per 100 orders | `support_tickets` | Partial | Duplicates with a new `ticket_id` deduplicated on (`user_id`, `order_id`, `issue_category`, `created_at`) |
| CSAT | `csat_score` | Partial | ~12% null (not imputed), 0 and 6 excluded |
| Average review rating | `reviews.rating` | Partial | Duplicates, missing ratings; reviewers are self-selected, so the level is biased and only trends and segment differences are interpreted |

## 7. Gaps and risks

| ID | Gap or risk | Affects | Mitigation | Owner | Reference |
| --- | --- | --- | --- | --- | --- |
| G-01 | Percentage promo codes applied as fixed amounts in recalculated discounts | Discounts, CM1–CM3 | Fixed in staging, tested | Analysis owner | D-035 |
| G-02 | No order status history or shipment timestamp; subscriptions current-state only | Cancellation split and timing, delivery decomposition, active subscriptions at past dates | Snapshots from the first production run; before that `shipping_cost > 0` proxy and event-based rebuild; request `shipped_at` from Engineering | Analysis owner, Engineering | D-036, O-013 |
| G-03 | File contract drift not caught by tests | All file sources | Contract test on fixture headers | Analysis owner | D-037 |
| G-04 | Missing day vs paused campaign in ad spend | Spend, CAC, CM3 | Restore days only where `campaign_events` shows the campaign live | CMO, analysis owner | D-064 |
| G-05 | Missing cost fields: no CM2 for 4.7% of valid orders | CM1, CM2 | Exclude and report share; test whether missingness clusters | Head of Operations, Finance | D-032 |
| G-06 | Refunds above the amount paid (30) | Refunds, CM1 | Recording errors, capped at the price paid | Finance | D-058 |
| G-07 | CRM consent not exported | Incremental lift | Pilot holdout or consent export | CRM Manager | O-012 |
| G-08 | Load-time freshness on file sources | All file sources | Recency tests on business timestamps | Analysis owner | D-066 |
| G-09 | Service-role key for Storage | Security | Fixed: dedicated read-only user for the bucket | Engineering | D-079 |
| G-10 | Time zone of text timestamps not documented | CRM timing, ticket timing, day boundaries | Checked against signups and orders: UTC | CRM Manager, Head of Operations | D-062 |
| G-11 | 2026-12-14 partial day | Daily series | Flag, exclude from daily baselines | Analysis owner | D-038 |
| G-12 | Short history for 12-month LTV and uneven channel start dates | LTV, channel comparisons | Model-based LTV for young cohorts; compare channels on matched cohort months | Analysis owner | Charter §12 |
| G-13 | Review self-selection | Average review rating | Interpret trends and differences only | Analysis owner | — |
| G-14 | Files and the marketing workbook keep no version history: a later correction replaces the old value | Spend, CAC | Fixed for ad spend: snapshot `snp_sheets__daily_spend` | Analysis owner | D-068, D-082 |

## 8. Actions

| ID | Action | Phase | Status |
| --- | --- | --- | --- |
| A-1 | First full load, `make profile`, replace estimated volumes in §3 with measured values | 1 | Done: loads of 2026-12-21 and 2026-12-22 |
| A-2 | Map `discount_type` in staging, add tests | 1 | Done (D-035) |
| A-3 | Daily snapshots of `orders`, `subscriptions` and ad spend | 1 | Done (D-036, D-082), production history starts on 2026-12-23 |
| A-4 | File contract test, fixtures aligned with real exports | 1 | Done (D-037) |
| A-5 | Staging for Storage and Sheets sources with recency tests | 2 | Done (D-065, D-066) |
| A-6 | One-off reconciliation of `int_orders__economics` CM2 with the source view `order_economics` | 2 | Open |
| A-7 | [Data quality report](data-quality-report.md): every issue in §3 with its measured share and the rule applied | 2 | Done for all three sources (D-049) |
| A-8 | Request from owners: consent export, `shipped_at` | 1–2 | Open (O-012, O-013) |
| A-9 | Snapshot of ad spend | 2 | Done (D-082) |

## Changelog

| Date | Version | Change |
| --- | --- | --- |
| 2026-12-23 | 1.4 | Read-only Storage user (D-079), change history of ad spend (D-082) |
| 2026-12-22 | 1.3 | File version history: gap G-14, action A-9 (D-068) |
| 2026-12-22 | 1.2 | Staging for file exports and the workbook, recency tests (D-066) |
| 2026-12-22 | 1.1 | Measured volumes for all sources; Google Sheets is the source of ad spend (D-064) |
| 2026-12-19 | 1.0 | Initial version |
