# Staging

One model per source table: `stg_<source>__<table>.sql`, materialized as views in the `staging` schema.

Allowed: renaming, casting, parsing formats, normalizing values, dropping PII.
Not allowed: joins between source tables and business logic, including deduplication that needs another table (they belong in `intermediate`).
The only join is to lookup seeds that normalize values (e.g. `channel_aliases` in `stg_postgres__users`).

| Source | Models |
| --- | --- |
| `postgres` | `orders`, `order_items`, `order_statuses`, `currencies`, `promo_codes`, `products`, `users`, `payments`, `returns`, `subscriptions` |
| `storage` | planned (Phase 2) |
| `sheets` | planned (Phase 2) |
