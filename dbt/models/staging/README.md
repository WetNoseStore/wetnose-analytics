# Staging

One model per source table: `stg_<source>__<table>.sql`, materialized as views in the `staging` schema.

Allowed: renaming, casting, parsing formats, normalizing values, dropping PII.
Not allowed: joins between source tables and business logic, including deduplication that needs another table (they belong in `intermediate`).
The only join is to lookup seeds that normalize values (e.g. `channel_aliases` in `stg_postgres__users`).

| Source | Models |
| --- | --- |
| `postgres` | `orders`, `order_items`, `order_statuses`, `currencies`, `promo_codes`, `warehouses`, `products`, `users`, `payments`, `returns`, `subscriptions` |
| `storage` | `support_tickets`, `reviews`, `crm_events` |
| `sheets` | `channels`, `daily_spend`, `campaign_events` |

Text columns are parsed with macros from [`cross_db.sql`](../../macros/cross_db.sql); a `parses_as` test on the source stops the build when a filled value cannot be parsed (D-066).
