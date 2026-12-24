"""ELT entry point: python -m ingestion.pipeline --source all [--full-refresh]

Each source loads through its own pipeline into its own dataset: raw_postgres, raw_storage, raw_sheets.
This keeps every table's origin visible and incremental state separate per source.
"""

from __future__ import annotations

import argparse
import logging
import sys

import dlt

from ingestion.config import Settings
from ingestion.sources.postgres import TABLES, postgres_source

log = logging.getLogger("wetnose.ingestion")
SOURCES = ("postgres", "storage", "sheets")


def destination(settings: Settings):
    if settings.destination == "bigquery":
        # key file from GOOGLE_APPLICATION_CREDENTIALS, location from DESTINATION__BIGQUERY__LOCATION
        return dlt.destinations.bigquery()
    if settings.destination == "duckdb":
        settings.duckdb_path.parent.mkdir(parents=True, exist_ok=True)
        return dlt.destinations.duckdb(str(settings.duckdb_path))
    raise SystemExit(f"Unknown DESTINATION={settings.destination!r}: expected duckdb or bigquery")


def build_source(name: str, settings: Settings, full_refresh: bool):
    if name == "postgres":
        if not settings.db_uri:
            raise SystemExit("ANALYTICS_DB_URI (or DB_URI) is not set")
        return postgres_source(credentials=settings.db_uri, full_refresh=full_refresh)

    if name == "storage":
        from ingestion.sources import storage_files as sf

        if settings.local_files_dir:
            reader = sf.local_reader(settings.local_files_dir)
        else:
            if not (
                settings.supabase_url
                and settings.supabase_publishable_key
                and settings.supabase_etl_email
                and settings.supabase_etl_password
            ):
                raise SystemExit(
                    "SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY, SUPABASE_ETL_EMAIL and SUPABASE_ETL_PASSWORD, "
                    "or LOCAL_FILES_DIR, are required"
                )
            reader = sf.supabase_reader(
                settings.supabase_url,
                settings.supabase_publishable_key,
                settings.supabase_etl_email,
                settings.supabase_etl_password,
                settings.supabase_bucket,
            )
        return sf.storage_source(reader)

    if name == "sheets":
        from ingestion.sources.google_sheets import sheets_source

        if not (settings.google_sheet_id and settings.google_service_account_json):
            raise SystemExit("GOOGLE_SHEET_ID and GOOGLE_SERVICE_ACCOUNT_JSON are required")
        return sheets_source(settings.google_sheet_id, settings.google_service_account_json)

    raise SystemExit(f"Unknown source {name!r}")


def run(name: str, settings: Settings, full_refresh: bool) -> None:
    pipeline = dlt.pipeline(
        pipeline_name=f"wetnose_{name}",
        destination=destination(settings),
        dataset_name=f"raw_{name}",
    )
    source = build_source(name, settings, full_refresh)
    info = pipeline.run(source, refresh="drop_resources" if full_refresh else None)
    info.raise_on_failed_jobs()
    counts = pipeline.last_trace.last_normalize_info.row_counts
    for table, n in sorted(counts.items()):
        if not table.startswith("_dlt"):
            log.info("%s.%s: %s rows", f"raw_{name}", table, n)
    if name == "postgres":
        # a table without an RLS policy for the reader role returns zero rows and no error
        empty = [t.name for t in TABLES if (full_refresh or t.mode == "replace") and not counts.get(t.name)]
        if empty:
            raise RuntimeError(f"No rows loaded from: {', '.join(empty)}. Check RLS policies and grants")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Load WetNose sources into the warehouse raw layer")
    parser.add_argument("--source", choices=(*SOURCES, "all"), default="all")
    parser.add_argument(
        "--full-refresh",
        action="store_true",
        help="reload everything, resetting incremental state",
    )
    args = parser.parse_args(argv)
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")

    settings = Settings.from_env()
    names = SOURCES if args.source == "all" else (args.source,)
    failed = []
    for name in names:
        try:
            log.info("Loading source %s -> %s", name, settings.destination)
            run(name, settings, args.full_refresh)
        except SystemExit as exc:
            log.error("%s: %s", name, exc)
            failed.append(name)
        except Exception:
            log.exception("%s: load failed", name)
            failed.append(name)
    if failed:
        log.error("Failed to load: %s", ", ".join(failed))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
