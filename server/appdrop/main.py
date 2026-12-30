from contextlib import asynccontextmanager
from pathlib import Path
from typing import Annotated

import segno
from fastapi import Depends, FastAPI, Form, HTTPException, Request, Response, UploadFile
from fastapi.responses import FileResponse, HTMLResponse
from fastapi.staticfiles import StaticFiles
from fastapi.templating import Jinja2Templates
from pydantic import BaseModel, Field
from sqlalchemy import delete, select, update
from sqlalchemy.orm import joinedload

from . import apk, connect, demo, icon, push, relay, releases
from .config import settings
from .db import OPEN_STATUSES, Agent, Device, PairingCode, Release, UploadTicket, now
from .guard import UploadGuard
from .mcp_server import mcp, mcp_app
from .security import CurrentAgent, CurrentDevice, Db, hash_token, new_token, require_admin

HERE = Path(__file__).parent
templates = Jinja2Templates(HERE / "templates")
RELEASE_URL = "https://github.com/rignaneseleo/appdrop/releases/latest/download/appdrop.apk"


@asynccontextmanager
async def lifespan(_: FastAPI):
    async with mcp.session_manager.run():
        yield


app = FastAPI(title="AppDrop", lifespan=lifespan, docs_url=None, redoc_url=None, openapi_url=None)
app.add_middleware(UploadGuard)


@app.middleware("http")
async def headers(request: Request, call_next):
    response = await call_next(request)
    response.headers["X-Content-Type-Options"] = "nosniff"
    response.headers["Referrer-Policy"] = "no-referrer"
    response.headers["X-Frame-Options"] = "DENY"
    return response


# --- pages -----------------------------------------------------------------


@app.get("/", response_class=HTMLResponse)
def admin_page(request: Request):
    return templates.TemplateResponse(request, "admin.html", {"public_url": settings.public_url})


@app.get("/pair", response_class=HTMLResponse)
def pair_page(request: Request):
    return templates.TemplateResponse(
        request, "pair.html", {"public_url": settings.public_url, "has_app": _app_file().exists(), "release_url": RELEASE_URL}
    )


@app.get("/privacy", response_class=HTMLResponse)
def privacy_page(request: Request):
    """The policy of the published app and its relay, so other servers do not have it."""
    if not settings.serve_relay:
        raise HTTPException(404)
    return templates.TemplateResponse(request, "privacy.html", {"host": request.url.hostname})


def _app_file() -> Path:
    return settings.data_dir / "appdrop.apk"


@app.get("/app.apk")
def download_app():
    if not _app_file().exists():
        raise HTTPException(404, "The AppDrop app has not been uploaded to this server yet")
    return FileResponse(_app_file(), media_type=apk.MIME, filename="appdrop.apk")


@app.get("/healthz")
def health(db: Db):
    db.execute(select(1))
    return {"ok": True}


# --- admin -----------------------------------------------------------------

admin = [Depends(require_admin)]


class NewAgent(BaseModel):
    name: str = Field(min_length=1, max_length=60)


@app.get("/api/admin/state", dependencies=admin)
def admin_state(db: Db):
    device = releases.active_device(db)
    agents = db.scalars(select(Agent).where(Agent.revoked_at.is_(None)).order_by(Agent.id))
    return {
        "device": device
        and {"id": device.id, "name": device.name, "sdk": device.sdk, "last_seen_at": device.last_seen_at},
        "agents": [{"id": a.id, "name": a.name, "last_used_at": a.last_used_at} for a in agents],
        "push": push.phone_config() is not None,
        "has_app": _app_file().exists(),
    }


@app.post("/api/admin/agents", dependencies=admin)
def create_agent(body: NewAgent, db: Db):
    token = new_token("agent")
    agent = Agent(name=body.name.strip(), token_hash=hash_token(token))
    db.add(agent)
    db.commit()
    return {"id": agent.id, "name": agent.name, "token": token}


def _revoke_agent(db: Db, agent_id: int) -> None:
    db.execute(update(Agent).where(Agent.id == agent_id, Agent.revoked_at.is_(None)).values(revoked_at=now()))
    waiting = list(db.scalars(select(Release).where(Release.agent_id == agent_id, Release.status == "pending")))
    for release in waiting:
        release.status = "rejected"
    db.commit()
    for release in waiting:
        releases.apk_path(release).unlink(missing_ok=True)


@app.delete("/api/admin/agents/{agent_id}", dependencies=admin, status_code=204)
def admin_revoke_agent(agent_id: int, db: Db):
    _revoke_agent(db, agent_id)


@app.post("/api/admin/pairing", dependencies=admin)
def start_pairing(db: Db):
    code = connect.new_pairing_code(db, minutes=15)
    # The code sits in the fragment, so it never reaches proxy or access logs.
    url = f"{settings.public_url}/pair#{code}"
    return {"url": url, "qr_svg": segno.make(url, error="m").svg_inline(scale=5, border=2), "minutes": 15}


class PhoneCode(BaseModel):
    code: str = Field(max_length=20)


@app.post("/api/admin/connect", dependencies=admin)
def connect_phone(body: PhoneCode, db: Db):
    return {"phone": connect.offer(db, body.code)}


@app.post("/api/admin/app", dependencies=admin, status_code=204)
def upload_app(apk_file: Annotated[UploadFile, Form(alias="apk")]):
    settings.data_dir.mkdir(parents=True, exist_ok=True)
    tmp = settings.data_dir / "appdrop.apk.part"
    try:
        with tmp.open("wb") as out:
            while chunk := apk_file.file.read(1024 * 1024):
                out.write(chunk)
        try:
            apk.inspect(tmp)
        except apk.InvalidApk as e:
            raise HTTPException(422, str(e)) from e
        tmp.rename(_app_file())
    finally:
        tmp.unlink(missing_ok=True)


# --- agents ----------------------------------------------------------------


@app.post("/api/releases", status_code=201)
def upload_release(
    db: Db,
    agent: CurrentAgent,
    apk_file: Annotated[UploadFile, Form(alias="apk")],
    note: Annotated[str, Form()] = "",
    wait: Annotated[int, Form(ge=0, le=55)] = 0,
):
    release = releases.create(db, agent, apk_file.file, note)
    if wait:
        db.close()
        release = releases.wait_until_final(agent.id, release.id, wait)
    return releases.for_agent(release)


@app.post("/api/upload/{ticket}", status_code=201)
def upload_with_ticket(ticket: str, db: Db, apk_file: Annotated[UploadFile, Form(alias="apk")]):
    row = db.scalar(
        delete(UploadTicket)
        .where(UploadTicket.ticket_hash == hash_token(ticket), UploadTicket.expires_at > now())
        .returning(UploadTicket)
    )
    agent = row and db.scalar(select(Agent).where(Agent.id == row.agent_id, Agent.revoked_at.is_(None)))
    db.commit()
    if not agent:
        raise HTTPException(410, "Upload link expired or already used. Call deploy_apk again.")
    return releases.for_agent(releases.create(db, agent, apk_file.file, row.note))


@app.get("/api/releases/{release_id}")
def release_status(release_id: int, agent: CurrentAgent, db: Db, wait: int = 0):
    db.close()
    return releases.for_agent(releases.wait_until_final(agent.id, release_id, wait))


# --- phone -----------------------------------------------------------------


class PairRequest(BaseModel):
    code: str
    name: str = Field(max_length=100)
    sdk: int


class SyncRequest(BaseModel):
    fcm_token: str | None = Field(None, max_length=4096)


@app.post("/api/pair")
def pair(body: PairRequest, db: Db):
    used = db.execute(
        delete(PairingCode)
        .where(PairingCode.code_hash == hash_token(body.code), PairingCode.expires_at > now())
        .returning(PairingCode.code_hash)
    ).first()
    if not used:
        raise HTTPException(410, "This pairing link expired or was already used. Create a new one.")
    token = new_token("device")
    # One phone in this version: pairing a new one replaces the old one.
    db.execute(update(Device).where(Device.revoked_at.is_(None)).values(revoked_at=now()))
    db.add(Device(name=body.name, sdk=body.sdk, token_hash=hash_token(token)))
    db.commit()
    return {"token": token, "firebase": push.phone_config()}


@app.post("/api/device/sync")
def sync(body: SyncRequest, device: CurrentDevice, db: Db):
    if body.fcm_token and body.fcm_token != device.fcm_token:
        device.fcm_token = body.fcm_token
        db.commit()
    load = joinedload(Release.agent)
    waiting = list(
        db.scalars(select(Release).options(load).where(Release.status.in_(OPEN_STATUSES)).order_by(Release.id.desc()))
    )
    history = db.scalars(
        select(Release)
        .options(load)
        .where(Release.status.not_in((*OPEN_STATUSES, "superseded")))
        .order_by(Release.updated_at.desc())
        .limit(30)
    )
    agents = db.scalars(select(Agent).where(Agent.revoked_at.is_(None)).order_by(Agent.id))
    return {
        "releases": [releases.public(r, device.sdk) for r in [*waiting, *history]],
        "agents": [
            {"id": a.id, "name": a.name, "last_used_at": a.last_used_at and a.last_used_at.isoformat()} for a in agents
        ],
        "firebase": push.phone_config(),
    }


@app.get("/api/device/history")
def history(device: CurrentDevice, db: Db):
    """The latest builds with every outcome, also the ones that a newer build replaced."""
    rows = db.scalars(
        select(Release).options(joinedload(Release.agent)).order_by(Release.updated_at.desc(), Release.id.desc()).limit(100)
    )
    return {"releases": [releases.public(r, device.sdk) for r in rows]}


@app.get("/api/device/releases/{release_id}/apk")
def download_release(release_id: int, _: CurrentDevice, db: Db):
    release = db.get(Release, release_id)
    if not release or not releases.apk_path(release).exists():
        raise HTTPException(404, "This APK is no longer on the server")
    return FileResponse(releases.apk_path(release), media_type=apk.MIME)


@app.get("/api/device/releases/{release_id}/icon")
def release_icon(release_id: int, _: CurrentDevice, db: Db):
    """A small APK that holds only the app's icon, see icon.py."""
    release = db.get(Release, release_id)
    path = release and releases.apk_path(release)
    db.close()
    content = icon.pack(path) if path and path.exists() else None
    if not content:
        raise HTTPException(404, "There is no icon for this build")
    return Response(content, media_type=apk.MIME)


@app.post("/api/device/releases/{release_id}/status", status_code=204)
def report_status(release_id: int, body: releases.StatusReport, _: CurrentDevice, db: Db):
    releases.report(db, release_id, body.status, body.error_code, body.error)


@app.delete("/api/device/agents/{agent_id}", status_code=204)
def device_revoke_agent(agent_id: int, _: CurrentDevice, db: Db):
    _revoke_agent(db, agent_id)


@app.post("/api/device/unpair", status_code=204)
def unpair(device: CurrentDevice, db: Db):
    device.revoked_at = now()
    db.commit()


if settings.serve_relay:
    app.include_router(relay.router)
    app.include_router(demo.router)

app.mount("/static", StaticFiles(directory=HERE / "static"))
app.mount("/mcp", mcp_app)
