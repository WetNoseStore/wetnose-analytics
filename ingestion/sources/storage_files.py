"""Source: files in Supabase Storage (support tickets, reviews, CRM events).

Files are overwritten in full at the source, so the load is replace as well.
For local development and tests, files can be read from a folder (LOCAL_FILES_DIR).
"""

from __future__ import annotations

from collections.abc import Callable, Iterator
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import dlt

from ingestion.contracts import check_rows, required_columns
from ingestion.normalize import keep_raw_as_text, read_csv_bytes, read_json_bytes, with_lineage


@dataclass(frozen=True)
class FileSpec:
    table: str
    filename: str


FILES: tuple[FileSpec, ...] = (
    FileSpec("support_tickets", "support_tickets.json"),
    FileSpec("reviews", "reviews.csv"),
    FileSpec("crm_events", "crm_events.csv"),
)

Reader = Callable[[FileSpec], bytes]


def local_reader(folder: str) -> Reader:
    root = Path(folder)

    def read(spec: FileSpec) -> bytes:
        return (root / spec.filename).read_bytes()

    return read


def supabase_reader(url: str, publishable_key: str, email: str, password: str, bucket: str) -> Reader:
    from supabase import create_client

    # a user that can only read this bucket (db/storage_reader.sql), not the service-role key (D-079)
    client = create_client(url, publishable_key)
    client.auth.sign_in_with_password({"email": email, "password": password})

    def read(spec: FileSpec) -> bytes:
        return client.storage.from_(bucket).download(spec.filename)

    return read


def _parse(spec: FileSpec, data: bytes) -> Iterator[dict[str, Any]]:
    if spec.filename.endswith(".json"):
        return read_json_bytes(data)
    return read_csv_bytes(data)


@dlt.source(name="storage", max_table_nesting=0)
def storage_source(reader: Reader):
    keep_raw_as_text()
    required = required_columns("raw_storage")
    for spec in FILES:

        def rows(spec: FileSpec = spec) -> Iterator[dict[str, Any]]:
            parsed = check_rows(_parse(spec, reader(spec)), spec.table, required[spec.table])
            yield from with_lineage(parsed, source_file=spec.filename)

        yield dlt.resource(
            rows,
            name=spec.table,
            write_disposition="replace",
            # all business columns are text; typing happens in dbt staging
            columns={"_source_row": {"data_type": "bigint"}, "_loaded_at": {"data_type": "timestamp"}},
        )
