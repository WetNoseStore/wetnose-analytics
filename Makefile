.PHONY: setup elt elt-full profile deps dbt dbt-empty test lint fmt docs docs-static freshness all

DBT = cd dbt && uv run dbt
ENV = set -a; [ -f .env ] && . ./.env; set +a;
# throwaway DuckDB with empty, typed source tables (same as CI)
STUB = DBT_TARGET=dev DUCKDB_PATH=/tmp/wetnose-stub.duckdb

setup:            ## install environment and hooks
	uv sync
	uv run pre-commit install
	$(DBT) deps

elt:              ## load all sources into raw (incremental)
	$(ENV) uv run python -m ingestion.pipeline --source all

elt-full:         ## reload everything
	$(ENV) uv run python -m ingestion.pipeline --source all --full-refresh

profile:          ## raw-layer profile from local DuckDB: rows, duplicate keys, nulls, date ranges
	$(ENV) uv run python -m ingestion.profile

deps:
	$(DBT) deps

dbt:              ## build models and run dbt tests on loaded data
	$(ENV) $(DBT) build --profiles-dir .

dbt-empty:        ## build and test all models on empty sources, no data needed (CI check)
	rm -f /tmp/wetnose-stub.duckdb
	cd dbt && $(STUB) uv run dbt run-operation create_source_stubs --profiles-dir . \
		&& $(STUB) uv run dbt build --empty --profiles-dir .

freshness:        ## check source freshness
	$(ENV) $(DBT) source freshness --profiles-dir .

docs:             ## generate and serve dbt docs on loaded data
	$(ENV) $(DBT) docs generate --profiles-dir . && $(DBT) docs serve --profiles-dir .

docs-static:      ## build the single-file docs site published to GitHub Pages: dbt/site/index.html
	rm -f /tmp/wetnose-stub.duckdb
	cd dbt && $(STUB) uv run dbt run-operation create_source_stubs --profiles-dir . \
		&& $(STUB) uv run dbt seed --profiles-dir . \
		&& $(STUB) uv run dbt snapshot --profiles-dir . \
		&& $(STUB) uv run dbt run --empty --profiles-dir . \
		&& $(STUB) uv run dbt docs generate --static --profiles-dir . \
		&& mkdir -p site && cp target/static_index.html site/index.html

test:             ## Python tests
	uv run pytest

lint:             ## Python and SQL linters
	uv run ruff check .
	uv run ruff format --check .
	uv run sqlfluff lint dbt/models

fmt:
	uv run ruff check --fix .
	uv run ruff format .
	uv run sqlfluff fix dbt/models

all: elt dbt
