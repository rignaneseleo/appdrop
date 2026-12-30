"""Cuts an APK down to what the phone needs to draw the app's icon before it has the app.

Icons can be vectors made of layers, which only Android draws right. So the phone gets a tiny
APK with the manifest, the resource table and the files behind the icon, and loads it from there.
"""

import io
import re
import zipfile
from pathlib import Path

from pyaxmlparser.arscparser import ARSCParser
from pyaxmlparser.axmlprinter import AXMLPrinter

from .apk import MAX_TABLE_BYTES

MANIFEST, TABLE = "AndroidManifest.xml", "resources.arsc"
ANDROID = "{http://schemas.android.com/apk/res/android}"
MAX_FILES = 100
MAX_FILE_BYTES = 4 * 1024 * 1024
STRING, REFERENCES = 0x03, (0x01, 0x07)


def _reference(value: str) -> int | None:
    return int(value[1:], 16) if re.fullmatch(r"@[0-9A-Fa-f]{8}", value) else None


def _files(z: zipfile.ZipFile, table: ARSCParser, first: int) -> list[str]:
    """Follows the icon through every density, Android version and layer to the files it is made of."""
    names = set(z.namelist())
    files, seen, queue = [], set(), [first]
    while queue and len(files) < MAX_FILES:
        rid = queue.pop()
        if rid in seen or rid >> 24 == 0x01:  # Android's own resources are on the phone
            continue
        seen.add(rid)
        for _, entry in table.get_res_configs(rid):
            if entry.is_complex():
                continue
            kind, value = entry.key.get_data_type(), entry.key.get_data()
            if kind in REFERENCES:
                queue.append(value)
            elif kind == STRING:
                file = entry.key.get_data_value()
                if file not in names or file in files or z.getinfo(file).file_size > MAX_FILE_BYTES:
                    continue
                files.append(file)
                if file.endswith(".xml"):
                    for tag in AXMLPrinter(z.read(file)).get_xml_obj().iter():
                        queue += [r for v in tag.attrib.values() if (r := _reference(v)) is not None]
    return files


def pack(path: Path) -> bytes | None:
    """None when the app has no icon, or one that cannot be read."""
    try:
        with zipfile.ZipFile(path) as z:
            if any(z.getinfo(name).file_size > MAX_TABLE_BYTES for name in (MANIFEST, TABLE)):
                return None
            application = AXMLPrinter(z.read(MANIFEST)).get_xml_obj().find("application")
            icon = _reference(application.get(f"{ANDROID}icon", ""))
            files = _files(z, ARSCParser(z.read(TABLE)), icon) if icon else []
            if not files:
                return None
            out = io.BytesIO()
            with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as small:
                # Android maps the table into memory: not compressed, and first so that it is aligned.
                small.writestr(zipfile.ZipInfo(TABLE), z.read(TABLE), zipfile.ZIP_STORED)
                for name in (MANIFEST, *files):
                    small.writestr(name, z.read(name))
            return out.getvalue()
    except Exception:  # odd resources should cost the icon, not the request
        return None
