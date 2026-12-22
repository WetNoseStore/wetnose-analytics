"""Google Sheets source offline: the workbook is replaced by a stub with the same methods as gspread."""

import dlt
import duckdb

from ingestion.sources import google_sheets

PLATFORM = ("platform_reported_signups", "platform_reported_revenue")


class FakeWorksheet:
    def __init__(self, values):
        self._values = values

    def get_all_values(self, value_render_option, date_time_render_option):
        # numbers must not depend on the sheet locale ("18,71")
        assert value_render_option == "UNFORMATTED_VALUE"
        assert date_time_render_option == "FORMATTED_STRING"
        return self._values


class FakeBook:
    def __init__(self, tabs):
        self._tabs = tabs

    def worksheet(self, name):
        return FakeWorksheet(self._tabs[name])


def test_sheet_tabs_load_as_text(tmp_path, monkeypatch):
    tabs = {
        "channels": [
            ["channel_id", "utm_source", "channel_name", "channel_type"],
            ["1", "google", "Google Ads", "paid_search"],
            ["2", " instagram", "meta ads", "paid_social"],
        ],
        "daily_spend": [
            ["date", "channel_id", "campaign", "impressions", "clicks", "spend_usd", *PLATFORM],
            ["07/02/2025", "1", "brand_search", "10000", "300", "$1,234.50", "12", "800.10"],
            ["2025-07-03", 1, "brand_search", 207, 11, 18.71, 2, 36],
            [""] * 8,
        ],
        "campaign_events": [
            ["date", "channel_id", "campaign", "event", "reason"],
            ["2025-07-11", "2", "prospecting_v1", "launched", ""],
        ],
    }
    monkeypatch.setattr(google_sheets, "open_book", lambda *_: FakeBook(tabs))

    db_path = tmp_path / "test.duckdb"
    pipeline = dlt.pipeline(
        pipeline_name="test_sheets",
        destination=dlt.destinations.duckdb(str(db_path)),
        dataset_name="raw_sheets",
        pipelines_dir=str(tmp_path / "pipelines"),
    )
    pipeline.run(google_sheets.sheets_source("sheet-id", "{}")).raise_on_failed_jobs()

    con = duckdb.connect(str(db_path), read_only=True)
    rows = con.execute(
        "select date, spend_usd, platform_reported_revenue, _source_file "
        "from raw_sheets.daily_spend order by _source_row"
    ).fetchall()
    assert rows == [
        ("07/02/2025", "$1,234.50", "800.10", "sheet:daily_spend"),
        ("2025-07-03", "18.71", "36", "sheet:daily_spend"),
    ]
    assert con.execute("select count(*) from raw_sheets.channels").fetchall()[0][0] == 2
