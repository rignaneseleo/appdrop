import os
import tempfile
from pathlib import Path

os.environ["DATABASE_URL"] = os.environ.get("TEST_DATABASE_URL", "postgresql://appdrop:appdrop@localhost/appdrop_test")
os.environ["PUBLIC_URL"] = "https://drop.test"
os.environ["ADMIN_TOKEN"] = "test-admin-token-0123456789"
os.environ["DATA_DIR"] = tempfile.mkdtemp()
os.environ.pop("FIREBASE_SERVICE_ACCOUNT_JSON", None)
os.environ.pop("GOOGLE_SERVICES_JSON", None)

import pytest
from alembic import command
from alembic.config import Config
from fastapi.testclient import TestClient
from sqlalchemy import text

from appdrop.db import Base, engine
from appdrop.main import app

FIXTURES = Path(__file__).parent / "fixtures"
ADMIN = {"Authorization": "Bearer test-admin-token-0123456789"}


@pytest.fixture(scope="session")
def client():
    with engine.begin() as c:
        c.execute(text("drop schema public cascade; create schema public"))
    command.upgrade(Config(Path(__file__).parents[1] / "alembic.ini"), "head")
    # The MCP session manager runs once per process, so all tests share one client.
    with TestClient(app, base_url="https://drop.test") as c:
        yield c


@pytest.fixture(autouse=True)
def clean(client):
    with engine.begin() as c:
        c.execute(text("truncate " + ", ".join(Base.metadata.tables) + " restart identity cascade"))
    for file in (Path(os.environ["DATA_DIR"]) / "apks").glob("*"):
        file.unlink()


@pytest.fixture
def agent(client):
    r = client.post("/api/admin/agents", json={"name": "VPS"}, headers=ADMIN)
    return {"Authorization": f"Bearer {r.json()['token']}"}


def pair(client, sdk=34):
    url = client.post("/api/admin/pairing", headers=ADMIN).json()["url"]
    r = client.post("/api/pair", json={"code": url.split("#")[1], "name": "Pixel", "sdk": sdk})
    assert r.status_code == 200, r.text
    return {"Authorization": f"Bearer {r.json()['token']}"}


@pytest.fixture
def phone(client):
    return pair(client)


@pytest.fixture
def upload(client, agent):
    def go(name, headers=agent, **data):
        with open(FIXTURES / name, "rb") as f:
            return client.post("/api/releases", files={"apk": f}, data=data, headers=headers)

    return go
