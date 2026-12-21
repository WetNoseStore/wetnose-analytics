{% docs __overview__ %}
# WetNose analytics: dbt project

Transformation layer for WetNose, a US online pet supply store. It turns raw data from the store
database, Supabase Storage files and Google Sheets into tested, documented models for analysis and
the web app. North Star: monthly CM3, contribution margin after marketing.

## Layers

| Layer | Schema | Materialization | Rules |
| --- | --- | --- | --- |
| Sources | `raw_postgres`, `raw_storage`, `raw_sheets` | loaded by dlt | Postgres with native types; files and sheets as text |
| Staging | `staging` | view | One model per source table: rename, cast, parse. No joins |
| Intermediate | `intermediate` | view | Business logic shared by marts, e.g. the order margin waterfall |
| Marts | `marts` | table | Facts and dimensions read by notebooks and the web app |

Naming: `stg_<source>__<table>`, `int_<entity>__<transformation>`, `fct_<process>`, `dim_<entity>`.

## Conventions

- Money in USD: the store is in New York and sells only in the US; a non-USD order stops the build.
- Timestamps in UTC; calendar dates in America/New_York (`var('reporting_timezone')`).
- Sales tax is excluded from every monetary metric.
- Metric definitions: `docs/metrics.md` in the repository. Decisions: `docs/decision-log.md`.

## Reading the lineage graph

Open the graph icon in the bottom-right corner. Useful selectors:
`+fct_orders` (everything upstream of orders), `source:postgres+` (everything built on the store
database), `tag:finance`.
{% enddocs %}
