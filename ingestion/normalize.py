"""Shared rules for landing file sources in raw.

Principle (docs/decisions/0002-raw-as-text.md): raw stores everything as text, exactly as delivered.
Types, date formats, "$1,234.50", duplicates and other defects are handled in dbt staging, where each
cleaning rule is visible, versioned and tested. Otherwise the loader silently "fixes" or loses data.
"""

from __future__ import annotations

import csv
import io
import json
from collections.abc import Iterable, Iterator
from datetime import UTC, datetime
from typing import Any


def keep_raw_as_text() -> None:
    """Disables date detection in strings for the current dlt source.

    Otherwise dlt turns "2025-07-11 08:30:00" into a timestamp and moves "07/12/2025" from the same
    column into a separate created_at__v_text column, spreading defects across the schema.
    Call inside a function decorated with @dlt.source.
    """
    import dlt

    dlt.current.source_schema().remove_type_detection("iso_timestamp")


def to_text(value: Any) -> str | None:
    """Scalars to strings, nested structures to JSON strings; None and empty strings stay as is."""
    if value is None:
        return None
    if isinstance(value, str):
        return value
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, (dict, list)):
        return json.dumps(value, ensure_ascii=False, sort_keys=True)
    return str(value)


def clean_header(name: str, position: int) -> str:
    name = (name or "").strip()
    return name or f"column_{position}"


def dedupe_headers(headers: list[str]) -> list[str]:
    """Repeated headers get a suffix so no column is lost."""
    seen: dict[str, int] = {}
    result = []
    for i, raw in enumerate(headers, start=1):
        name = clean_header(raw, i)
        count = seen.get(name, 0)
        seen[name] = count + 1
        result.append(name if count == 0 else f"{name}_{count + 1}")
    return result


def with_lineage(rows: Iterable[dict[str, Any]], source_file: str) -> Iterator[dict[str, Any]]:
    """Adds lineage columns to each row: source file, row number, load time."""
    loaded_at = datetime.now(UTC)
    for number, row in enumerate(rows, start=1):
        record = {key: to_text(value) for key, value in row.items()}
        record["_source_file"] = source_file
        record["_source_row"] = number
        record["_loaded_at"] = loaded_at
        yield record


def rows_from_table(values: list[list[Any]]) -> Iterator[dict[str, Any]]:
    """Converts a value grid (first row is the header) to dicts; fully empty rows are skipped."""
    if not values:
        return
    headers = dedupe_headers([str(h) for h in values[0]])
    for raw in values[1:]:
        if not any(str(cell).strip() for cell in raw if cell is not None):
            continue
        padded = list(raw) + [None] * (len(headers) - len(raw))
        yield dict(zip(headers, padded[: len(headers)], strict=True))


def read_csv_bytes(data: bytes) -> Iterator[dict[str, Any]]:
    text = data.decode("utf-8-sig")
    values = list(csv.reader(io.StringIO(text)))
    yield from rows_from_table(values)


def read_json_bytes(data: bytes) -> Iterator[dict[str, Any]]:
    payload = json.loads(data.decode("utf-8-sig"))
    if isinstance(payload, dict):
        payload = [payload]
    if not isinstance(payload, list):
        raise ValueError("Expected a JSON array of objects")
    for item in payload:
        yield item if isinstance(item, dict) else {"value": item}
