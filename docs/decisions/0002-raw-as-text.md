# ADR 0002. File sources are stored in raw as text

Status: Accepted · 2026-12-18

## Context
CSV, JSON and Google Sheets data arrive dirty: amounts like `$1,234.50`, `MM/DD/YYYY` dates mixed
with ISO, blanks, duplicates, negative values. By default dlt infers types and, on a conflict, splits
one column into several (`created_at` and `created_at__v_text`).

## Decision
- All business columns from file sources load as strings; date detection is disabled.
- Google Sheets are read as cell values, not display text: the display depends on the sheet locale (D-060).
- Each load replaces the previous version of a file; versions are not kept. Only ad spend has a change history, a dbt snapshot (D-082).
- Each row gets `_source_file`, `_source_row` and `_loaded_at`.
- Typing, format parsing and deduplication happen in dbt staging.
- Postgres loads with native types: its schema is already strict.

## Rationale
A cleaning rule must be visible in code, versioned and covered by a test.
A loader that silently fixes data hides quality issues and makes them impossible to measure.
`_source_row` traces any bad record back to its line in the source file.
