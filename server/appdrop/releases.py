"""Release lifecycle, shared by the REST API and the MCP tools."""

import hashlib
import os
import tempfile
import time
from pathlib import Path
from typing import BinaryIO, Literal

from fastapi import HTTPException
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.orm import Session, joinedload

from . import apk
from .config import settings
from .db import FINAL_STATUSES, OPEN_STATUSES, Agent, Device, Release, SessionLocal, now
from .push import wake_phone

HINTS = {
    "pending": "Waiting for the user to approve on the phone.",
    "installing": "Approved. The phone is downloading or installing it.",
    "installed": "Installed on the phone.",
    "rejected": "The user declined. Do not upload it again unless the user asks.",
    "superseded": "A newer upload of the same app replaced this one.",
}
FAILURE_HINTS = {
    "signature_mismatch": "The installed app was signed with a different key. Rebuild with the original keystore, "
    "or ask the user to uninstall the app first (this deletes its data).",
    "version_downgrade": "versionCode is lower than the installed one. Increase versionCode and rebuild.",
    "canceled": "The user closed Android's confirmation. Do not upload again: they can retry on the phone.",
    "storage": "The phone has not enough free space.",
    "incompatible": "The APK does not support this phone (ABI or minSdk).",
    "developer_verification": "Android blocked an app from an unregistered developer. The user must allow it in "
    "Developer options, or the developer must register the package with Google.",
}


class StatusReport(BaseModel):
    status: Literal["installing", "installed", "rejected", "failed"]
    error_code: str | None = Field(None, max_length=50)
    error: str | None = None


def apk_path(release: Release) -> Path:
    return settings.data_dir / "apks" / f"{release.id}.apk"


def shown_permissions(release: Release, phone_sdk: int) -> list[str]:
    """What the phone will find in the APK, which includes what Android adds to apps built for older versions.

    App version 0.1.0 refuses an APK with more permissions than listed here.
    """
    permissions = set(release.permissions)
    if phone_sdk >= 37 > release.target_sdk and "android.permission.INTERNET" in permissions:
        permissions.add("android.permission.ACCESS_LOCAL_NETWORK")
    return sorted(permissions)


def public(release: Release, phone_sdk: int = 0) -> dict:
    return {
        "id": release.id,
        "agent": {"id": release.agent_id, "name": release.agent.name},
        "package_name": release.package_name,
        "label": release.label,
        "version_name": release.version_name,
        "version_code": release.version_code,
        "min_sdk": release.min_sdk,
        "target_sdk": release.target_sdk,
        "permissions": shown_permissions(release, phone_sdk),
        "cert_sha256": release.cert_sha256,
        "sha256": release.sha256,
        "size": release.size,
        "has_apk": apk_path(release).exists(),
        "note": release.note,
        "status": release.status,
        "error_code": release.error_code,
        "error": release.error,
        "created_at": release.created_at.isoformat(),
        "updated_at": release.updated_at.isoformat(),
    }


def for_agent(release: Release) -> dict:
    hint = HINTS.get(release.status) or FAILURE_HINTS.get(release.error_code or "", "The install failed, see error.")
    keys = ("id", "package_name", "label", "version_name", "version_code", "status", "error_code", "error")
    return {k: v for k, v in public(release).items() if k in keys} | {"hint": hint}


def active_device(db: Session) -> Device | None:
    return db.scalar(select(Device).where(Device.revoked_at.is_(None)))


def create(db: Session, agent: Agent, upload: BinaryIO, note: str) -> Release:
    if not active_device(db):
        raise HTTPException(409, f"No phone is paired yet. The user can pair one at {settings.public_url}")
    folder = settings.data_dir / "apks"
    folder.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(dir=folder, suffix=".part")
    tmp = Path(tmp_name)
    try:
        digest, size = hashlib.sha256(), 0
        with os.fdopen(fd, "wb") as out:
            while chunk := upload.read(1024 * 1024):
                size += len(chunk)
                if size > settings.max_apk_bytes:
                    raise HTTPException(413, f"APK is larger than {settings.max_apk_bytes // 1024 // 1024} MB")
                digest.update(chunk)
                out.write(chunk)
        try:
            info = apk.inspect(tmp)
        except apk.InvalidApk as e:
            raise HTTPException(422, str(e)) from e

        release = Release(
            agent_id=agent.id, sha256=digest.hexdigest(), size=size, note=note.strip()[:500], **vars(info)
        )
        # One card per app on the phone: a new build replaces the one still waiting.
        for old in db.scalars(
            select(Release).where(
                Release.package_name == info.package_name,
                Release.agent_id == agent.id,
                Release.status.in_(("pending", "failed")),
            )
        ):
            if old.status == "pending":
                old.status = "superseded"
            apk_path(old).unlink(missing_ok=True)
        db.add(release)
        db.flush()
        tmp.rename(apk_path(release))
        db.commit()
    finally:
        tmp.unlink(missing_ok=True)
    wake_phone()
    return release


def get_for_agent(db: Session, agent: Agent, release_id: int) -> Release:
    release = db.scalar(select(Release).where(Release.id == release_id, Release.agent_id == agent.id))
    if not release:
        raise HTTPException(404, "Release not found")
    return release


def wait_until_final(agent_id: int, release_id: int, seconds: int) -> Release:
    """Block until the phone reports a final status, without holding a DB connection."""
    deadline = time.monotonic() + min(max(seconds, 0), 55)
    while True:
        with SessionLocal() as db:
            release = db.scalar(
                select(Release)
                .options(joinedload(Release.agent))
                .where(Release.id == release_id, Release.agent_id == agent_id)
            )
        if not release:
            raise HTTPException(404, "Release not found")
        if release.status in FINAL_STATUSES or time.monotonic() >= deadline:
            return release
        time.sleep(1)


def report(db: Session, release_id: int, status: str, error_code: str | None, error: str | None) -> Release:
    release = db.scalar(select(Release).where(Release.id == release_id).with_for_update())
    if not release:
        raise HTTPException(404, "Release not found")
    # A failed install can be retried from the phone; other final states stay final.
    if release.status not in (*OPEN_STATUSES, "failed"):
        raise HTTPException(409, f"Release is already {release.status}")
    release.status = status
    release.error_code = error_code if status == "failed" else None
    release.error = error[:1000] if error and status == "failed" else None
    release.updated_at = now()
    db.commit()
    if status in ("installed", "rejected"):
        apk_path(release).unlink(missing_ok=True)
    return release
