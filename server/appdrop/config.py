"""Settings, read once from the environment."""

import json
import os
from dataclasses import dataclass
from pathlib import Path

PACKAGE = "com.leorigna.appdrop"


@dataclass(frozen=True)
class Settings:
    database_url: str
    public_url: str
    admin_token: str
    data_dir: Path
    max_apk_bytes: int
    firebase_service_account: dict | None
    firebase_client: dict | None


def _database_url() -> str:
    url = os.environ["DATABASE_URL"]
    # Coolify hands out postgres:// URLs; SQLAlchemy needs the driver spelled out.
    for prefix in ("postgres://", "postgresql://"):
        if url.startswith(prefix):
            return "postgresql+psycopg://" + url[len(prefix):]
    return url


def _firebase_client(raw: str | None) -> dict | None:
    """Reduce google-services.json to the four values the phone needs."""
    if not raw:
        return None
    doc = json.loads(raw)
    # The file lists every Android app of the Firebase project.
    names = [c["client_info"].get("android_client_info", {}).get("package_name") for c in doc["client"]]
    client = doc["client"][names.index(PACKAGE) if PACKAGE in names else 0]
    return {
        "project_id": doc["project_info"]["project_id"],
        "sender_id": doc["project_info"]["project_number"],
        "app_id": client["client_info"]["mobilesdk_app_id"],
        "api_key": client["api_key"][0]["current_key"],
    }


def load() -> Settings:
    admin_token = os.environ["ADMIN_TOKEN"]
    if len(admin_token) < 24:
        raise RuntimeError("ADMIN_TOKEN must be at least 24 characters: openssl rand -hex 24")
    account = os.environ.get("FIREBASE_SERVICE_ACCOUNT_JSON")
    client = _firebase_client(os.environ.get("GOOGLE_SERVICES_JSON"))
    if bool(account) != bool(client):
        raise RuntimeError("Set both FIREBASE_SERVICE_ACCOUNT_JSON and GOOGLE_SERVICES_JSON, or neither")
    return Settings(
        database_url=_database_url(),
        public_url=os.environ["PUBLIC_URL"].rstrip("/"),
        admin_token=admin_token,
        data_dir=Path(os.environ.get("DATA_DIR", "/data")),
        max_apk_bytes=int(os.environ.get("MAX_APK_MB", "300")) * 1024 * 1024,
        firebase_service_account=json.loads(account) if account else None,
        firebase_client=client,
    )


settings = load()
