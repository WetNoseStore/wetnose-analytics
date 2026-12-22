"""Source: Google Sheets with marketing data (sheets channels, daily_spend, campaign_events).

Cell values are read, not their display text: a sheet with a comma-decimal locale shows 18.71 as "18,71",
which cannot be told apart from a thousands separator (D-060). Cells typed as text ("$1,234.50",
"07/02/2025") arrive unchanged and are parsed in staging.
"""

from __future__ import annotations

import json
from collections.abc import Iterator
from typing import Any

import dlt

from ingestion.contracts import check_rows, required_columns
from ingestion.normalize import keep_raw_as_text, rows_from_table, with_lineage

TABS: tuple[str, ...] = ("channels", "daily_spend", "campaign_events")


def open_book(sheet_id: str, service_account_json: str):
    import gspread

    client = gspread.service_account_from_dict(json.loads(service_account_json))
    return client.open_by_key(sheet_id)


@dlt.source(name="sheets", max_table_nesting=0)
def sheets_source(sheet_id: str, service_account_json: str, tabs: tuple[str, ...] = TABS):
    keep_raw_as_text()
    required = required_columns("raw_sheets")
    book = open_book(sheet_id, service_account_json)

    for tab in tabs:

        def rows(tab: str = tab) -> Iterator[dict[str, Any]]:
            values = book.worksheet(tab).get_all_values(
                value_render_option="UNFORMATTED_VALUE", date_time_render_option="FORMATTED_STRING"
            )
            parsed = check_rows(rows_from_table(values), tab, required[tab])
            yield from with_lineage(parsed, source_file=f"sheet:{tab}")

        yield dlt.resource(
            rows,
            name=tab,
            write_disposition="replace",
            columns={"_source_row": {"data_type": "bigint"}, "_loaded_at": {"data_type": "timestamp"}},
        )
