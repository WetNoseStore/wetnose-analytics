"""Source: the store's operational database (Supabase Postgres, schema public).

The load strategy follows how each table changes in the source
(see docs/decisions/0003-load-strategies.md):

* replace: reference tables and small mutable tables, reloaded in full;
* merge + lookback window (lag): tables where rows are appended and later change status,
  or where the source writes backdated rows. The window re-reads
  the last N days and updates rows by primary key.

Once a week ELT runs with --full-refresh to pick up rare changes older than the window.
"""

from __future__ import annotations

from dataclasses import dataclass

import dlt
from dlt.sources import DltResource
from dlt.sources.sql_database import sql_table
from sqlalchemy.pool import NullPool

DAY = 24 * 60 * 60


@dataclass(frozen=True)
class TableSpec:
    name: str
    mode: str = "replace"  # replace | merge
    cursor: str | None = None
    lag_days: int = 0
    excluded_columns: tuple[str, ...] = ()


# supply_state is not loaded: a service table, not business data.
# Views (order_economics etc.) are not loaded either: order economics is recomputed in dbt
# so the logic is transparent, versioned and tested.
TABLES: tuple[TableSpec, ...] = (
    # reference tables
    TableSpec("categories"),
    TableSpec("products"),
    TableSpec("promo_codes"),
    TableSpec("currencies"),
    TableSpec("order_statuses"),
    TableSpec("warehouses"),
    # customers
    TableSpec("users", excluded_columns=("password_hash",)),
    TableSpec("addresses"),
    # orders: status, delivery and returns change after creation
    TableSpec("orders", mode="merge", cursor="created_at", lag_days=60),
    TableSpec("order_items"),
    TableSpec("payments", mode="merge", cursor="created_at", lag_days=60),
    TableSpec("returns", mode="merge", cursor="requested_at", lag_days=60),
    # subscriptions
    TableSpec("subscriptions"),
    TableSpec("subscription_events", mode="merge", cursor="event_at", lag_days=8),
    # inventory and purchasing
    TableSpec("inventory"),
    TableSpec("purchase_orders"),
    TableSpec("inventory_lots"),
    # movement log: rows can arrive backdated by up to 7 days
    TableSpec("inventory_movements", mode="merge", cursor="occurred_at", lag_days=8),
)


def _resource(credentials: str, spec: TableSpec, full_refresh: bool) -> DltResource:
    incremental = None
    if spec.mode == "merge" and spec.cursor and not full_refresh:
        incremental = dlt.sources.incremental(spec.cursor, lag=spec.lag_days * DAY)

    resource = sql_table(
        credentials=credentials,
        schema="public",
        table=spec.name,
        incremental=incremental,
        reflection_level="full_with_precision",
        backend="sqlalchemy",
        excluded_columns=list(spec.excluded_columns) or None,
        # dlt creates one engine per table; a pooled engine would hold its connection until the load ends
        # and exhaust the Supabase session pooler (15 clients)
        engine_kwargs={"poolclass": NullPool},
    )
    # merge updates rows by primary key, which dlt reads from the Postgres schema.
    disposition = "replace" if full_refresh or spec.mode == "replace" else "merge"
    resource.apply_hints(write_disposition=disposition)
    return resource


@dlt.source(name="postgres", max_table_nesting=0)
def postgres_source(credentials: str, full_refresh: bool = False, tables: list[str] | None = None):
    selected = [t for t in TABLES if not tables or t.name in tables]
    for spec in selected:
        yield _resource(credentials, spec, full_refresh)
