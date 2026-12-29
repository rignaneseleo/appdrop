"""Turn away unwanted uploads before their body is written to disk.

FastAPI reads a whole form before it checks the token, so without this anyone could fill the disk.
"""

import anyio.to_thread
from fastapi import HTTPException
from sqlalchemy import select
from starlette.datastructures import Headers
from starlette.responses import JSONResponse

from .config import settings
from .db import SessionLocal, UploadTicket, now
from .security import find_agent, hash_token, require_admin

MB = 1024 * 1024
TICKET_PATH = "/api/upload/"


def _is_upload(path: str) -> bool:
    return path in ("/api/releases", "/api/admin/app") or path.startswith(TICKET_PATH)


def _check(path: str, authorization: str | None) -> None:
    if path == "/api/admin/app":
        return require_admin(authorization)
    with SessionLocal() as db:
        if path == "/api/releases":
            find_agent(db, authorization)
            return
        ticket = hash_token(path.removeprefix(TICKET_PATH))
        if not db.scalar(
            select(UploadTicket.agent_id).where(UploadTicket.ticket_hash == ticket, UploadTicket.expires_at > now())
        ):
            raise HTTPException(410, "Upload link expired or already used. Call deploy_apk again.")


class UploadGuard:
    def __init__(self, app):
        self.app = app

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http" or scope["method"] != "POST":
            return await self.app(scope, receive, send)
        headers, path = Headers(scope=scope), scope["path"]
        limit = MB
        try:
            if _is_upload(path):
                await anyio.to_thread.run_sync(_check, path, headers.get("authorization"))
                limit += settings.max_apk_bytes  # the extra megabyte is for the other form fields
            if "transfer-encoding" in headers:
                raise HTTPException(411, "Send a Content-Length header")
            if int(headers.get("content-length", 0)) > limit:
                raise HTTPException(413, f"The request is larger than {limit // MB} MB")
        except HTTPException as e:
            return await JSONResponse({"detail": e.detail}, e.status_code, headers=e.headers)(scope, receive, send)
        await self.app(scope, receive, send)
