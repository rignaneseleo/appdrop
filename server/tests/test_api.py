import hashlib
import io
import json
import threading
import time
import zipfile

from conftest import ADMIN, FIXTURES, pair
from sqlalchemy import text

from appdrop import push, releases
from appdrop.config import _firebase_client, settings
from appdrop.db import engine


def sync(client, phone):
    r = client.post("/api/device/sync", json={}, headers=phone)
    assert r.status_code == 200, r.text
    return r.json()


def report(client, phone, release_id, status, **extra):
    return client.post(f"/api/device/releases/{release_id}/status", json={"status": status, **extra}, headers=phone)


def stored():
    return sorted(p.name for p in (settings.data_dir / "apks").glob("*"))


def test_full_path_from_upload_to_installed(client, phone, agent, upload):
    r = upload("demo-v1.apk", note="First build")
    assert r.status_code == 201, r.text
    assert r.json()["status"] == "pending"
    shown = sync(client, phone)["releases"][0]
    assert (shown["package_name"], shown["label"], shown["version_code"]) == ("com.example.demo", "Demo", 1)
    assert shown["permissions"] == ["android.permission.INTERNET"]
    assert shown["agent"]["name"] == "VPS" and shown["note"] == "First build"

    apk = client.get(f"/api/device/releases/{shown['id']}/apk", headers=phone)
    assert hashlib.sha256(apk.content).hexdigest() == shown["sha256"]
    assert apk.content == (FIXTURES / "demo-v1.apk").read_bytes()

    assert report(client, phone, shown["id"], "installing").status_code == 204
    assert report(client, phone, shown["id"], "installed").status_code == 204
    assert client.get(f"/api/releases/{shown['id']}", headers=agent).json()["status"] == "installed"
    assert stored() == []
    assert report(client, phone, shown["id"], "failed").status_code == 409


def test_reads_every_permission_tag_but_not_what_android_implies(client, phone, upload):
    upload("demo-v5-implied.apk")
    assert sync(client, phone)["releases"][0]["permissions"] == [
        "android.permission.INTERNET",
        "android.permission.VIBRATE",
        "android.permission.WRITE_EXTERNAL_STORAGE",
    ]


def test_android_17_phones_also_see_the_permission_android_adds(client, upload):
    phone = pair(client, sdk=37)
    upload("demo-v1.apk")
    assert sync(client, phone)["releases"][0]["permissions"] == [
        "android.permission.ACCESS_LOCAL_NETWORK",
        "android.permission.INTERNET",
    ]


def test_newer_build_replaces_the_waiting_one(client, phone, upload):
    first = upload("demo-v1.apk").json()["id"]
    second = upload("demo-v2.apk").json()["id"]
    assert [r["id"] for r in sync(client, phone)["releases"]] == [second]
    assert stored() == [f"{second}.apk"]
    assert report(client, phone, first, "installed").status_code == 409


def test_history_has_every_outcome_newest_first(client, phone, agent, upload):
    replaced = upload("demo-v1.apk").json()["id"]
    installed = upload("demo-v2.apk").json()["id"]
    report(client, phone, installed, "installed")
    waiting = upload("demo-v3-camera.apk").json()["id"]
    history = client.get("/api/device/history", headers=phone).json()["releases"]
    assert [(r["id"], r["status"], r["has_apk"]) for r in history] == [
        (waiting, "pending", True),
        (installed, "installed", False),
        (replaced, "superseded", False),
    ]
    assert client.get("/api/device/history", headers=agent).status_code == 401


def test_failed_install_explains_itself_and_can_be_retried(client, phone, agent, upload):
    rid = upload("demo-v4-otherkey.apk").json()["id"]
    report(client, phone, rid, "failed", error_code="signature_mismatch", error="different key")
    status = client.get(f"/api/releases/{rid}", headers=agent).json()
    assert status["error_code"] == "signature_mismatch" and "keystore" in status["hint"]
    assert report(client, phone, rid, "installed").status_code == 204
    assert client.get(f"/api/releases/{rid}", headers=agent).json()["error"] is None


def test_signing_certificates_differ_between_keys(client, phone, upload):
    upload("demo-v1.apk")
    a = sync(client, phone)["releases"][0]["cert_sha256"]
    upload("demo-v4-otherkey.apk")
    assert a != sync(client, phone)["releases"][0]["cert_sha256"]


def test_bad_files_are_refused(client, phone, upload, agent, tmp_path):
    assert "not signed" in upload("unsigned.apk").json()["detail"]
    r = client.post("/api/releases", files={"apk": b"hello"}, headers=agent)
    assert r.status_code == 422 and "not an APK" in r.json()["detail"]
    assert stored() == []


def test_size_limit(client, phone, upload, monkeypatch):
    monkeypatch.setattr(releases, "settings", type("S", (), {**vars(settings), "max_apk_bytes": 100})())
    assert upload("demo-v1.apk").status_code == 413
    assert stored() == []


def test_uploads_are_refused_before_their_body_is_read(client, agent):
    def body():
        raise AssertionError("the body was read")
        yield b""

    def post(path, headers=None, length="1000"):
        return client.post(path, content=body(), headers={"Content-Length": length, **(headers or {})})

    assert post("/api/releases").status_code == 401
    assert post("/api/admin/app", agent).status_code == 401
    assert post("/api/upload/up_wrong").status_code == 410
    too_big = str(settings.max_apk_bytes * 2)
    assert post("/api/releases", agent, too_big).status_code == 413
    assert post("/api/pair", length="2000000").status_code == 413
    assert client.post("/api/releases", content=body(), headers=agent).status_code == 411
    assert client.post("/api/device/unpair").status_code == 401


def test_upload_needs_a_phone(client, upload):
    r = upload("demo-v1.apk")
    assert r.status_code == 409 and "https://drop.test" in r.json()["detail"]


def test_each_token_only_opens_its_own_door(client, phone, agent, upload):
    rid = upload("demo-v1.apk").json()["id"]
    assert client.get(f"/api/releases/{rid}", headers=phone).status_code == 401
    assert client.post("/api/device/sync", json={}, headers=agent).status_code == 401
    assert client.get(f"/api/device/releases/{rid}/apk", headers=agent).status_code == 401
    for headers in ({}, agent, phone, {"Authorization": "Bearer x"}):
        assert client.get("/api/admin/state", headers=headers).status_code == 401
    other = client.post("/api/admin/agents", json={"name": "Other"}, headers=ADMIN).json()["token"]
    assert client.get(f"/api/releases/{rid}", headers={"Authorization": f"Bearer {other}"}).status_code == 404


def test_revoked_agent_is_locked_out_and_its_requests_disappear(client, phone, agent, upload):
    upload("demo-v1.apk")
    agent_id = sync(client, phone)["agents"][0]["id"]
    assert client.delete(f"/api/device/agents/{agent_id}", headers=phone).status_code == 204
    assert upload("demo-v2.apk").status_code == 401
    state = sync(client, phone)
    assert state["agents"] == [] and all(r["status"] == "rejected" for r in state["releases"])
    assert stored() == []


def test_pairing_code_works_once_and_expires(client):
    url = client.post("/api/admin/pairing", headers=ADMIN).json()["url"]
    body = {"code": url.split("#")[1], "name": "Pixel", "sdk": 34}
    assert client.post("/api/pair", json=body).status_code == 200
    assert client.post("/api/pair", json=body).status_code == 410
    url = client.post("/api/admin/pairing", headers=ADMIN).json()["url"]
    with engine.begin() as c:
        c.execute(text("update pairing_codes set expires_at = now() - interval '1 minute'"))
    assert client.post("/api/pair", json={**body, "code": url.split("#")[1]}).status_code == 410


def test_pairing_the_same_phone_again_changes_the_device_id(client, phone):
    # The admin page watches this id to know that the QR code was used.
    state = lambda: client.get("/api/admin/state", headers=ADMIN).json()["device"]
    before = state()
    pair(client)
    assert state()["name"] == before["name"]
    assert state()["id"] != before["id"]


def test_pairing_a_new_phone_replaces_the_old_one(client, phone):
    new = pair(client)
    assert client.post("/api/device/sync", json={}, headers=phone).status_code == 401
    assert client.post("/api/device/sync", json={}, headers=new).status_code == 200


def test_wait_returns_as_soon_as_the_phone_answers(client, phone, agent, upload):
    rid = upload("demo-v1.apk").json()["id"]
    threading.Timer(0.5, lambda: report(client, phone, rid, "rejected")).start()
    start = time.monotonic()
    r = client.get(f"/api/releases/{rid}?wait=20", headers=agent).json()
    assert r["status"] == "rejected" and time.monotonic() - start < 5


def test_push_wakes_the_phone_and_forgets_dead_tokens(client, phone, upload, monkeypatch):
    sent = []

    class Fake:
        code = 200

        def post(self, url, json, timeout):
            sent.append((url, json))
            return type("R", (), {"status_code": self.code, "ok": self.code == 200, "text": ""})()

    fake = Fake()
    monkeypatch.setattr(push, "_client", lambda: fake)
    monkeypatch.setattr(
        push, "settings", type("S", (), {**vars(settings), "firebase_service_account": {"project_id": "p"}})()
    )
    client.post("/api/device/sync", json={"fcm_token": "abc"}, headers=phone)
    upload("demo-v1.apk")
    assert "/projects/p/" in sent[0][0]
    assert sent[0][1]["message"]["token"] == "abc" and sent[0][1]["message"]["data"] == {"type": "sync"}
    fake.code = 404
    upload("demo-v2.apk")
    upload("demo-v2.apk")
    assert len(sent) == 2


def test_firebase_settings_come_from_this_app():
    def app(package):
        info = {"mobilesdk_app_id": f"id of {package}", "android_client_info": {"package_name": package}}
        return {"client_info": info, "api_key": [{"current_key": "k"}]}

    project = {"project_id": "p", "project_number": "1"}

    def chosen(*packages):
        return _firebase_client(json.dumps({"project_info": project, "client": [app(p) for p in packages]}))["app_id"]

    assert chosen("com.example.other", "com.leorigna.appdrop") == "id of com.leorigna.appdrop"
    assert chosen("com.example.other") == "id of com.example.other"


def test_pages_and_app_download(client):
    assert "Admin token" in client.get("/").text
    assert client.get("/app.apk").status_code == 404
    with open(FIXTURES / "demo-v1.apk", "rb") as f:
        assert client.post("/api/admin/app", files={"apk": f}, headers=ADMIN).status_code == 204
    assert client.get("/app.apk").content == (FIXTURES / "demo-v1.apk").read_bytes()
    assert "Download the app" in client.get("/pair").text
    assert "The relay at drop.test" in client.get("/privacy").text
    assert client.get("/healthz").json() == {"ok": True}


def test_the_demo_gives_every_phone_its_own_test_app(client):
    def pair():
        token = client.post("/demo/api/pair", json={"code": "demo", "name": "Pixel", "sdk": 36}).json()["token"]
        return {"Authorization": f"Bearer {token}"}

    def release(phone):
        return client.post("/demo/api/device/sync", json={}, headers=phone).json()["releases"][0]

    mine, other = pair(), pair()
    waiting = release(mine)
    assert (waiting["status"], waiting["package_name"]) == ("pending", "com.leorigna.appdrop.demo")
    url = f"/demo/api/device/releases/{waiting['id']}"
    content = client.get(f"{url}/apk", headers=mine).content
    assert (len(content), hashlib.sha256(content).hexdigest()) == (waiting["size"], waiting["sha256"])
    assert client.get(f"{url}/icon", headers=mine).status_code == 200
    assert client.post(f"{url}/status", json={"status": "installed"}, headers=mine).status_code == 204
    assert (release(mine)["status"], release(other)["status"]) == ("installed", "pending")
    assert client.get("/demo/api/device/history", headers=mine).json()["releases"] == [release(mine)]
    assert client.delete("/demo/api/device/agents/1", headers=other).status_code == 204
    assert release(other)["status"] == "rejected"
    assert client.post("/demo/api/device/unpair", headers=mine).status_code == 204
    # The demo and the real server do not know each other's phones.
    assert client.post("/api/device/sync", json={}, headers=mine).status_code == 401
    assert client.post("/demo/api/device/sync", json={}).status_code == 401


def test_the_phone_gets_the_icon_of_a_build_that_is_not_installed(client, phone, agent, upload):
    release_id = upload("demo-v6-icon.apk").json()["id"]
    url = f"/api/device/releases/{release_id}/icon"
    assert client.get(url).status_code == 401
    r = client.get(url, headers=phone)
    assert r.status_code == 200
    with zipfile.ZipFile(io.BytesIO(r.content)) as z:
        # The icon, and the layer it points to.
        assert sorted(z.namelist()) == ["AndroidManifest.xml", "res/drawable/check.xml", "res/drawable/icon.xml", "resources.arsc"]
        assert z.getinfo("resources.arsc").compress_type == zipfile.ZIP_STORED

    # No icon in the app, and no APK any more.
    assert client.get(f"/api/device/releases/{upload('demo-v1.apk').json()['id']}/icon", headers=phone).status_code == 404
    assert client.get(url, headers=phone).status_code == 404
