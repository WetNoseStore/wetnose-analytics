# WetNose Analytics

**Why a New York online pet supply store keeps growing without getting anywhere, and what to do about it.**

Repeat orders drop sharply 4–6 months after the first purchase, CAC is rising, revenue has plateaued
and profit is declining. The project builds analytics from scratch, from raw data in three sources
to recommendations for leadership with the impact estimated in dollars.

> Status: Phase 0 complete (charter, metrics dictionary, decision log, source audit). All three sources
> load into raw; staging for all of them, order economics and core marts are in place. Key findings will appear here as the analysis progresses.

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
| Warehouse | BigQuery (production), DuckDB (local and tests) |
| Transformation | dbt Core: staging → intermediate → marts, snapshots (SCD2) |
| Data quality | dbt tests, source freshness, pytest |
| Analysis | SQL, pandas/polars, ydata-profiling, lifelines, statsmodels, scikit-learn, LightGBM, SHAP, PyMC-Marketing |
| Engineering | uv, ruff, sqlfluff, pre-commit, CI on every PR |

## Repository layout
```
ingestion/   source loaders into raw (dlt)
db/          store database access: read-only role, Row Level Security
dbt/         models (staging, intermediate, marts), tests, macros, seeds, snapshots
analysis/    notebooks, one per question
app/         dashboard web app (Phase 6)
docs/        charter, metrics, decision log, source audit, data quality report, stakeholder questions, ADRs, setup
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
Production schedule: [`.github/workflows/elt.yml`](.github/workflows/elt.yml), daily after the sources refresh, once the BigQuery project is configured; CI on every PR: [`ci.yml`](.github/workflows/ci.yml).
