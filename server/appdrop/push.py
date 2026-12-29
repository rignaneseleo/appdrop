"""Wake the phone through FCM. The message carries no app data, only "go and sync"."""

import logging

from google.auth.transport.requests import AuthorizedSession
from google.oauth2 import service_account
from sqlalchemy import select

from .config import settings
from .db import Device, SessionLocal

log = logging.getLogger("appdrop.push")
_session: AuthorizedSession | None = None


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


def wake_phone() -> None:
    """Best effort: without a push the phone still polls every 15 minutes."""
    if not settings.firebase_service_account:
        return
    with SessionLocal() as db:
        device = db.scalar(select(Device).where(Device.revoked_at.is_(None)))
        if not device or not device.fcm_token:
            return
        project = settings.firebase_service_account["project_id"]
        try:
            r = _client().post(
                f"https://fcm.googleapis.com/v1/projects/{project}/messages:send",
                json={
                    "message": {
                        "token": device.fcm_token,
                        "data": {"type": "sync"},
                        "android": {"priority": "HIGH", "ttl": "86400s"},
                    }
                },
                timeout=10,
            )
        except Exception:
            log.exception("FCM push failed")
            return
        if r.status_code == 404:  # UNREGISTERED: the phone sends a new token on its next sync
            device.fcm_token = None
            db.commit()
        elif not r.ok:
            log.error("FCM push failed: %s %s", r.status_code, r.text[:500])
