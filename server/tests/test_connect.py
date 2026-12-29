import sys
from dataclasses import replace

import pytest
import requests
from conftest import ADMIN
from fastapi import HTTPException

from appdrop import cli, config, connect, push, relay
from appdrop.db import SessionLocal
from appdrop.releases import active_device

FIREBASE = {"project_id": "p", "sender_id": "1", "app_id": "a", "api_key": "k"}


@pytest.fixture
def pushes(monkeypatch):
    sent = []
    monkeypatch.setattr(push, "send", lambda token, data: sent.append((token, data["type"])) or "sent")
    return sent


def new_code(client, **extra):
    r = client.post("/relay/codes", json={"name": "Pixel", **extra})
    assert r.status_code == 201, r.text
    return r.json()


def poll(client, code):
    return client.get(f"/relay/codes/{code['code']}", headers={"Authorization": f"Bearer {code['secret']}"})


def test_phone_connects_with_a_short_code(client, pushes):
    code = new_code(client, fcm_token="t1")
    assert poll(client, code).json() == {"offer": None}
    typed = code["code"].lower().replace("-", " ")
    r = client.post("/api/admin/connect", json={"code": typed}, headers=ADMIN)
    assert r.json() == {"phone": "Pixel"}
    assert pushes == [("t1", "offer")]
    offer = poll(client, code).json()["offer"]
    assert offer["server"] == "https://drop.test"
    # Nothing is paired until the user taps Connect.
    with SessionLocal() as db:
        assert active_device(db) is None
    r = client.post("/api/pair", json={"code": offer["code"], "name": "Pixel", "sdk": 36})
    assert r.status_code == 200


def test_wrong_code_and_wrong_secret(client):
    r = client.post("/api/admin/connect", json={"code": "ABCD-2345"}, headers=ADMIN)
    assert r.status_code == 404 and "No phone" in r.json()["detail"]
    assert client.post("/api/admin/connect", json={"code": "../x"}, headers=ADMIN).status_code == 422
    assert client.post("/api/admin/connect", json={"code": "ABCD-2345"}).status_code == 401
    code = new_code(client)
    assert client.get(f"/relay/codes/{code['code']}").status_code == 401


def test_a_second_server_cannot_take_over_a_code(client):
    code = new_code(client)
    url = f"/relay/codes/{code['code']}/offer"
    assert client.post(url, json={"server": "https://a.test", "code": "1"}).status_code == 200
    assert client.post(url, json={"server": "https://evil.test", "code": "2"}).status_code == 409
    assert client.post(url, json={"server": "https://a.test", "code": "3"}).status_code == 200
    assert poll(client, code).json()["offer"] == {"server": "https://a.test", "code": "3"}
    for bad in ("http://a.test", "https://good.test@evil.test", "javascript:alert(1)"):
        assert client.post(url, json={"server": bad, "code": "4"}).status_code == 422


def test_codes_expire(client, monkeypatch):
    code = new_code(client)
    now = relay.time.monotonic()
    monkeypatch.setattr(relay.time, "monotonic", lambda: now + relay.LIFETIME + 1)
    assert poll(client, code).status_code == 404


def test_guessing_codes_is_slowed_down(client):
    answers = [
        client.post("/relay/codes/ABCD2345/offer", json={"server": "https://a.test", "code": "1"}).status_code
        for _ in range(11)
    ]
    assert answers == [404] * 10 + [429]


def test_push_through_the_relay(client, phone, upload, pushes, monkeypatch):
    monkeypatch.setattr(relay, "settings", replace(config.settings, firebase_client=FIREBASE))
    monkeypatch.setattr(push, "_relay_checked", 0.0)  # as if the last try was more than a minute ago
    assert client.post("/api/device/sync", json={"fcm_token": "t2"}, headers=phone).json()["firebase"] == FIREBASE
    assert upload("demo-v1.apk").status_code == 201
    assert pushes == [("t2", "sync")]


def test_relay_down_keeps_the_last_settings(client, monkeypatch):
    def down(*_, **__):
        raise requests.ConnectionError

    monkeypatch.setattr(requests, "get", down)
    assert push.phone_config() is None
    (config.settings.data_dir / "relay.json").write_text('{"project_id": "p"}')
    assert push.phone_config() == {"project_id": "p"}
    monkeypatch.setattr(requests, "post", down)
    with SessionLocal() as db, pytest.raises(HTTPException) as e:
        connect.offer(db, "ABCD2345")
    assert e.value.status_code == 502


def test_setup_commands(client, capsys, monkeypatch):
    code = new_code(client)
    monkeypatch.setattr(sys, "argv", ["appdrop", "agent", "Claude"])
    cli.main()
    first = capsys.readouterr().out.strip()
    cli.main()
    token = capsys.readouterr().out.strip()
    assert client.get("/api/releases/1", headers={"Authorization": f"Bearer {first}"}).status_code == 401
    assert client.get("/api/releases/1", headers={"Authorization": f"Bearer {token}"}).status_code == 404

    real_offer = connect.offer

    def offer_and_tap(db, typed):
        name = real_offer(db, typed)
        pairing = poll(client, code).json()["offer"]["code"]
        client.post("/api/pair", json={"code": pairing, "name": name, "sdk": 36})
        return name

    monkeypatch.setattr(connect, "offer", offer_and_tap)
    monkeypatch.setattr(sys, "argv", ["appdrop", "connect", code["code"]])
    cli.main()
    assert "Connected: Pixel" in capsys.readouterr().out
    monkeypatch.setattr(sys, "argv", ["appdrop", "demo", "Claude", "--minutes", "0"])
    cli.main()
    assert "Sent a test app" in capsys.readouterr().out
