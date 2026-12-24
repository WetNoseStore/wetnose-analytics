"""Load settings: everything comes from environment variables (.env locally, GitHub Secrets in CI)."""

from __future__ import annotations

import os
from dataclasses import dataclass
from pathlib import Path

PROJECT_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_DUCKDB_PATH = PROJECT_ROOT / "data" / "wetnose.duckdb"


def _env(name: str, default: str = "") -> str:
    return os.getenv(name, default).strip()


def load_dotenv(path: Path = PROJECT_ROOT / ".env") -> None:
    """Minimal dependency-free .env loader. Does not override variables that are already set."""
    if not path.exists():
        return
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        os.environ.setdefault(key.strip(), value.strip().strip('"').strip("'"))


@dataclass(frozen=True)
class Settings:
    destination: str  # duckdb (local development) or bigquery (production)
    duckdb_path: Path
    db_uri: str
    supabase_url: str
    supabase_publishable_key: str
    supabase_etl_email: str
    supabase_etl_password: str
    supabase_bucket: str
    local_files_dir: str  # if set, files are read from this folder instead of Supabase Storage
    google_sheet_id: str
    google_service_account_json: str

    @classmethod
    def from_env(cls) -> Settings:
        load_dotenv()
        return cls(
            destination=_env("DESTINATION", "duckdb").lower(),
            duckdb_path=Path(_env("DUCKDB_PATH") or DEFAULT_DUCKDB_PATH),
            db_uri=normalize_pg_uri(_env("ANALYTICS_DB_URI") or _env("DB_URI")),
            supabase_url=_env("SUPABASE_URL"),
            supabase_publishable_key=_env("SUPABASE_PUBLISHABLE_KEY"),
            supabase_etl_email=_env("SUPABASE_ETL_EMAIL"),
            supabase_etl_password=_env("SUPABASE_ETL_PASSWORD"),
            supabase_bucket=_env("SUPABASE_BUCKET") or "wn_support",
            local_files_dir=_env("LOCAL_FILES_DIR"),
            google_sheet_id=_env("GOOGLE_SHEET_ID"),
            google_service_account_json=_env("GOOGLE_SERVICE_ACCOUNT_JSON"),
        )


def normalize_pg_uri(uri: str) -> str:
    """SQLAlchemy accepts only the postgresql:// scheme, while Supabase issues postgres://."""
    if uri.startswith("postgres://"):
        return "postgresql://" + uri[len("postgres://") :]
    return uri
