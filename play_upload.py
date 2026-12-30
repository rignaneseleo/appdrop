# /// script
# requires-python = ">=3.11"
# dependencies = ["google-auth>=2.63,<3", "requests>=2.34,<3"]
# ///
"""Uploads to Google Play. See release.sh.

uv run --script play_upload.py release BUNDLE TRACK draft|completed NOTES   TRACK is internal or production
uv run --script play_upload.py listing                                      the texts and pictures in store/
"""

import json
import os
import sys
from pathlib import Path

from google.auth.transport.requests import AuthorizedSession
from google.oauth2 import service_account

PACKAGE = "com.leorigna.appdrop"
HOST = "https://androidpublisher.googleapis.com"
API = f"/androidpublisher/v3/applications/{PACKAGE}/edits"
LANGUAGE = "en-US"
STORE = Path(__file__).parent / "store"


class Edit:
    """Changes to the app on Google Play. Nothing happens there until commit()."""

    def __init__(self) -> None:
        credentials = service_account.Credentials.from_service_account_info(
            json.loads(os.environ["PLAY_CONSOLE_SERVICE_ACCOUNT"]),
            scopes=["https://www.googleapis.com/auth/androidpublisher"],
        )
        self.session = AuthorizedSession(credentials)
        self.path = API
        self.path = f"{API}/{self.call('POST', '', json={})['id']}"

    def call(self, method: str, path: str, prefix: str = "", **kwargs) -> dict:
        r = self.session.request(method, HOST + prefix + self.path + path, timeout=600, **kwargs)
        if not r.ok:
            sys.exit(f"Google Play refused {method} {path or 'a new edit'}: {r.status_code} {r.text}")
        return r.json() if r.content else {}

    def upload(self, path: str, file: Path, kind: str) -> dict:
        with file.open("rb") as data:
            return self.call("POST", f"{path}?uploadType=media", "/upload", data=data, headers={"Content-Type": kind})

    def commit(self, send: bool = False) -> None:
        """Without send, the changes wait in Play Console until someone sends them for review there."""
        hold = "" if send else "&changesNotSentForReview=true"
        self.call("POST", f":commit?changesInReviewBehavior=ERROR_IF_IN_REVIEW{hold}")


def release(bundle: str, track: str, status: str, notes: str) -> None:
    if track not in ("internal", "production"):
        sys.exit("The track is internal or production.")
    if status not in ("draft", "completed"):
        sys.exit("The status is draft or completed.")
    if len(notes) > 500:
        sys.exit("Google Play takes at most 500 characters of release notes.")
    edit = Edit()
    code = edit.upload("/bundles", Path(bundle), "application/octet-stream")["versionCode"]
    new = {
        "versionCodes": [str(code)],
        "status": status,
        "releaseNotes": [{"language": LANGUAGE, "text": notes}],
    }
    edit.call("PUT", f"/tracks/{track}", json={"track": track, "releases": [new]})
    edit.commit(send=status == "completed")
    print(f"Google Play has version code {code} as {status} in {track}.")


def listing() -> None:
    edit = Edit()
    texts = json.loads((STORE / "listing.json").read_text())
    edit.call("PUT", f"/listings/{LANGUAGE}", json={"language": LANGUAGE, **texts})
    pictures = {
        "icon": [STORE / "icon.png"],
        "featureGraphic": [STORE / "feature.png"],
        "phoneScreenshots": sorted((STORE / "screenshots").glob("*.png")),
    }
    for kind, files in pictures.items():
        edit.call("DELETE", f"/listings/{LANGUAGE}/{kind}")
        for file in files:
            edit.upload(f"/listings/{LANGUAGE}/{kind}", file, "image/png")
    edit.commit()
    print("Google Play has the listing.")


if __name__ == "__main__":
    {"release": release, "listing": listing}[sys.argv[1]](*sys.argv[2:])
