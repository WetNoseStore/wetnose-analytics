# ADR 0001. Analytics in a separate warehouse (BigQuery), not in the store database

Status: Accepted · 2026-12-18

## Context
Operational data lives in Supabase Postgres, with the rest in Storage files and Google Sheets.
Analytics needs data from all three, heavy queries and load history.

## Options
1. An `analytics` schema in the same Supabase database.
2. A separate BigQuery warehouse.
3. Local DuckDB / MotherDuck.

## Decision
BigQuery for production, DuckDB for local development and tests. dbt models are the same for both.

## Rationale
- Analytical queries do not load the store database, and store changes do not break reports without warning.
- All sources, including files and Google Sheets, meet in one warehouse.
- BigQuery has a free tier (10 GiB of storage and 1 TiB of queries per month), is widely used, and connects to any BI tool.
- DuckDB allows development and test runs without the cloud and at no cost.

## Consequences
An ELT pipeline and a schedule (GitHub Actions) are required, plus a dedicated GCP service account
and a GCP project with billing enabled: the sandbox has no DML, which merge loads and snapshots need.
