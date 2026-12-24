# Environment setup

## Local (no cloud)
Python 3.12 is pinned in `.python-version`; `uv` downloads it if it is not installed.
On Windows, install `uv` in PowerShell: `powershell -ExecutionPolicy ByPass -c "irm https://astral.sh/uv/install.ps1 | iex"`.

```bash
curl -LsSf https://astral.sh/uv/install.sh | sh   # environment manager
cp .env.example .env                               # fill in ANALYTICS_DB_URI and Supabase keys
make setup
make elt        # sources -> data/wetnose.duckdb
make dbt        # dbt models and tests on DuckDB
make profile    # raw-layer profile: rows, duplicate keys, nulls, date ranges per source table
```
Without Supabase access, the file pipeline runs on fixtures:
`LOCAL_FILES_DIR=tests/fixtures/storage uv run python -m ingestion.pipeline --source storage`.

Without any data, `make dbt-empty` builds and tests every model on empty source tables
(the same check CI runs).

## Read-only Postgres role
Analytics needs read access only. In the Supabase SQL Editor:
1. Run [`db/analytics_reader.sql`](../db/analytics_reader.sql): creates the role, enables Row Level Security on every
   table and adds a read policy for the role.
2. Set the password: `alter role analytics_reader password '<password>';`

The table owner and `service_role` bypass RLS. A client that uses the `anon` key needs its own policy.

Connection string via the Session pooler with this user -> secret `ANALYTICS_DB_URI`.

## Read-only Storage user
The file exports are read by a Supabase Auth user that can only read the `wn_support` bucket (D-079):
1. Authentication -> Users -> Add user -> Create new user: email, long random password, Auto Confirm User on.
2. Copy its UID into [`db/storage_reader.sql`](../db/storage_reader.sql) and run the script in the SQL Editor.
   The result lists all policies on `storage.objects`: none may allow this user to write or delete.
3. Set `SUPABASE_PUBLISHABLE_KEY` (Project Settings -> API Keys), `SUPABASE_ETL_EMAIL` and `SUPABASE_ETL_PASSWORD`.

## BigQuery
1. Create a Google Cloud project with billing enabled. The [sandbox](https://docs.cloud.google.com/bigquery/docs/sandbox) is not enough: it has no DML,
   which `merge` loads and dbt snapshots need, and its tables expire after 60 days.
   The [free tier](https://docs.cloud.google.com/free/docs/free-cloud-features) still applies: 10 GiB of storage and 1 TiB of queries per month.
   If the project started as a sandbox, remove the 60-day expiration from its existing datasets and tables.
2. IAM -> service account `wetnose-elt` with roles BigQuery Data Editor and BigQuery Job User.
3. Create a JSON key and save it as `gcp-key.json` in the repository root (git-ignored). dlt and dbt read the same file. Never commit it or paste it anywhere.
4. Cost guardrails, before the first load:
   - Billing -> Budgets & alerts: a $5 monthly [budget](https://docs.cloud.google.com/billing/docs/how-to/budgets) with email alerts, Promotional credits excluded. An alerts-only budget notifies but does not stop spending.
   - IAM & Admin -> Quotas & System Limits -> BigQuery API: lower [Query usage per day](https://docs.cloud.google.com/bigquery/docs/custom-quotas)
     from the default 200 TiB to 0.1 TiB. During the Free Trial quotas cannot be changed, so upgrade the account first. The limit is approximate and resets at midnight Pacific Time.
5. Set the secrets and variables below. `GCP_PROJECT` goes last: the scheduled load is skipped until it is set.

Local run against BigQuery (BigQuery variables in `.env`, `DESTINATION` stays `duckdb`):

```bash
DESTINATION=bigquery uv run python -m ingestion.pipeline --source all
set -a; . ./.env; set +a
cd dbt && uv run dbt build --profiles-dir . --target prod
```

To compare the two warehouses, load both on the same day (DuckDB with `--full-refresh`) and run
[`warehouse_reconciliation`](../dbt/analyses/warehouse_reconciliation.sql) on `dev` and `prod`.

## GitHub
Secrets: `ANALYTICS_DB_URI`, `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, `SUPABASE_ETL_EMAIL`, `SUPABASE_ETL_PASSWORD`, `GOOGLE_SERVICE_ACCOUNT_JSON`, `GCP_SERVICE_ACCOUNT_JSON`.
Variables: `GCP_PROJECT`, `BQ_LOCATION` (US), `SUPABASE_BUCKET` (wn_support), `GOOGLE_SHEET_ID`.
The Google Sheets service account needs Viewer access to the spreadsheet.

The scheduled run starts at 14:45 UTC or later: GitHub delays scheduled jobs under load. In a public repository GitHub
disables the schedule after 60 days without repository activity; re-enable it in Actions -> ELT -> Enable workflow.

## dbt documentation (GitHub Pages)
Site: <https://wetnosestore.github.io/wetnose-analytics/> — model and column descriptions, tests,
compiled SQL and the lineage graph.

- Built by [`docs.yml`](../.github/workflows/docs.yml) on every push to `main` that touches `dbt/`, or manually
  (Actions -> dbt docs -> Run workflow).
- The catalog comes from empty source tables typed from the source YAML, so the site shows structure, never data,
  and needs no warehouse secrets.
- One-time setup: Settings -> Pages -> Build and deployment -> Source: **GitHub Actions**.
  Pages requires a public repository on the free plan.
- Local preview: `make docs-static`, then open `dbt/site/index.html`; or `make docs` to serve docs built on loaded data.
