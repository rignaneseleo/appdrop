"""A demo inside the relay, so that people can try the published app before they set up a server.

To the phone it is a server at /demo that has one test app waiting. Every phone gets its own copy. Nothing goes to
the database: a phone that asks again after a restart starts over.
"""

import hashlib
import threading
from dataclasses import dataclass, field
from datetime import datetime
from functools import cache
from pathlib import Path
from typing import Annotated

from fastapi import APIRouter, Header, HTTPException, Request, Response
from fastapi.responses import FileResponse
from pydantic import BaseModel, Field

from . import apk, icon, relay
from .db import now
from .releases import StatusReport
from .security import hash_token, new_token

APK = Path(__file__).parent / "demo.apk"
RELEASE_ID = AGENT_ID = 1
MAX_PHONES = 10_000


@dataclass
class DemoPhone:
    status: str = "pending"
    error_code: str | None = None
    error: str | None = None
    revoked: bool = False
    created_at: datetime = field(default_factory=now)
    updated_at: datetime = field(default_factory=now)


_phones: dict[str, DemoPhone] = {}
_lock = threading.Lock()


def _phone(authorization: str) -> DemoPhone:
    token = authorization.removeprefix("Bearer ")
    if not token.startswith("device_"):
        raise HTTPException(401, "This phone is not in the demo")
    key = hash_token(token)
    with _lock:
        if key not in _phones:
            while len(_phones) >= MAX_PHONES:
                del _phones[next(iter(_phones))]
            _phones[key] = DemoPhone()
        return _phones[key]


@cache
def _app() -> dict:
    content = APK.read_bytes()
    return vars(apk.inspect(APK)) | {"sha256": hashlib.sha256(content).hexdigest(), "size": len(content)}


def _state(phone: DemoPhone) -> dict:
    agent = {"id": AGENT_ID, "name": "Demo agent"}
    release = _app() | {
        "id": RELEASE_ID,
        "agent": agent,
        "has_apk": True,
        "note": "This is a demo with a small test app. To connect your own agent, unpair in the settings.",
        "status": phone.status,
        "error_code": phone.error_code,
        "error": phone.error,
        "created_at": phone.created_at.isoformat(),
        "updated_at": phone.updated_at.isoformat(),
    }
    return {
        "releases": [release],
        "agents": [] if phone.revoked else [agent | {"last_used_at": None}],
        "firebase": None,
    }


class DemoPair(BaseModel):
    name: str = Field(max_length=100)


router = APIRouter(prefix="/demo/api")
Auth = Annotated[str, Header()]


@router.post("/pair")
def pair(body: DemoPair, request: Request):
    relay.limit(request, "demo", 20)
    return {"token": new_token("device"), "firebase": None}


@router.post("/device/sync")
def sync(authorization: Auth = ""):
    return _state(_phone(authorization))


@router.get("/device/history")
def history(authorization: Auth = ""):
    return {"releases": _state(_phone(authorization))["releases"]}


@router.get("/device/releases/1/apk")
def download(authorization: Auth = ""):
    _phone(authorization)
    return FileResponse(APK, media_type=apk.MIME)


@router.get("/device/releases/1/icon")
def app_icon(authorization: Auth = ""):
    _phone(authorization)
    return Response(icon.pack(APK), media_type=apk.MIME)


@router.post("/device/releases/1/status", status_code=204)
def report(body: StatusReport, authorization: Auth = ""):
    phone = _phone(authorization)
    phone.status = body.status
    phone.error_code = body.error_code if body.status == "failed" else None
    phone.error = (body.error or "")[:1000] if body.status == "failed" else None
    phone.updated_at = now()


@router.delete("/device/agents/1", status_code=204)
def revoke(authorization: Auth = ""):
    phone = _phone(authorization)
    phone.revoked = True
    if phone.status == "pending":
        phone.status = "rejected"


@router.post("/device/unpair", status_code=204)
def unpair(authorization: Auth = ""):
    with _lock:
        _phones.pop(hash_token(authorization.removeprefix("Bearer ")), None)
