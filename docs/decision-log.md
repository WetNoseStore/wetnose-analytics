# Decision Log

| | |
| --- | --- |
| Owner | Daria Natakhina |
| Last updated | 2026-12-21 |
| Related documents | [Charter](charter.md) · [Metrics dictionary](metrics.md) · [Source audit](source-audit.md) · [ADRs](decisions/) |

Every decision that shapes the project: the question, the answer, why, and what else was considered.
Architectural and methodological decisions have a full ADR in [`decisions/`](decisions/).

Rules: add a row when scope, data, definitions, tooling, or timeline change. Past rows are not edited;
a changed decision gets a new row, and the old one is marked `Superseded by D-0XX`.
`Provisional` rows state when they are revisited.

## Framing

| ID | Question | Decision | Rationale | Alternatives considered | Status | Date | Reference |
| --- | --- | --- | --- | --- | --- | --- | --- |
| D-001 | Which single metric defines success? | Monthly CM3 (contribution margin after marketing) | Captures both problems: repeat-order decline and rising CAC. Revenue hides margin erosion | Revenue, active customers, LTV:CAC | Accepted | 2026-12-17 | [Charter §6](charter.md#6-metric-tree) |
| D-002 | What is in scope? | Online orders and subscriptions since 2025-06-01. Pricing, assortment, inventory management out of scope | Focus on the retention and acquisition problem | Full-store diagnostic | Accepted | 2026-12-17 | [Charter §7](charter.md#7-scope) |

## Architecture and tooling

| ID | Question | Decision | Rationale | Alternatives considered | Status | Date | Reference |
| --- | --- | --- | --- | --- | --- | --- | --- |
| D-003 | Where does analytics run? | Separate warehouse: BigQuery (prod), DuckDB (local, tests) | No load on the store database, all sources in one place, free tier, same dbt models for both | Analytics schema in Supabase, DuckDB/MotherDuck only | Accepted | 2026-12-17 | [ADR 0001](decisions/0001-separate-analytics-warehouse.md) |
| D-004 | How are transformations built? | dbt Core, layers staging → intermediate → marts | Version-controlled SQL, tests, lineage, docs | Plain SQL scripts, SQLMesh | Accepted | 2026-12-17 | [`dbt/`](../dbt/) |
| D-005 | How is data extracted and loaded? | dlt (Python) | Code-first, free, incremental loads and schema evolution built in; covers Postgres, files, Sheets | Airbyte (heavy to host), Fivetran (paid), custom scripts | Accepted | 2026-12-18 | [`ingestion/`](../ingestion/) |
| D-006 | How is code quality enforced? | uv, ruff, sqlfluff, pre-commit, CI on every PR | Reproducible environment, consistent code | pip + requirements.txt, no CI | Accepted | 2026-12-18 | [CI](../.github/workflows/ci.yml) |
| D-007 | How is the pipeline scheduled? | GitHub Actions, daily at 14:45 UTC after source refresh; source freshness checked before build | Free, simple at this scale | Airflow, Dagster, Prefect | Accepted | 2026-12-18 | [ELT](../.github/workflows/elt.yml) |
| D-027 | How is dbt code validated in CI without warehouse access? | Every source column declared with its type; a macro creates empty typed source tables in DuckDB; `dbt build --empty` builds and tests all models, unit tests run on fixtures | Catches SQL, ref and type errors on every PR with no secrets and no cost; source YAML doubles as the raw-layer contract | `dbt parse` only (no SQL check), CI against a BigQuery dev dataset (credentials, cost) | Accepted | 2026-12-19 | [CI](../.github/workflows/ci.yml) · [`create_source_stubs`](../dbt/macros/create_source_stubs.sql) |
| D-028 | How is dbt documentation published? | `dbt docs generate --static` in CI on empty typed sources, deployed to GitHub Pages on every push to `main` that touches `dbt/` | Always matches `main`; public site shows structure and lineage, never data; no warehouse secrets | dbt Cloud (paid), docs from the prod catalog in the ELT run (needs secrets, exposes table stats), local `dbt docs serve` only | Accepted | 2026-12-19 | [docs.yml](../.github/workflows/docs.yml) · [Setup](setup.md#dbt-documentation-github-pages) |
| D-029 | How are intermediate models materialized? | Views in the `intermediate` schema | Queryable for debugging, unit-testable, column types in the docs catalog; cost is negligible at this volume | Ephemeral (not queryable, cannot be unit tested) | Accepted | 2026-12-19 | [`dbt_project.yml`](../dbt/dbt_project.yml) |
| D-037 | How is the file-source contract kept in sync with real exports? | Fixtures mirror the real export layout; a pytest compares fixture headers with the columns declared in the source YAML (CSV: equal sets, JSON: keys declared) | Marketing fixtures had drifted from the real files, so the loader was tested on a layout that does not exist; the YAML is the raw contract (D-027) and now binds fixtures too | Manual review, schema inference from live files in CI (needs secrets) | Accepted | 2026-12-19 | [`test_source_contracts.py`](../tests/test_source_contracts.py) · [Source audit](source-audit.md) |
| D-039 | How are source volumes and quality measured? | `make profile` reads the local raw layer and reports rows, duplicate keys, null shares and date ranges per source table; keys come from the source YAML | One command reproduces the numbers in the source audit and the data quality report; no hand-maintained table list | Ad hoc SQL, ydata-profiling per table | Accepted | 2026-12-19 | [`profile.py`](../ingestion/profile.py) · [Source audit §3](source-audit.md#3-source-details) |
| D-046 | Which Python version runs the project? | 3.12, pinned in `.python-version` for local work and CI | Without a pin, `uv` takes the newest Python on the machine; on 3.15 a locked dependency (pandas 2.3.3) has no prebuilt wheel and the install fails | Upper bound in `requires-python` only (each machine can still differ) | Accepted | 2026-12-21 | [Setup](setup.md#local-no-cloud) |

## Data loading and security

| ID | Question | Decision | Rationale | Alternatives considered | Status | Date | Reference |
| --- | --- | --- | --- | --- | --- | --- | --- |
| D-008 | How do messy file sources land in raw? | As text, with `_source_file`, `_source_row`, `_loaded_at` | Cleaning rules belong in staging, visible and tested; type guessing at load hides quality issues | Typed load with dlt inference | Accepted | 2026-12-18 | [ADR 0002](decisions/0002-raw-as-text.md) |
| D-009 | How are Postgres tables loaded without `updated_at`? | Small tables: full replace. orders, payments, returns: merge, 60-day lookback. Event logs: merge, 8-day lookback. Weekly full refresh | Order status changes after creation; event logs receive late rows up to 7 days | CDC (Debezium), full reload every run | Accepted | 2026-12-18 | [ADR 0003](decisions/0003-load-strategies.md) |
| D-010 | How is raw organized? | One dataset per source: `raw_postgres`, `raw_storage`, `raw_sheets` | Clear lineage, separate incremental state | Single `raw` dataset | Accepted | 2026-12-18 | [`pipeline.py`](../ingestion/pipeline.py) |
| D-011 | Reuse the source database's views? | No. Views (`order_economics` etc.) and the technical `supply_state` table are not loaded; order economics is rebuilt in dbt | Business logic transparent and tested in one place | Load the views | Accepted | 2026-12-18 | [`postgres.py`](../ingestion/sources/postgres.py) |
| D-012 | How does analytics access the store database? | Dedicated read-only role; secrets in GitHub Secrets and gitignored `.env` | Least privilege | Owner-level connection | Accepted | 2026-12-18 | [Setup](setup.md) |
| D-013 | How are known source defects tested? | `warn`-severity tests on sources (e.g., duplicate CRM events), fixed in staging | Issue stays visible and measurable without failing every run | `error` severity, no test | Accepted | 2026-12-18 | [Storage sources](../dbt/models/staging/storage/_storage__sources.yml) |
| D-030 | Where does PII stop? | Email, names, phone, street address and password hash are not selected past the source layer; staging keeps IDs, dates and state only | Least privilege for marts, notebooks and the web app; analysis needs no direct identifiers | Hash PII in staging, keep everything | Accepted | 2026-12-19 | [`stg_postgres__users`](../dbt/models/staging/postgres/stg_postgres__users.sql) |
| D-044 | What happens when an export is empty or misses a column? | The load stops before the raw table is replaced. Required columns come from the source YAML; Postgres tables loaded in full must return rows | Full-replace loads turned a broken export into an empty table with a green run | dbt tests only (raw is already overwritten) | Accepted | 2026-12-21 | [`contracts.py`](../ingestion/contracts.py) |
| D-045 | How is the store database protected from public access? | Row Level Security on every `public` table, one `select` policy for `analytics_reader`, views run with the caller's rights; `password_hash` is neither granted nor loaded | Without RLS, Supabase API roles with table grants can read customer data; with RLS and no policy, `analytics_reader` gets zero rows and no error, and owner-rights views still bypass it. The password hash has no analytical use | Grants only, custom schema outside the API | Accepted, applied by running the script | 2026-12-21 | [`analytics_reader.sql`](../db/analytics_reader.sql) |
| D-047 | How many database connections does the Postgres load use? | One: tables are read one at a time (`next_item_mode = "fifo"`) and connections are not pooled (`NullPool`) | dlt opens one engine per table, 18 in total; the Supabase session pooler allows 15 clients shared with the store. In a check load the peak fell from 18 connections to 1 | Raise the pooler limit (takes capacity from the store), transaction pooler, one shared engine with a small pool | Accepted | 2026-12-21 | [`postgres.py`](../ingestion/sources/postgres.py) · [`config.toml`](../.dlt/config.toml) |

## Data modeling

| ID | Question | Decision | Rationale | Alternatives considered | Status | Date | Reference |
| --- | --- | --- | --- | --- | --- | --- | --- |
| D-031 | How are duplicate order lines handled? | One line per (order, product) kept in staging, lowest `order_item_id`; line total reconciled against `orders.items_amount` by a `warn` test | Duplicates carry a new ID and are not in the order header totals; reconciliation shows if the rule misses a case | Deduplicate on identical rows only (misses quantity conflicts) | Superseded by D-041 | 2026-12-19 | [`stg_postgres__order_items`](../dbt/models/staging/postgres/stg_postgres__order_items.sql) |
| D-032 | How do returns and cancellations enter order economics? | Refunds from non-rejected returns; restocked units reduce COGS; cancelled orders carry zero revenue and COGS but keep shipping, pick-pack and payment costs; orders with a missing cost field get `cm2_usd = null` | Rejected returns are not paid out; restocked goods are not a loss; missing costs would overstate margin | Count all return requests, impute missing costs | Accepted | 2026-12-19 | [`int_orders__economics`](../dbt/models/intermediate/finance/int_orders__economics.sql) |
| D-033 | How are acquisition channel spellings normalized? | `lower(trim())` lookup in the `channel_aliases` seed; unmatched values -> `unknown` | New spelling is a one-row data change, not a code change; mapping is reviewable and tested | `case` expression in SQL | Accepted | 2026-12-19 | [`channel_aliases`](../dbt/seeds/channel_aliases.csv) |
| D-034 | Which currencies do orders use? | USD only. Models carry no currency conversion; a `warn` test on `fct_orders.currency_code` flags any non-USD order as a data quality issue | The store is in New York and sells only in the US; CAD exists in the `currencies` reference but is not used. Converting an unexpected currency would hide a defect | Convert at `currencies.exchange_rate` (current rate only, no history) | Superseded by D-042 | 2026-12-19 | [Metrics §1](metrics.md#1-general-conventions) · [`fct_orders`](../dbt/models/marts/core/_core__models.yml) |
| D-035 | How are promo discount types interpreted? | Staging maps source `percentage` / `fixed_amount` to `percent` / `fixed`; `accepted_values` test and a unit test on source values | Economics checked for `percent`, so every percentage code would be applied as a fixed USD amount when a discount is recalculated | Change the economics model to source values (spreads source spelling downstream) | Accepted | 2026-12-19 | [`stg_postgres__promo_codes`](../dbt/models/staging/postgres/stg_postgres__promo_codes.sql) · [Source audit §1](source-audit.md#1-summary) |
| D-036 | How is order and subscription state history kept? | Daily dbt snapshots (SCD2, `check` strategy) of `orders` (status, delivery, costs) and `subscriptions` (status, plan, dates); schema `snapshots` | The source overwrites state and has no status timestamps; history that is not captured now cannot be recovered. Resolution is one ELT run | Request status timestamps only (not yet available), CDC (D-009) | Accepted | 2026-12-19 | [Snapshots](../dbt/snapshots/_postgres__snapshots.yml) · [Source audit G-02](source-audit.md#7-gaps-and-risks) |
| D-038 | How is the 2026-12-14 data gap handled? | About 6.5 missing overnight hours are not imputed; the day is flagged as partial in the data quality report and excluded from daily baselines and anomaly thresholds | Imputation would invent orders; monthly and cohort metrics are barely affected | Impute from the same weekday, drop the day | Accepted | 2026-12-19 | [Source audit §3.1](source-audit.md#31-store-database-postgres) |
| D-041 | Which repeated order lines are duplicates? | A line is removed only when it repeats an earlier product of the order and takes the running line total above `orders.items_amount`; other repeated lines are kept. Moved from staging to `int_order_items__deduplicated` | The same SKU on two lines is a normal order. The D-031 rule removed those lines, understating GMV, COGS and CM2; line totals did not match the header on 236 of 1,873 orders in a check load, 0 after the change | One line per (order, product) (D-031), exact-row match only (misses quantity conflicts) | Accepted | 2026-12-21 | [`int_order_items__deduplicated`](../dbt/models/intermediate/finance/int_order_items__deduplicated.sql) |
| D-042 | What happens when a non-USD order appears? | USD only, no conversion (as in D-034). The currency test moves to `int_orders__economics` with `error` severity, so marts are not rebuilt | A warning let a non-USD amount be summed into USD totals | `warn` test (D-034), convert at `currencies.exchange_rate` (current rate only) | Accepted | 2026-12-21 | [`int_orders__economics`](../dbt/models/intermediate/finance/_int_finance__models.yml) |
| D-043 | What is CM1 when unit cost is missing? | `cm1_usd` is null when an order has no lines or a line has no unit cost, as `cm2_usd` already is | Unknown COGS was counted as zero and overstated CM1 | Impute from current `products.cost_price` | Accepted | 2026-12-21 | [`int_orders__economics`](../dbt/models/intermediate/finance/int_orders__economics.sql) |

## Metric definitions

| ID | Question | Decision | Rationale | Alternatives considered | Status | Date | Reference |
| --- | --- | --- | --- | --- | --- | --- | --- |
| D-014 | Currency, time zone, tax? | USD, America/New_York, ISO weeks, sales tax excluded from all monetary metrics | US retail reporting standard; tax is pass-through | UTC, tax-inclusive revenue | Accepted | 2026-12-18 | [Metrics §1](metrics.md#1-general-conventions) |
| D-015 | Which orders count? | All except `cancelled`; cancelled-order costs still count in economics | Returned orders were real purchases; in-transit cancellations incur costs | Exclude returned orders | Accepted | 2026-12-18 | [Metrics §2](metrics.md#2-core-entities) |
| D-016 | Where does revenue come from? | Line items − discounts + shipping paid; `orders.total_amount` not used | `total_amount` includes tax and sometimes misses the discount | `total_amount` | Accepted | 2026-12-18 | [Metrics §4](metrics.md#4-revenue-and-unit-economics) |
| D-017 | When is a customer active or churned? | Active: order in last 90 days or active/paused subscription. Churned: 120 days without an order and no active subscription | Typical replenishment cycle for pet consumables | 60/90, 180 days | Provisional: revisit in Phase 2 against inter-purchase intervals (≈ p90) | 2026-12-18 | [Metrics §3](metrics.md#3-customers-and-retention) |
| D-018 | How is acquisition attributed? | Last touch: signup `acquisition_channel` and `utm_campaign`; MMM as a cross-check only | No cross-platform touchpoint data; transparent and reproducible | Multi-touch | Accepted | 2026-12-18 | [Metrics §5](metrics.md#5-marketing-and-payback) |
| D-019 | Which revenue measures channel payback? | Real ROAS from store data, never platform-reported revenue | Platforms overstate and self-attribute | Platform ROAS | Accepted | 2026-12-18 | [Metrics §5](metrics.md#5-marketing-and-payback) |
| D-020 | How are automated email opens handled? | Opens within 10 s of send are treated as Apple MPP and excluded | Machine opens inflate open rate | Count all opens, drop open rate | Provisional: revisit in Phase 2 against send-to-open delay | 2026-12-18 | [Metrics §8](metrics.md#8-crm) |

## Methodology

| ID | Question | Decision | Rationale | Alternatives considered | Status | Date | Reference |
| --- | --- | --- | --- | --- | --- | --- | --- |
| D-021 | How is CRM impact judged? | Incremental lift only; attributed orders reported, not used to justify spend | Attribution counts customers who would have bought anyway | Attributed revenue | Accepted | 2026-12-18 | [Metrics §8](metrics.md#8-crm) |
| D-022 | How are hypotheses reported? | Tested, not confirmed; rejected ones reported alongside supported ones | Prevents confirmation bias | Report supported findings only | Accepted | 2026-12-18 | [Charter §5](charter.md#5-key-questions-and-hypotheses) |
| D-023 | When does the pilot intervention start? | Week 5, with a 90-day ramp-up window | Enough post-launch data by week 10 for DiD / CausalImpact | Launch later, no pilot | Planned | 2026-12-18 | [Charter §10](charter.md#10-timeline-and-milestones) |

## Timeline and delivery

| ID | Question | Decision | Rationale | Alternatives considered | Status | Date | Reference |
| --- | --- | --- | --- | --- | --- | --- | --- |
| D-024 | How long is the project? | 12 weeks, through 2027-03-12, phases 0–6 with exit criteria | Realistic at 10–15 h/week; each phase ends with a showable result | 8 weeks without advanced analysis, open-ended | Accepted | 2026-12-18 | [Charter §10](charter.md#10-timeline-and-milestones) |
| D-025 | How are dashboards delivered? | Separate web app reading only from marts; stack chosen in Phase 6 | Full UX control | Power BI, Tableau Public | Accepted | 2026-12-18 | [Charter §8](charter.md#8-deliverables) |
| D-026 | Documentation language? | English for every file in the repository: docs, README, code comments, log and error messages, configs | The business operates in the US; English is the working language | — | Accepted | 2026-12-20 | — |
| D-040 | What goes into the public repository? | The whole working repository: code, dbt, tests, workflows, configs, READMEs, `docs/`, `analysis/` and `app/`. Personal working notes stay outside git | Reviewers see the charter, metric definitions and decisions next to the code that implements them; documents are edited in place as the project moves | Code first, documents after review | Accepted | 2026-12-20 | [README](../README.md) |

## Open decisions

| ID | Question | Options | Decide by | Input needed |
| --- | --- | --- | --- | --- |
| O-001 | Source of truth for marketing spend: Storage CSV or Google Sheets? | CSV · Sheets · merge with rules | Phase 2 | Completeness by day and channel |
| O-002 | Final churn threshold (D-017) | Keep 120 days · p90 of inter-purchase intervals | Phase 2 | Inter-purchase interval distribution |
| O-003 | Final automated-open threshold (D-020) | Keep 10 s · adjust | Phase 2 | Send-to-open delay distribution |
| O-004 | Web app stack (D-025) | Streamlit · Dash · Next.js + charts · Evidence | Phase 6 | Hosting, interactivity needs |
| O-005 | Pilot scope and exact launch date (D-023) | Week 5 · later | Week 5 | Power analysis |
| O-006 | Does `returns.refund_amount` include sales tax? If so, refunds overstate the revenue reversal | Subtract as is · strip tax at the order's effective rate | Phase 2 (EDA) | Refund vs returned line value ratio. Two checks disagree. First: 0.84 vs net line value, 0.76 vs net + tax (tax excluded). Per-line check of 2026-12-21, orders with a valid discount: median 1.08 vs net, 1.00 vs net + tax (tax included). Repeat on the production load |
| O-007 | Drop PII columns at load instead of in dbt (D-030) | Keep in raw · exclude in dlt | Phase 2 | Whether any analysis needs raw PII |
| O-008 | Why is the refund on average 16% below the net line value? | Rejected returns with zero refund · partial refunds · restocking fee | Phase 2 (EDA) | Refund-to-line-value ratio distribution by `returns.status` and `disposition` |
| O-009 | Time zone of text timestamps in file exports (tickets, reviews, CRM) | UTC (assumed) · New York local | Phase 2 | Confirmation from export owners; check CRM send times against order times |
| O-010 | Storage is read with the service-role key (full project admin) | Read-only S3 access key scoped to the bucket · signed URLs · keep | End of Phase 1 | Engineering: what Supabase Storage supports for read-only access |
| O-011 | File-source freshness uses `_loaded_at` (load time), so a stale upstream file passes | Recency tests on business timestamps in staging (`event_time`, `date`, `created_at`) · keep | Phase 2, with Storage and Sheets staging | Expected update lag per file |
| O-012 | CRM consent is not exported; recipients vs non-recipients is confounded with consent | Consent/suppression export from the ESP · rely on the pilot holdout · matching on observables only | Week 5 | Whether the ESP can export consent history |
| O-013 | No shipment timestamp; in-transit cancellations are inferred from `shipping_cost > 0` | Request `shipped_at` from Engineering · derive from snapshots (status → shipped) going forward · keep proxy | Phase 2 | Engineering effort; share of cancelled orders with `shipping_cost > 0` |
| O-014 | How are orders dated in the future handled? They count as valid orders and make the customer active | Flag and exclude, as for signups · cap at load time · keep | Phase 2 | Share of such orders; cause in the store platform |
