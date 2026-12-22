"""Integration test: the file source loads fixtures into local DuckDB as text."""

from pathlib import Path

import dlt
import duckdb

from ingestion.sources.storage_files import FILES, local_reader, storage_source

FIXTURES = Path(__file__).parent / "fixtures" / "storage"


def test_storage_files_land_in_raw_as_text(tmp_path):
    db_path = tmp_path / "test.duckdb"
    pipeline = dlt.pipeline(
        pipeline_name="test_storage",
        destination=dlt.destinations.duckdb(str(db_path)),
        dataset_name="raw_storage",
        pipelines_dir=str(tmp_path / "pipelines"),
    )
    pipeline.run(storage_source(local_reader(str(FIXTURES)))).raise_on_failed_jobs()

    con = duckdb.connect(str(db_path), read_only=True)
    tables = {
        r[0]
        for r in con.execute(
            "select table_name from information_schema.tables where table_schema = 'raw_storage'"
        ).fetchall()
    }
    assert {f.table for f in FILES} <= tables

    # duplicates and dirty formats are not fixed at load
    def scalar(sql):
        return con.execute(sql).fetchall()[0][0]

    assert scalar("select count(*) from raw_storage.crm_events where event_id = 'ev_2'") == 2
    event_time = scalar("select event_time from raw_storage.crm_events where _source_row = 2")
    assert event_time == "07/01/2025 10:00"

    # mixed-format dates stay as text in a single column
    types = dict(
        con.sql(
            "select column_name, data_type from information_schema.columns "
            "where table_schema = 'raw_storage' and table_name = 'support_tickets'"
        ).fetchall()
    )
    assert types["created_at"] == "VARCHAR"
    assert "created_at__v_text" not in types
    assert types["_loaded_at"].startswith("TIMESTAMP")
