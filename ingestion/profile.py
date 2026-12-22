"""Raw-layer profile: python -m ingestion.profile [--out docs/source-profile.md]

Reads the local DuckDB warehouse after `make elt` and reports, per declared source table:
row count, duplicate and null keys, null share of every column, and the date range of the table's
business timestamp. Keys and timestamps come from the dbt source YAML, so the profile follows the
raw-layer contract without a separate list. Feeds the volume and quality columns of
docs/source-audit.md.
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

import duckdb

from ingestion.config import Settings
from ingestion.contracts import TableContract, load_contracts

# business timestamp per table; text columns in file sources are reported as min/max strings
EVENT_TIME = {
    "orders": "created_at",
    "payments": "created_at",
    "returns": "requested_at",
    "users": "created_at",
    "subscriptions": "started_at",
    "subscription_events": "event_at",
    "inventory_movements": "occurred_at",
    "purchase_orders": "ordered_at",
    "support_tickets": "created_at",
    "reviews": "review_date",
    "crm_events": "event_time",
    "daily_spend": "date",
    "campaign_events": "date",
}


def profile_table(con: duckdb.DuckDBPyConnection, t: TableContract) -> dict[str, object]:
    exists = con.execute(
        "select count(*) from information_schema.tables where table_schema = ? and table_name = ?",
        [t.schema, t.name],
    ).fetchone()[0]
    if not exists:
        return {"table": f"{t.schema}.{t.name}", "rows": "not loaded"}

    rel = f'"{t.schema}"."{t.name}"'
    present = {
        r[0]
        for r in con.execute(
            "select column_name from information_schema.columns where table_schema = ? and table_name = ?",
            [t.schema, t.name],
        ).fetchall()
    }
    cols = [c for c in t.columns if c in present]
    rows = con.execute(f"select count(*) from {rel}").fetchone()[0]
    result: dict[str, object] = {"table": f"{t.schema}.{t.name}", "rows": rows}

    if t.key and t.key in present:
        result["dup_keys"] = con.execute(
            f'select count(*) - count(distinct "{t.key}") - count(*) filter (where "{t.key}" is null) '
            f"from {rel}"
        ).fetchone()[0]

    event = EVENT_TIME.get(t.name)
    if event in present and rows:
        lo, hi = con.execute(f'select min("{event}")::varchar, max("{event}")::varchar from {rel}').fetchone()
        result["range"] = f"{lo} … {hi}"

    if rows and cols:
        exprs = ", ".join(f'avg(("{c}" is null)::int)' for c in cols)
        shares = con.execute(f"select {exprs} from {rel}").fetchone()
        nulls = {c: s for c, s in zip(cols, shares, strict=True) if s and s > 0}
        result["nulls"] = ", ".join(f"{c} {s:.1%}" for c, s in sorted(nulls.items(), key=lambda x: -x[1]))
    missing = sorted(set(t.columns) - present)
    if missing:
        result["missing_columns"] = ", ".join(missing)
    return result


def to_markdown(results: list[dict[str, object]]) -> str:
    headers = ["table", "rows", "dup_keys", "range", "nulls", "missing_columns"]
    lines = ["| " + " | ".join(headers) + " |", "|" + " --- |" * len(headers)]
    for r in results:
        lines.append("| " + " | ".join(str(r.get(h, "")) for h in headers) + " |")
    return "\n".join(lines) + "\n"


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Profile the raw layer in the local DuckDB warehouse")
    parser.add_argument("--out", type=Path, help="write the Markdown table to this file")
    args = parser.parse_args(argv)

    settings = Settings.from_env()
    if not settings.duckdb_path.exists():
        print(f"{settings.duckdb_path} not found: run `make elt` first", file=sys.stderr)
        return 1
    con = duckdb.connect(str(settings.duckdb_path), read_only=True)
    report = to_markdown([profile_table(con, t) for t in load_contracts()])
    if args.out:
        args.out.write_text(report, encoding="utf-8")
    print(report)
    return 0


if __name__ == "__main__":
    sys.exit(main())
