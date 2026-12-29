"""MCP tools for agents. The APK itself travels over plain HTTP with curl, not through the model."""

from datetime import timedelta
from functools import partial
from typing import Annotated

import anyio.to_thread
from fastapi import HTTPException
from mcp.server import MCPServer
from mcp.server.mcpserver import Context
from mcp.server.mcpserver.exceptions import ToolError
from mcp.server.transport_security import TransportSecuritySettings
from pydantic import Field
from sqlalchemy import delete, select
from starlette.responses import JSONResponse

from . import releases
from .config import settings
from .db import Release, SessionLocal, UploadTicket, now
from .security import find_agent, hash_token, new_token

mcp = MCPServer(
    "appdrop",
    instructions=(
        "Installs Android apps on the user's phone. After building an APK the user wants to try, call deploy_apk, "
        "run the returned command, then call get_deploy_status. Always sign builds of one app with the same key "
        "and never lower versionCode."
    ),
)


def _agent(ctx: Context):
    with SessionLocal() as db:
        return find_agent(db, (ctx.headers or {}).get("authorization"))


async def _run(fn, *args):
    try:
        return await anyio.to_thread.run_sync(partial(fn, *args))
    except HTTPException as e:
        raise ToolError(e.detail) from e


@mcp.tool()
async def deploy_apk(
    ctx: Context,
    note: Annotated[str, Field(description="One line on what changed. The user reads it on the phone.")] = "",
) -> dict:
    """Send an APK to the user's phone for install or update. Returns a curl command to run where the APK is."""

    def work() -> dict:
        agent = _agent(ctx)
        server = settings.url_for((ctx.headers or {}).get("host"))
        ticket = new_token("up")
        with SessionLocal() as db:
            db.execute(delete(UploadTicket).where(UploadTicket.expires_at < now()))
            db.add(
                UploadTicket(
                    ticket_hash=hash_token(ticket),
                    agent_id=agent.id,
                    note=note,
                    expires_at=now() + timedelta(minutes=15),
                )
            )
            db.commit()
        return {
            "command": f"curl -sS -F apk=@PATH_TO_APK {server}/api/upload/{ticket}",
            "next": "Replace PATH_TO_APK and run it within 15 minutes. It works once and prints the release id. "
            "Then call get_deploy_status with that id.",
        }

    return await _run(work)


@mcp.tool()
async def get_deploy_status(
    ctx: Context,
    release_id: int,
    wait_seconds: Annotated[int, Field(ge=0, le=55, description="Wait up to this long for the user's answer.")] = 45,
) -> dict:
    """Check whether the user approved the app and whether it was installed."""

    def work() -> dict:
        return releases.for_agent(releases.wait_until_final(_agent(ctx).id, release_id, wait_seconds))

    return await _run(work)


@mcp.tool()
async def list_deploys(ctx: Context, package_name: str | None = None) -> list[dict]:
    """List your last 20 deploys. Useful to find the last installed versionCode of an app."""

    def work() -> list[dict]:
        agent = _agent(ctx)
        query = select(Release).where(Release.agent_id == agent.id).order_by(Release.id.desc()).limit(20)
        if package_name:
            query = query.where(Release.package_name == package_name)
        with SessionLocal() as db:
            return [releases.for_agent(r) for r in db.scalars(query)]

    return await _run(work)


class RequireAgent:
    """Reject MCP traffic without a valid agent token before it reaches the protocol layer."""

    def __init__(self, app):
        self.app = app

    async def __call__(self, scope, receive, send):
        if scope["type"] == "http":
            header = dict(scope["headers"]).get(b"authorization", b"").decode("latin-1")

            def check() -> None:
                with SessionLocal() as db:
                    find_agent(db, header)

            try:
                await anyio.to_thread.run_sync(check)
            except HTTPException as e:
                await JSONResponse({"error": e.detail}, e.status_code, headers=e.headers)(scope, receive, send)
                return
        await self.app(scope, receive, send)


# Every request needs a bearer token, which a DNS-rebinding page cannot have.
mcp_app = RequireAgent(
    mcp.streamable_http_app(
        streamable_http_path="/",
        stateless_http=True,
        json_response=True,
        transport_security=TransportSecuritySettings(enable_dns_rebinding_protection=False),
    )
)
