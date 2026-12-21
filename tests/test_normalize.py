from ingestion.normalize import (
    dedupe_headers,
    read_csv_bytes,
    read_json_bytes,
    rows_from_table,
    to_text,
    with_lineage,
)


def test_to_text_keeps_dirt_as_is():
    assert to_text("$1,234.50") == "$1,234.50"
    assert to_text(14.5) == "14.5"
    assert to_text(True) == "true"
    assert to_text(None) is None
    assert to_text(["vip", "tx"]) == '["vip", "tx"]'


def test_duplicate_and_empty_headers_are_kept():
    assert dedupe_headers(["date", "spend", "spend", " ", "date"]) == [
        "date",
        "spend",
        "spend_2",
        "column_4",
        "date_2",
    ]


def test_rows_from_table_pads_short_rows_and_skips_blank_rows():
    values = [["a", "b", "c"], ["1", "2"], ["", "", ""], ["4", "5", "6"]]
    assert list(rows_from_table(values)) == [
        {"a": "1", "b": "2", "c": None},
        {"a": "4", "b": "5", "c": "6"},
    ]


def test_csv_with_bom_and_quoted_amounts():
    data = '\ufeffdate,spend\n2025-07-01,"$1,234.50"\n'.encode()
    assert list(read_csv_bytes(data)) == [{"date": "2025-07-01", "spend": "$1,234.50"}]


def test_json_object_is_wrapped_into_list():
    assert list(read_json_bytes(b'{"ticket_id": 1}')) == [{"ticket_id": 1}]


def test_lineage_columns():
    rows = list(with_lineage([{"x": 1}, {"x": 2}], source_file="f.csv"))
    assert [r["_source_row"] for r in rows] == [1, 2]
    assert rows[0]["x"] == "1"
    assert rows[0]["_source_file"] == "f.csv"
    assert rows[0]["_loaded_at"] == rows[1]["_loaded_at"]
