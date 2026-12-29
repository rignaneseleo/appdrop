"""Introduce this server to the phone that shows a short code."""

from datetime import timedelta

import requests
from fastapi import HTTPException
from sqlalchemy import delete
from sqlalchemy.orm import Session

from .config import settings
from .db import PairingCode, now
from .security import hash_token, new_token


def new_pairing_code(db: Session, minutes: int) -> str:
    code = new_token("pair")
    db.execute(delete(PairingCode))
    db.add(PairingCode(code_hash=hash_token(code), expires_at=now() + timedelta(minutes=minutes)))
    db.commit()
    return code


def offer(db: Session, phone_code: str) -> str:
    """Returns the phone's name. The user still has to tap Connect on it."""
    if not settings.relay_url:
        raise HTTPException(409, "This server has no relay. Pair the phone with the QR code on the server page.")
    phone_code = "".join(c for c in phone_code if c.isalnum())
    if len(phone_code) != 8:
        raise HTTPException(422, "The code on the phone has 8 characters, like K7PM-42MX.")
    body = {"server": settings.public_url, "code": new_pairing_code(db, minutes=60)}
    try:
        r = requests.post(f"{settings.relay_url}/relay/codes/{phone_code}/offer", json=body, timeout=15)
    except requests.RequestException as e:
        raise HTTPException(502, f"Cannot reach the relay at {settings.relay_url}") from e
    if not r.ok:
        try:
            detail = str(r.json()["detail"])
        except (ValueError, KeyError, TypeError):
            detail = f"The relay answered {r.status_code}"
        raise HTTPException(r.status_code if r.status_code < 500 else 502, detail)
    return r.json()["phone"]
