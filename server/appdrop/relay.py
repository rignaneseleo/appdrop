"""Optional relay, so that people who host their own server need no Firebase project.

It does two things for phones that use the published app:
- introduces a phone to a server through a short code shown on the phone;
- wakes a phone through this relay's Firebase project.

It never sees apps, agent tokens or device tokens. Codes live in memory: run one instance.
"""

import hmac
import secrets
import threading
import time
from collections import defaultdict, deque
from dataclasses import dataclass, field
from typing import Annotated
from urllib.parse import urlsplit

from fastapi import APIRouter, Header, HTTPException, Request
from pydantic import BaseModel, Field, field_validator

from . import push
from .config import settings

ALPHABET = "23456789ABCDEFGHJKMNPQRSTUVWXYZ"  # no 0, O, 1, I or L
LIFETIME = 60 * 60  # building the server for the first time takes a while
MAX_CODES = 20_000


@dataclass
class Waiting:
    name: str
    fcm_token: str | None
    secret: str = field(default_factory=lambda: secrets.token_urlsafe(32))
    expires: float = field(default_factory=lambda: time.monotonic() + LIFETIME)
    offer: dict | None = None


_codes: dict[str, Waiting] = {}
_hits: dict[tuple[str, str], deque[float]] = defaultdict(deque)
_lock = threading.Lock()


def reset() -> None:
    with _lock:
        _codes.clear()
        _hits.clear()


def _limit(request: Request, action: str, per_minute: int) -> None:
    key, cutoff = (action, request.client.host if request.client else ""), time.monotonic() - 60
    with _lock:
        if len(_hits) > 50_000:
            for old in [k for k, v in _hits.items() if not v or v[-1] < cutoff]:
                del _hits[old]
        hits = _hits[key]
        while hits and hits[0] < cutoff:
            hits.popleft()
        if len(hits) >= per_minute:
            raise HTTPException(429, "Too many requests. Wait a minute and try again.")
        hits.append(time.monotonic())


def normalize(code: str) -> str:
    return "".join(c for c in code.upper() if c.isalnum())


def _find(code: str) -> Waiting:
    waiting = _codes.get(normalize(code))
    if not waiting or waiting.expires < time.monotonic():
        raise HTTPException(404, "No phone is showing this code. Check it on the phone: it changes every hour.")
    return waiting


class NewCode(BaseModel):
    name: str = Field(max_length=100)
    fcm_token: str | None = Field(None, max_length=4096)


class Offer(BaseModel):
    server: str = Field(max_length=300)
    code: str = Field(min_length=1, max_length=200)

    @field_validator("server")
    @classmethod
    def plain_https(cls, value: str) -> str:
        url = urlsplit(value)
        if url.scheme != "https" or not url.hostname or url.username or url.query or url.fragment:
            raise ValueError("must be a plain https:// address")
        return value


class Wake(BaseModel):
    fcm_token: str = Field(min_length=1, max_length=4096)


router = APIRouter(prefix="/relay")


@router.get("/config")
def config():
    return {"firebase": settings.firebase_client}


@router.post("/codes", status_code=201)
def new_code(body: NewCode, request: Request):
    _limit(request, "new", 20)
    with _lock:
        now = time.monotonic()
        for old in [k for k, v in _codes.items() if v.expires < now]:
            del _codes[old]
        if len(_codes) >= MAX_CODES:
            raise HTTPException(503, "The relay is busy. Try again in a few minutes.")
        while (code := "".join(secrets.choice(ALPHABET) for _ in range(8))) in _codes:
            pass
        waiting = _codes[code] = Waiting(body.name, body.fcm_token)
    return {"code": f"{code[:4]}-{code[4:]}", "secret": waiting.secret, "expires_in": LIFETIME}


@router.get("/codes/{code}")
def poll(code: str, authorization: Annotated[str, Header()] = ""):
    """The phone asks whether a server answered its code."""
    waiting = _find(code)
    if not hmac.compare_digest(authorization.encode(), f"Bearer {waiting.secret}".encode()):
        raise HTTPException(401, "Wrong secret for this code")
    return {"offer": waiting.offer}


@router.post("/codes/{code}/offer")
def offer(code: str, body: Offer, request: Request):
    """A server says: I am the one this phone waits for. The phone still asks its user."""
    _limit(request, "offer", 10)
    with _lock:
        waiting = _find(code)
        # The same server may retry, for example after its first link expired.
        if waiting.offer and waiting.offer["server"] != body.server:
            raise HTTPException(409, "Another server already used this code. Get a new code on the phone.")
        waiting.offer = body.model_dump()
    if waiting.fcm_token:
        push.send(waiting.fcm_token, {"type": "offer"})
    return {"phone": waiting.name}


@router.post("/wake", status_code=204)
def wake(body: Wake, request: Request):
    _limit(request, "wake", 60)
    result = push.send(body.fcm_token, {"type": "sync"})
    if result == "gone":
        raise HTTPException(410, "This phone is no longer registered")
    if result == "failed":
        raise HTTPException(502, "Could not reach the phone")
