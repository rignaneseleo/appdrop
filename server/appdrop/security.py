import hashlib
import hmac
import secrets
from collections.abc import Iterator
from datetime import timedelta
from typing import Annotated

from fastapi import Depends, Header, HTTPException
from sqlalchemy import select
from sqlalchemy.orm import Session

from .config import settings
from .db import Agent, Device, SessionLocal, now


def hash_token(token: str) -> str:
    # Tokens are 256-bit random values, so a plain hash is enough.
    return hashlib.sha256(token.encode()).hexdigest()


def new_token(prefix: str) -> str:
    return f"{prefix}_{secrets.token_urlsafe(32)}"


def get_db() -> Iterator[Session]:
    with SessionLocal() as db:
        yield db


Db = Annotated[Session, Depends(get_db)]
Authorization = Annotated[str | None, Header()]


def _bearer(authorization: str | None) -> str:
    scheme, _, token = (authorization or "").partition(" ")
    if scheme.lower() != "bearer" or not token:
        raise HTTPException(401, "Missing bearer token", {"WWW-Authenticate": "Bearer"})
    return token.strip()


def find_agent(db: Session, authorization: str | None) -> Agent:
    agent = db.scalar(
        select(Agent).where(Agent.token_hash == hash_token(_bearer(authorization)), Agent.revoked_at.is_(None))
    )
    if not agent:
        raise HTTPException(401, "Unknown or revoked agent token", {"WWW-Authenticate": "Bearer"})
    agent.last_used_at = now()
    db.commit()
    return agent


def current_agent(db: Db, authorization: Authorization = None) -> Agent:
    return find_agent(db, authorization)


def current_device(db: Db, authorization: Authorization = None) -> Device:
    device = db.scalar(
        select(Device).where(Device.token_hash == hash_token(_bearer(authorization)), Device.revoked_at.is_(None))
    )
    if not device:
        raise HTTPException(401, "This phone is no longer paired", {"WWW-Authenticate": "Bearer"})
    if not device.last_seen_at or now() - device.last_seen_at > timedelta(seconds=30):
        device.last_seen_at = now()
        db.commit()
    return device


def require_admin(authorization: Authorization = None) -> None:
    if not hmac.compare_digest(_bearer(authorization).encode(), settings.admin_token.encode()):
        raise HTTPException(401, "Wrong admin token")


CurrentAgent = Annotated[Agent, Depends(current_agent)]
CurrentDevice = Annotated[Device, Depends(current_device)]
