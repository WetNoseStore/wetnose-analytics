# Project Charter: WetNose Growth Diagnostics

| | |
| --- | --- |
| Version | 1.4 · 2026-12-23 |
| Analysis owner | Daria Natakhina, Senior Data Analyst |
| Sponsor | CEO, WetNose |
| Status | Approved, Phase 2 in progress |
| Timeline | 12 weeks, through 2027-03-12 |

## 1. Executive summary

WetNose is growing without getting anywhere. New customers cost more and more to acquire, and repeat
orders fall 4–6 months after the first purchase. Revenue is growing, but profit is
declining. This project identifies **which customers churn, why, and what it costs**, and recommends
the three actions with the largest impact on contribution margin after marketing (CM3), each with a
plan to validate it.

## 2. Background

WetNose is a US online pet supply retailer (food, litter, accessories, pet pharmacy) that grew out of
a single brick-and-mortar store in New York City. It sells nationwide from three fulfillment centers
(NJ, TX, NV) and offers a subscribe-and-save program for recurring deliveries. Acquisition channels:
Google, Instagram (since July 2025), TikTok (since October 2025), organic, direct, and the retail store.
Retention levers: email/SMS campaigns and a welcome promo code on the first order.

Budget and priority decisions are currently driven by ad platform dashboards and top-line revenue.
There is no single customer view, no order-level unit economics, and no cohort retention reporting.

## 3. Problem statement

> Repeat orders drop sharply 4–6 months after the first purchase. At the same time, each new customer
> costs more: $51 of marketing in August–November 2026 against $32 a year earlier. The company is spending
> more and more just to replace churned customers: revenue grows while profit shrinks.

**Why now.** In subscription-driven e-commerce for everyday consumables, profit comes from repeat
orders: once CAC and the welcome discount are factored in, the first order is usually unprofitable.
If customers churn before they pay back their acquisition cost, every new customer erodes profit,
and scaling ad spend only accelerates the decline.

**Baselines** are locked in Phase 2 (after data cleaning) and serve as the reference point for every
finding:

| Metric | Baseline | Source |
| --- | --- | --- |
| Retention M3 / M6 / M9 by first-order cohort | Phase 2 | `mart_cohort_retention` |
| Repeat rate 180d (share of customers with a 2nd order within 180 days) | Phase 2 | `dim_customers` |
| CAC by paid channel, month over month | Phase 2 | `mart_channel_unit_economics` |
| CM2 per order and share of unprofitable orders | Phase 2 | `int_orders__economics` |
| 12-month LTV : CAC by channel | Phase 4 | `mart_customer_ltv` |
| Monthly CM3 | Phase 2 | `mart_channel_unit_economics` |

## 4. Objectives

**Project goal:** give leadership an evidence-based answer on where to invest over the next
12 months to return to profitable growth.

| # | Objective | Definition of done |
| --- | --- | --- |
| O1 | Pinpoint the retention drop | Identify the segments (channel, promo, subscription, fulfillment center, region) that account for at least 70% of excess churn in months 4–6, with their share of customers (D-077) |
| O2 | Identify churn drivers | Quantify each driver's effect size with a confidence interval and test whether it is causal or merely correlated |
| O3 | Re-evaluate acquisition payback | LTV:CAC and payback period by channel based on actual revenue from the database, with the gap versus platform-reported figures in % |
| O4 | Expose unit economics | CM1–CM3 per order and per customer, a profile of unprofitable orders, and the contribution of each cost line |
| O5 | Deliver an action plan | Three recommendations ranked by 12-month CM3 impact ($) and effort, each with an A/B test design or another validation plan |
| O6 | Make the analysis reproducible | `make elt && make dbt` rebuilds the pipeline from scratch, tests pass, every metric has a single definition |

**Business targets** used to evaluate recommendations (to be refined after Phase 2):
+5 pp retention at M6, 12-month LTV:CAC of at least 3 in every paid channel, monthly CM3 at a target amount in dollars (D-078).
The amount is set with the baselines, together with a review of the LTV:CAC target (O-022).

## 5. Key questions and hypotheses

| Question | Hypotheses | How we test them |
| --- | --- | --- |
| Q1. Where, and for whom, does the month 4–6 drop happen? | H1. The drop coincides with subscription lifetime: customers cancel and don't switch to one-off purchases | Cohort analysis, Kaplan–Meier curves by first-order type |
| Q2. What operational factors drive it? | H2. Late deliveries from the TX-CENTRAL fulfillment center reduce the likelihood of a repeat order · H5. CRM sends the same messages to everyone and misses at-risk customers | Cox PH, propensity score matching, CRM funnel adjusted for selection bias |
| Q3. Does acquisition pay back? | H3. WELCOME10 customers from TikTok and Instagram retain worse · H4. Platforms overstate ROAS, so budget flows to channels that don't pay back | LTV by channel × promo code, reconciliation of platform-reported revenue with the database |
| Q4. What is unprofitable? | H6. Losses come from small baskets with paid shipping and from orders with returns | Order-level CM1/CM2, cost breakdown |
| Q5. Which three actions? | Formulated from Q1–Q4 findings | Scenario model of CM3 impact, A/B test design, DiD / CausalImpact |

Hypotheses are tested, not confirmed: a rejected hypothesis is reported just like a supported one.

## 6. Metric tree

```mermaid
flowchart TD
    NS["Monthly CM3<br/>(North Star)"]
    NS --> NEW["New customers"]
    NS --> REP["Repeat orders"]
    NEW --> N1["New buyers"]
    NEW --> N2["First-order CM2"]
    NEW --> N3["CAC"]
    N3 --> N31["Spend by channel"]
    N3 --> N32["Signup → purchase conversion"]
    REP --> R1["Active base<br/>(cohort retention)"]
    REP --> R2["Order frequency"]
    REP --> R3["Repeat-order CM2"]
    R1 --> R11["Subscription churn"]
    R1 --> R12["Delivery experience"]
    R1 --> R13["CRM touchpoints"]
    R3 --> R31["Shipping, packaging, payment fees"]
    R3 --> R32["Returns and discounts"]
```

**Guardrail metrics** (recommendations must not make these worse): late delivery rate, support CSAT,
return rate, email unsubscribes. Exact definitions: [metrics dictionary](metrics.md).

## 7. Scope

**In scope:**
- Online orders and subscriptions from 2025-06-01 to the data cutoff, across all acquisition channels.
- Order- and customer-level unit economics: revenue, COGS, shipping, packaging, payment processing, returns, marketing.
- Fulfillment, as far as it affects customers: delivery times, late deliveries, and cancellations by fulfillment center.
- CRM: email/SMS flows and campaigns, and their impact on repeat orders.
- Support tickets and reviews as churn signals.

**Out of scope:**
- Pricing and assortment (taken as given).
- The retail store as a point of sale (considered only as an acquisition channel).
- Inventory and procurement management, except stockouts that affect customers.
- Implementation of recommendations: the project ends with a plan and a validation design.

## 8. Deliverables

| Deliverable | Audience | Phase |
| --- | --- | --- |
| Reproducible pipeline: raw → staging → marts in BigQuery, with tests and dbt docs | Data team | 1–3 |
| Data quality report | Data team, source owners | 2 |
| Exploratory analysis notebook with hypotheses | Analysts | 2 |
| Analysis notebooks, one per analysis task | Analysts | 4–5 |
| Churn risk scores for CRM | CRM manager | 4 |
| A/B test design and intervention impact assessment | CEO, CRM, Operations | 5 |
| Web app with dashboards and a scenario calculator | Leadership | 6 |
| Executive memo (1–2 pages) and a 10-slide deck | CEO, CMO, Head of Operations | 6 |

## 9. Stakeholders

| Role | Interest | Involvement |
| --- | --- | --- |
| CEO (sponsor) | Profit growth, annual priorities | Approves scope and final recommendations |
| CMO | Channel budget, promo policy | Advises on channels, signs off on Q3 findings |
| Head of Operations | Fulfillment, delivery, returns | Advises on logistics, signs off on Q2 and Q4 findings |
| CRM Manager | Retention flows, segmentation | Uses the risk scores, co-designs the A/B test |
| Finance | Accuracy of unit economics | Validates cost assumptions |
| Data Analyst (owner) | — | Accountable for data, analysis, and conclusions |

Communication cadence: a short weekly status update, a demo at the end of each phase,
and a final presentation in week 12.

## 10. Timeline and milestones

| Weeks | Phase | Milestone (exit criteria) |
| --- | --- | --- |
| 1–2 | Framing and data ingestion | Charter and metrics dictionary approved; all sources loaded into raw daily |
| 3–4 | Data quality and modeling | `dbt build` passes, marts ready, data quality report published; baselines locked |
| 5–8 | Core analysis | Q1–Q4 answered with numbers; pilot intervention launched in week 5 |
| 9–10 | Advanced analysis | Churn risk model, A/B test design, intervention impact assessment |
| 11–12 | Delivery | Web app, memo, deck, README |

## 11. Data

| Source | Contents | Refresh |
| --- | --- | --- |
| Postgres (Supabase) | Customers, orders, line items, payments, returns, subscriptions and their events, fulfillment centers, purchase orders, inventory movements | Daily |
| Supabase Storage | Support tickets (JSON), reviews, CRM events | Daily, full file |
| Google Sheets | Channel reference, daily spend, campaign events | Daily |

Owners, access, grain, keys, known quality issues, PII and metric coverage per table: [source audit](source-audit.md).

## 12. Assumptions and constraints

- Shipping, packaging, and payment processing costs come from order fields; orders with missing costs are flagged in the data quality report and excluded from margin metrics.
- Acquisition attribution: signup channel (`acquisition_channel`) and `utm_campaign`, last touch. Multi-touch attribution is out of scope, except MMM as a cross-check.
- Active customer: a valid order in the last 90 days or an active/paused subscription; lapsed after 120 days without an order and no active subscription (D-073).
- About 18 months of history: cohorts older than 12 months are small, so conclusions about them carry wide intervals.
- Zero infrastructure budget: BigQuery free tier, GitHub Actions, open-source tooling.

## 13. Risks

| Risk | Likelihood | Impact | Mitigation |
| --- | --- | --- | --- |
| Dirty data distorts metrics | High | High | Data quality report, dbt tests at every layer, cross-table reconciliations |
| Correlation mistaken for causation (e.g., CRM and retention) | Medium | High | Matching, DiD, explicit selection-bias assessment, a limitations section in the report |
| Platform-reported revenue is inflated | High | Medium | Payback calculated on database revenue only |
| Too little post-intervention data to measure impact | Medium | Medium | Pilot launched in week 5, power analysis before launch |
| Scope creep | Medium | Medium | New questions go to the backlog and are agreed with the sponsor |
| Source changes break the pipeline | Low | Medium | Freshness checks, source tests, CI alerts |

## 14. Success criteria

1. Each of Q1–Q5 is closed with a quantified finding, a confidence interval, and a confidence level.
2. Three recommendations are sized in $ of 12-month CM3 impact, each with an owner (CMO, Operations, CRM) and the assumptions it depends on.
3. Each recommendation has a validation design: metric, guardrails, sample size, duration.
4. Every number in the memo can be reproduced from the repository with a single command.

## 15. Change management

Changes to scope, objectives, and timeline are recorded in this document (log below) and in the
[decision log](decision-log.md). Methodology decisions are captured as ADRs.

| Date | Version | Change |
| --- | --- | --- |
| 2026-12-19 | 1.0 | Initial version |
| 2026-12-22 | 1.1 | Problem statement corrected after the EDA: revenue is not flat, it grew 28% year over year in August–November 2026 while CM3 fell 63% (34% without November) |
| 2026-12-23 | 1.2 | Churned customer replaced with lapsed customer, 120 days confirmed (D-073) |
| 2026-12-23 | 1.3 | Problem statement: marketing per new customer instead of rising media prices, which the EDA does not confirm within channels; share of a drop reported with the share of customers (D-077); business targets up for revision (O-022) |
| 2026-12-23 | 1.4 | CM3 target is an amount in dollars instead of "positive monthly CM3" (D-078) |
