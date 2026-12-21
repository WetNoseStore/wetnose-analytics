"""Raw-layer profile on fixture data: contracts come from the source YAML, duplicates are counted."""

from pathlib import Path

import dlt
import duckdb

from ingestion.contracts import load_contracts
from ingestion.profile import profile_table, to_markdown
from ingestion.sources.storage_files import local_reader, storage_source

FIXTURES = Path(__file__).parent / "fixtures" / "storage"


def test_contracts_cover_all_sources():
    contracts = {(c.schema, c.name): c for c in load_contracts()}
    assert contracts[("raw_postgres", "orders")].key == "order_id"
    assert contracts[("raw_storage", "crm_events")].key == "event_id"
    assert ("raw_sheets", "daily_spend") in contracts


def test_profile_counts_duplicates_and_missing_tables(tmp_path):
    db_path = tmp_path / "test.duckdb"
    pipeline = dlt.pipeline(
        pipeline_name="test_profile",
        destination=dlt.destinations.duckdb(str(db_path)),
        dataset_name="raw_storage",
        pipelines_dir=str(tmp_path / "pipelines"),
    )
    pipeline.run(storage_source(local_reader(str(FIXTURES)))).raise_on_failed_jobs()

    con = duckdb.connect(str(db_path), read_only=True)
    contracts = {c.name: c for c in load_contracts()}
    crm = profile_table(con, contracts["crm_events"])
    assert crm["rows"] == 4
    assert crm["dup_keys"] == 1
    assert profile_table(con, contracts["orders"])["rows"] == "not loaded"
    assert "| raw_storage.crm_events | 4 | 1 |" in to_markdown([crm])
