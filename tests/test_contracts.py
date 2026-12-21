"""An empty or incomplete export must stop the load and leave the previous raw table in place."""

import shutil
from pathlib import Path

import dlt
import duckdb
import pytest

from ingestion.contracts import check_rows
from ingestion.sources.storage_files import local_reader, storage_source

FIXTURES = Path(__file__).parent / "fixtures" / "storage"


def test_check_rows_rejects_empty_and_incomplete_exports():
    with pytest.raises(ValueError, match="no rows"):
        check_rows([], "reviews", frozenset({"review_id"}))
    with pytest.raises(ValueError, match="spend_usd"):
        check_rows([{"date": "2025-07-01"}], "marketing_spend", frozenset({"date", "spend_usd"}))


def test_broken_export_does_not_replace_raw(tmp_path):
    files = tmp_path / "files"
    shutil.copytree(FIXTURES, files)
    db_path = tmp_path / "test.duckdb"
    pipeline = dlt.pipeline(
        pipeline_name="test_contracts",
        destination=dlt.destinations.duckdb(str(db_path)),
        dataset_name="raw_storage",
        pipelines_dir=str(tmp_path / "pipelines"),
    )
    pipeline.run(storage_source(local_reader(str(files)))).raise_on_failed_jobs()

    spend = files / "marketing_spend.csv"
    spend.write_text(spend.read_text().replace("spend_usd", "spend", 1))
    with pytest.raises(Exception, match="missing required columns"):
        pipeline.run(storage_source(local_reader(str(files))))

    con = duckdb.connect(str(db_path), read_only=True)
    loaded = con.execute("select count(*) from raw_storage.marketing_spend where spend_usd is not null")
    assert loaded.fetchone()[0] > 0
