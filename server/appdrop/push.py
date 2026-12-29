"""Wake the phone. The message carries no app data, only "go and sync".

With its own Firebase project the server calls FCM itself. Otherwise it asks the relay, see relay.py.
"""

import json
import logging
import time
from typing import Literal

import requests
from google.auth.transport.requests import AuthorizedSession
from google.oauth2 import service_account
from sqlalchemy import select

from .config import settings
from .db import Device, SessionLocal

log = logging.getLogger("appdrop.push")
_session: AuthorizedSession | None = None
_relay_config: dict | None = None
_relay_checked = 0.0


def _client() -> AuthorizedSession:
    global _session
    if _session is None:
        _session = AuthorizedSession(
            service_account.Credentials.from_service_account_info(
                settings.firebase_service_account,
                scopes=["https://www.googleapis.com/auth/firebase.messaging"],
            )
        )
    return _session


def phone_config() -> dict | None:
    """The Firebase settings the phone must use: this server's, or the relay's."""
    global _relay_config, _relay_checked
    if settings.firebase_client or not settings.relay_url:
        return settings.firebase_client
    cache = settings.data_dir / "relay.json"
    if _relay_config is None and cache.exists():
        _relay_config = json.loads(cache.read_text())
    if not _relay_checked or time.monotonic() - _relay_checked > (3600 if _relay_config else 60):
        _relay_checked = time.monotonic()
        try:
            r = requests.get(f"{settings.relay_url}/relay/config", timeout=5)
            r.raise_for_status()
            _relay_config = r.json()["firebase"]
            settings.data_dir.mkdir(parents=True, exist_ok=True)
            cache.write_text(json.dumps(_relay_config))
        except Exception as e:  # keep the last known settings
            log.warning("Relay not reachable, the phone checks every 15 minutes: %s", e)
    return _relay_config


def send(fcm_token: str, data: dict[str, str]) -> Literal["sent", "gone", "failed"]:
    """Send through this server's own Firebase project."""
    if not settings.firebase_service_account:
        return "failed"
    project = settings.firebase_service_account["project_id"]
    try:
        r = _client().post(
            f"https://fcm.googleapis.com/v1/projects/{project}/messages:send",
            json={"message": {"token": fcm_token, "data": data, "android": {"priority": "HIGH", "ttl": "86400s"}}},
            timeout=10,
        )
    except Exception:
        log.exception("FCM push failed")
        return "failed"
    if r.status_code == 404:  # UNREGISTERED
        return "gone"
    if not r.ok:
        log.error("FCM push failed: %s %s", r.status_code, r.text[:500])
        return "failed"
    return "sent"


def _send_by_relay(fcm_token: str) -> Literal["sent", "gone", "failed"]:
    try:
        r = requests.post(f"{settings.relay_url}/relay/wake", json={"fcm_token": fcm_token}, timeout=10)
    except requests.RequestException as e:
        log.warning("Relay push failed: %s", e)
        return "failed"
    if r.status_code == 410:
        return "gone"
    if not r.ok:
        log.warning("Relay push failed: %s %s", r.status_code, r.text[:500])
        return "failed"
    return "sent"


def wake_phone() -> None:
    """Best effort: without a push the phone still polls every 15 minutes."""
    with SessionLocal() as db:
        device = db.scalar(select(Device).where(Device.revoked_at.is_(None)))
        if not device or not device.fcm_token:
            return
        if settings.firebase_service_account:
            result = send(device.fcm_token, {"type": "sync"})
        elif settings.relay_url:
            result = _send_by_relay(device.fcm_token)
        else:
            return
        if result == "gone":  # the phone sends a new token on its next sync
            device.fcm_token = None
            db.commit()
