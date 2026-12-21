"""Raw-layer contract: tables, columns and keys declared in the dbt source YAML."""

from __future__ import annotations

from collections.abc import Iterable
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import yaml

SOURCES_DIR = Path(__file__).resolve().parent.parent / "dbt" / "models" / "staging"
LINEAGE = {"_source_file", "_source_row", "_loaded_at"}


@dataclass(frozen=True)
class TableContract:
    schema: str
    name: str
    columns: tuple[str, ...]
    key: str | None
    required: frozenset[str]


def _is_unique_test(test: str | dict) -> bool:
    return test == "unique" or (isinstance(test, dict) and "unique" in test)


def load_contracts(sources_dir: Path = SOURCES_DIR) -> list[TableContract]:
    contracts = []
    for path in sorted(sources_dir.glob("*/_*__sources.yml")):
        for source in yaml.safe_load(path.read_text(encoding="utf-8"))["sources"]:
            for table in source["tables"]:
                columns = [c["name"] for c in table["columns"] if c["name"] not in LINEAGE]
                key = next(
                    (
                        c["name"]
                        for c in table["columns"]
                        if any(_is_unique_test(t) for t in c.get("data_tests") or [])
                    ),
                    None,
                )
                optional = {
                    c["name"] for c in table["columns"] if c.get("config", {}).get("meta", {}).get("optional")
                }
                contracts.append(
                    TableContract(
                        schema=source["schema"],
                        name=table["name"],
                        columns=tuple(columns),
                        key=key,
                        required=frozenset(columns) - optional,
                    )
                )
    return contracts


def required_columns(schema: str) -> dict[str, frozenset[str]]:
    return {c.name: c.required for c in load_contracts() if c.schema == schema}


def check_rows(rows: Iterable[dict[str, Any]], table: str, required: frozenset[str]) -> list[dict[str, Any]]:
    """Stops the load before the raw table is replaced by an empty or incomplete export."""
    checked = list(rows)
    if not checked:
        raise ValueError(f"{table}: export has no rows")
    missing = required - set().union(*checked)
    if missing:
        raise ValueError(f"{table}: missing required columns {sorted(missing)}")
    return checked
