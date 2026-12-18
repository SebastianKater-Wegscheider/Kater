"""Collect verified reference sources for the hybrid player, never for AVPlayer.

An archive digest pins the reviewed upstream download. It cannot prove which
source a third-party binary vendor compiled. Keep that distinction in the pack.
"""
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import tarfile
import tempfile
from urllib.parse import urlsplit

INDEX = Path(__file__).with_name("lgpl") / "sources.json"
CACHE = Path(__file__).resolve().parents[1] / ".local/lgpl/reference-sources"
HEADER = """Native components and supporting projects

This inventory includes build inputs and possible transitive dependencies.
Presence in this list does not establish that an input is linked on your device.
The corresponding reference downloads, revisions and checksums are listed in
PlayerSources/lgpl/sources.json. Some source matches remain provisional.

This software is based in part on the work of the FreeType Team.
https://freetype.org/ · FreeType Project License

The GnuTLS core, FriBidi, libbluray, libplacebo and uchardet are reviewed
under the LGPL route. GMP and Nettle use the LGPLv3 route. Original notices
below retain references to alternative terms. LuaJIT applies to macOS only."""


def digest(path):
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def inventory(fingerprint, dependencies):
    data = json.loads(INDEX.read_text())
    rows = data["archives"]
    primary = {item["id"] for item in rows if item["group"] == "apple"}
    if data["nativeInput"] != fingerprint or primary != {d["id"] for d in dependencies}:
        raise ValueError("Review reference sources for the changed native inputs")
    if len({item["id"] for item in rows}) != len(rows):
        raise ValueError("Duplicate reference archive")
    for item in rows:
        url = urlsplit(item["url"])
        if (not re.fullmatch(r"[a-z0-9_-]+", item["id"])
                or not re.fullmatch(r"[a-f0-9]{64}", item["sha256"])
                or url.scheme != "https" or not url.hostname or url.username
                or item["group"] not in primary | {"apple"} or not item["notices"]):
            raise ValueError("Invalid reference source entry")
    return rows


def fetch(item):
    CACHE.mkdir(parents=True, exist_ok=True)
    target = CACHE / item["sha256"]
    if not target.exists():
        with tempfile.TemporaryDirectory(dir=CACHE) as folder:
            temp = Path(folder) / "download"
            subprocess.run(["curl", "-q", "--fail", "--silent", "--show-error", "--location",
                            "--proto", "=https", "--proto-redir", "=https", "--retry", "2",
                            "--max-time", "180", "--output", temp, item["url"]], check=True)
            if digest(temp) != item["sha256"]:
                raise ValueError("Unexpected upstream archive for " + item["id"])
            temp.replace(target)
    return target


def collect(item, origin, folder):
    # Read only the named regular files. Never unpack or execute upstream code.
    name = item["id"]
    with origin.open("rb") as stream:
        magic = stream.read(6)
    ext = ".tar.xz" if magic.startswith(b"\xfd7zXZ") else ".tar.gz"
    dest = folder / (name + ext)
    shutil.copyfile(origin, dest)
    if digest(dest) != item["sha256"]:
        raise ValueError("Source checksum mismatch for " + name)
    texts = {}
    with tarfile.open(dest, "r|*") as archive:
        for member in archive:
            if member.name not in item["notices"]:
                continue
            if not member.isfile() or member.name in texts or not 1 <= member.size <= 1024 * 1024:
                raise ValueError("Invalid notice in " + name)
            text = archive.extractfile(member).read().decode("utf-8-sig").strip()
            if not text:
                raise ValueError("Empty notice in " + name)
            texts[member.name] = text
    if set(texts) != set(item["notices"]):
        raise ValueError("Missing licence text for " + name)
    return texts


def stage(inputs, fingerprint, dependencies):
    rows = inventory(fingerprint, dependencies)
    folder = inputs.parent / "PlayerSources" / "Reference"
    folder.mkdir()
    paragraphs = [HEADER]
    seen = {}
    with ThreadPoolExecutor(max_workers=3) as pool:
        for item, origin in zip(rows, pool.map(fetch, rows)):
            texts = collect(item, origin, folder)
            paragraphs.append(item["name"] + "\n" + item["url"])
            for name in item["notices"]:
                text = texts[name]
                if text in seen:
                    paragraphs.append(name + " · Same text as " + seen[text])
                else:
                    paragraphs.append(name + "\n" + text)
                    seen[text] = name
    with (inputs / "PlayerNotices.txt").open("a", encoding="utf-8") as notes:
        notes.write("\n\n" + "\n\n".join(paragraphs) + "\n")


def verify(inputs, fingerprint):
    lock = json.loads((inputs / "NativeEvidence/Inputs.lock.json").read_text())
    rows = inventory(fingerprint, lock["apple"]["dependencies"])
    folder = inputs.parent / "PlayerSources"
    if digest(folder / "lgpl/sources.json") != digest(INDEX):
        raise ValueError("Reference source index differs from the reviewed version")
    notices = (inputs / "PlayerNotices.txt").read_text()
    if HEADER not in notices:
        raise ValueError("Missing native credits")
    for item in rows:
        matches = list((folder / "Reference").glob(item["id"] + ".tar.*"))
        if (len(matches) != 1 or digest(matches[0]) != item["sha256"] or item["url"] not in notices
                or any(name not in notices for name in item["notices"])):
            raise ValueError("Incomplete source pack for " + item["id"])
