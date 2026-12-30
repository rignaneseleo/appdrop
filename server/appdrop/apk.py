"""Read what the phone shows on the consent screen from an APK.

This extracts data and does not verify the signature: Android does that at install
time, and the phone re-checks these values against the downloaded file.
"""

import hashlib
import re
import zipfile
from dataclasses import dataclass
from pathlib import Path

from pyaxmlparser.core import APK

MIME = "application/vnd.android.package-archive"
MAX_TABLE_BYTES = 64 * 1024 * 1024


class InvalidApk(ValueError):
    pass


@dataclass
class ApkInfo:
    package_name: str
    label: str
    version_name: str
    version_code: int
    min_sdk: int
    target_sdk: int
    permissions: list[str]
    cert_sha256: str


def _permissions(apk: APK) -> set[str]:
    # pyaxmlparser only reads the first tag, Android treats all three the same.
    tags = ("uses-permission", "uses-permission-sdk-23", "uses-permission-sdk-m")
    names = {n for tag in tags for n in apk.get_all_attribute_value(tag, "name")}
    return {n for n in names if n}


def inspect(path: Path) -> ApkInfo:
    try:
        with zipfile.ZipFile(path) as z:
            for name in ("AndroidManifest.xml", "resources.arsc"):
                if name in z.namelist() and z.getinfo(name).file_size > MAX_TABLE_BYTES:
                    raise InvalidApk(f"{name} is too large")
    except zipfile.BadZipFile:
        raise InvalidApk("The file is not an APK. Upload an .apk, not an .aab or a zip.") from None

    try:
        apk = APK(str(path))
    except Exception as e:
        raise InvalidApk(f"Could not read the APK: {e}") from e
    if not apk.valid_apk or not apk.package:
        raise InvalidApk("No valid AndroidManifest.xml. An .aab must be converted to an .apk first.")
    if not re.fullmatch(r"[A-Za-z][\w]*(\.[A-Za-z][\w]*)+", apk.package):
        raise InvalidApk("Invalid package name")

    try:
        certs = apk.get_certificates_der_v3() or apk.get_certificates_der_v2()
        if not certs:
            certs = [c.dump() for c in apk.get_certificates_v1()]
    except Exception as e:
        raise InvalidApk(f"Could not read the APK signature: {e}") from e
    if not certs:
        raise InvalidApk("The APK is not signed. Sign it with apksigner, or build a debug APK.")

    try:
        label = apk.get_app_name()
    except Exception:  # odd resource tables should not block a deploy
        label = ""
    min_sdk = int(apk.get_min_sdk_version() or 1)
    return ApkInfo(
        package_name=apk.package,
        label=(label or apk.package)[:100],
        version_name=str(apk.version_name or "")[:100],
        version_code=int(apk.version_code or 0),
        min_sdk=min_sdk,
        target_sdk=int(apk.get_target_sdk_version() or min_sdk),
        permissions=sorted(_permissions(apk)),
        cert_sha256=hashlib.sha256(certs[0]).hexdigest(),
    )
