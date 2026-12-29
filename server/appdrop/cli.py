"""Setup without the web page. install.sh runs these inside the container.

python -m appdrop.cli agent NAME      create an agent and print its token
python -m appdrop.cli connect CODE    ask the phone that shows CODE to connect, and wait for it
python -m appdrop.cli demo NAME       send a small test app as that agent, and wait for it
"""

import argparse
import sys
import time
from pathlib import Path

from fastapi import HTTPException
from sqlalchemy import select

from . import connect, releases
from .db import Agent, Device, SessionLocal, now
from .security import hash_token, new_token

DEMO = Path(__file__).parent / "demo.apk"


def agent(name: str) -> None:
    token = new_token("agent")
    with SessionLocal() as db:
        # Running setup again replaces the token, so there is one agent per name.
        for old in db.scalars(select(Agent).where(Agent.name == name, Agent.revoked_at.is_(None))):
            old.revoked_at = now()
        db.add(Agent(name=name, token_hash=hash_token(token)))
        db.commit()
    print(token)


def connect_phone(code: str, minutes: int) -> None:
    with SessionLocal() as db:
        started = now()
        phone = connect.offer(db, code)
    print(f"Asked {phone} to connect. Tap Connect on the phone.", flush=True)
    deadline = time.monotonic() + minutes * 60
    while time.monotonic() < deadline:
        with SessionLocal() as db:
            device = db.scalar(select(Device).where(Device.revoked_at.is_(None), Device.created_at >= started))
        if device:
            print(f"Connected: {device.name}")
            return
        time.sleep(2)
    raise HTTPException(408, "Nobody tapped Connect. Open AppDrop on the phone: the request may still be there.")


def demo(name: str, minutes: int) -> None:
    with SessionLocal() as db, DEMO.open("rb") as file:
        sender = db.scalar(select(Agent).where(Agent.name == name, Agent.revoked_at.is_(None)))
        if not sender:
            raise HTTPException(404, f"No agent is called {name}")
        sent = releases.create(db, sender, file, "A small test app. You can uninstall it.")
    print("Sent a test app. Approve it on the phone.", flush=True)
    deadline = time.monotonic() + minutes * 60
    while time.monotonic() < deadline:
        release = releases.wait_until_final(sender.id, sent.id, 55)
        if release.status in releases.FINAL_STATUSES:
            print(f"Test app: {release.status}. {releases.for_agent(release)['hint']}")
            return
    print("Test app: still waiting on the phone.")


def main() -> None:
    parser = argparse.ArgumentParser(prog="appdrop", description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("agent").add_argument("name")
    for command, value in (("connect", "code"), ("demo", "name")):
        sub = commands.add_parser(command)
        sub.add_argument(value)
        sub.add_argument("--minutes", type=int, default=8, help="how long to wait for the phone")
    args = parser.parse_args()
    try:
        if args.command == "agent":
            agent(args.name)
        elif args.command == "connect":
            connect_phone(args.code, args.minutes)
        else:
            demo(args.name, args.minutes)
    except HTTPException as e:
        sys.exit(e.detail)


if __name__ == "__main__":
    main()
