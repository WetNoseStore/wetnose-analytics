# WetNose Analytics

[![CI](https://github.com/WetNoseStore/wetnose-analytics/actions/workflows/ci.yml/badge.svg)](https://github.com/WetNoseStore/wetnose-analytics/actions/workflows/ci.yml)
[![ELT](https://github.com/WetNoseStore/wetnose-analytics/actions/workflows/elt.yml/badge.svg)](https://github.com/WetNoseStore/wetnose-analytics/actions/workflows/elt.yml)

**Why a New York online pet supply store keeps growing without getting anywhere, and what to do about it.**

Repeat orders drop sharply 4–6 months after the first purchase, each new customer costs more, and revenue
grows while profit declines. The project builds analytics from scratch, from raw data in three sources
to recommendations for leadership with the impact estimated in dollars.

**[Data documentation](https://wetnosestore.github.io/wetnose-analytics/)**: every table and column, tests, SQL and the lineage graph.

> Status: Phase 2. All three sources load into BigQuery daily; staging, order economics, core marts and the exploratory analysis are ready.
> BigQuery and DuckDB results are reconciled ([D-081](docs/decision-log.md#data-loading-and-security)). Next: the remaining marts and metric baselines.

## First findings
From the [exploratory analysis](analysis/00_eda.ipynb), orders through 2026-12-21. These are associations; causes are tested next.

- **Growth without profit.** August–November 2026 against 2025: net revenue +28%, marketing spend +61%, new customers unchanged, so marketing per new customer rose from $32 to $51.
  CM3 fell 63% as recorded and about 48% with orders of unknown cost counted at the average.
- **Retention breaks in months 4–6, and earlier for newer cohorts.** 23.4% of a cohort orders in month 3 and 15.6% in month 6. Subscribers are 13% of customers and 42% of the drop, mostly those who cancel. Since the November 2025 cohort only 17.9% order in month 3, against 24.5% for August–October 2025.
- **Late deliveries sit in one fulfillment center.** TX-CENTRAL is late on 36.4% of deliveries, the other two on 8–9%.
- **14% of orders lose money.** Refunded orders carry 89% of that loss. Late orders are refunded in 39.5% of cases, on-time ones in 4.2%.
- **Instagram and TikTok do not recover CAC in 180 days.** CM2 / CAC: Google 0.92 (95% CI 0.81–1.02), close to break-even; Instagram 0.60 (0.50–0.70), TikTok 0.19 (0.01–0.34).

![Orders, revenue and margin by month](docs/images/growth-and-margin.png)
![Retention by cohort, first-order type and promo code](docs/images/retention.png)

## Project questions
1. Where and for whom does retention fail in months 4–6?
2. Which operational causes drive it: subscriptions, delivery, promo-acquired customers, CRM?
3. Does acquisition pay back by channel on actual revenue rather than platform-reported revenue?
4. Which orders and customers lose money after all variable costs?
5. Which three actions have the largest impact on margin, and how do we validate them?

Details: [charter](docs/charter.md) · [metrics dictionary](docs/metrics.md) · [decision log](docs/decision-log.md) · [source audit](docs/source-audit.md) · [data quality report](docs/data-quality-report.md) · [stakeholder questions](docs/stakeholder-questions.md) · [ADRs](docs/decisions/)

## Architecture

```mermaid
flowchart LR
    subgraph Sources["Sources"]
        PG[(Supabase Postgres<br/>orders, customers, inventory)]
        ST[Supabase Storage<br/>tickets, reviews, CRM events]
        GS[Google Sheets<br/>ad spend]
    end
    subgraph ELT["Extract & Load · dlt · GitHub Actions"]
        L[ingestion/pipeline.py]
    end
    subgraph DWH["BigQuery · dbt"]
        R[raw_*] --> S[staging] --> I[intermediate] --> M[marts]
    end
    PG --> L
    ST --> L
    GS --> L
    L --> R
    M --> N[Notebooks<br/>analysis and models]
    M --> A[Web app<br/>dashboards]
```

| Layer | Tools |
| --- | --- |
| Loading | Python, dlt (incremental merge with a lookback window), GitHub Actions |
| Warehouse | DuckDB (local and tests), BigQuery (production) |
| Transformation | dbt Core: staging → intermediate → marts, snapshots (SCD2) |
| Data quality | dbt tests, source freshness, pytest |
| Analysis | SQL, pandas, matplotlib, statsmodels, lifelines |
| Planned for Phase 4 | scikit-learn, LightGBM, SHAP (churn risk), PyMC-Marketing (LTV, media mix) |
| Engineering | uv, ruff, sqlfluff, pre-commit, CI on every PR |

## Repository layout
```
ingestion/   source loaders into raw (dlt)
db/          read-only access to the store: database role, Row Level Security, Storage policy
dbt/         models (staging, intermediate, marts), tests, macros, seeds, snapshots
analysis/    notebooks, one per question
app/         dashboard web app (Phase 6)
docs/        charter, metrics, decision log, source audit, data quality report, stakeholder questions, ADRs, setup, images
tests/       loader tests and fixtures
```

## Running
```bash
cp .env.example .env    # fill in credentials, see docs/setup.md
make setup              # environment, pre-commit, dbt packages
make elt                # sources → raw (local DuckDB by default)
make dbt                # dbt models and tests
make profile            # raw-layer profile: rows, duplicate keys, nulls, date ranges
```
Production schedule: [`.github/workflows/elt.yml`](.github/workflows/elt.yml), daily after the sources refresh; CI on every PR: [`ci.yml`](.github/workflows/ci.yml).
