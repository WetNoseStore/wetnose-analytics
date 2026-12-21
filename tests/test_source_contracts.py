"""File fixtures must match the column contract declared in the dbt source YAML.

The source YAML is the raw-layer contract (D-027). If an upstream export adds, drops or renames a
column, the fixture and the YAML are updated together, and this test fails until they agree.
"""

import csv
import json
from pathlib import Path

import pytest
import yaml

from ingestion.sources.storage_files import FILES

ROOT = Path(__file__).resolve().parent.parent
FIXTURES = ROOT / "tests" / "fixtures" / "storage"
STORAGE_YAML = ROOT / "dbt" / "models" / "staging" / "storage" / "_storage__sources.yml"
LINEAGE = {"_source_file", "_source_row", "_loaded_at"}


def declared_columns() -> dict[str, set[str]]:
    source = yaml.safe_load(STORAGE_YAML.read_text(encoding="utf-8"))["sources"][0]
    return {t["name"]: {c["name"] for c in t["columns"]} - LINEAGE for t in source["tables"]}


def fixture_columns(filename: str) -> set[str]:
    path = FIXTURES / filename
    if filename.endswith(".json"):
        return {key for row in json.loads(path.read_text(encoding="utf-8")) for key in row}
    with path.open(newline="", encoding="utf-8") as f:
        return set(next(csv.reader(f)))


@pytest.mark.parametrize("spec", FILES, ids=lambda s: s.table)
def test_fixture_matches_source_contract(spec):
    declared = declared_columns()[spec.table]
    found = fixture_columns(spec.filename)
    if spec.filename.endswith(".json"):
        # JSON keys are optional per record: every key must be declared, not every column present
        assert found <= declared, f"undeclared keys: {sorted(found - declared)}"
    else:
        assert found == declared, (
            f"missing: {sorted(declared - found)}, undeclared: {sorted(found - declared)}"
        )
