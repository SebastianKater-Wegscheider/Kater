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
RECIPES = INDEX.with_name("recipes.json")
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


def notice_files(item, dest):
    # Read only the named regular files. Never unpack or execute upstream code.
    name = item["id"]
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


def notice_block(rows, folder):
    paragraphs = [HEADER]
    seen = {}
    for item in rows:
        paths = list(folder.glob(item["id"] + ".tar.*"))
        if len(paths) != 1:
            raise ValueError("Missing or duplicate reference archive for " + item["id"])
        texts = notice_files(item, paths[0])
        paragraphs.append(item["name"] + "\n" + item["url"])
        for name in item["notices"]:
            text = texts[name]
            if text in seen:
                paragraphs.append(name + " · Same text as " + seen[text])
            else:
                paragraphs.append(name + "\n" + text)
                seen[text] = name
    return "\n\n".join(paragraphs).replace("\r\n", "\n").replace("\r", "\n")


def recipe_archives(dependencies, folder, *, stage=False):
    data = json.loads(RECIPES.read_text())
    components, repos = data["components"], data["repositories"]
    if (set(components) != {d["id"] for d in dependencies}
            or set(repos) != {c["recipe"] for c in components.values()}):
        raise ValueError("Review changed recipe coverage")
    if stage:
        folder.mkdir()
    for repo, pin in repos.items():
        if not re.fullmatch(r"[a-z0-9-]+", repo) or not re.fullmatch(r"[0-9a-f]{40}", pin["commit"]):
            raise ValueError("Invalid recipe pin")
        dest = folder / (repo + ".tar.gz")
        if stage:
            url = f"https://codeload.github.com/mpvkit/{repo}/tar.gz/" + pin["commit"]
            shutil.copyfile(fetch(dict(pin, url=url, id=repo)), dest)
        if digest(dest) != pin["sha256"]:
            raise ValueError("Changed recipe archive for " + repo)
        with tarfile.open(dest, "r:gz") as archive:
            if archive.pax_headers.get("comment") != pin["commit"]:
                raise ValueError("Changed recipe revision for " + repo)
            path = f"{repo}-{pin['commit']}/Sources/BuildScripts/XCFrameworkBuild/main.swift"
            script = archive.extractfile(path).read().decode()
            for dep in dependencies:
                comp = components[dep["id"]]
                if comp["recipe"] != repo:
                    continue
                base = f"https://github.com/mpvkit/{repo}/releases/download/{pin['tag']}/"
                if ({base + name for name in comp["assets"]} != {a["url"] for a in [dep, *dep["runtime"]]}
                        or f'"{comp["recipeRef"]}"' not in script):
                    raise ValueError("Unexpected release or recipe for " + dep["id"])


def stage(inputs, fingerprint, dependencies):
    rows = inventory(fingerprint, dependencies)
    sources = inputs.parent / "PlayerSources"
    recipe_archives(dependencies, sources / "Recipes", stage=True)
    folder = sources / "Reference"
    folder.mkdir()
    with ThreadPoolExecutor(max_workers=3) as pool:
        for item, origin in zip(rows, pool.map(fetch, rows)):
            with origin.open("rb") as stream:
                magic = stream.read(6)
            ext = ".tar.xz" if magic.startswith(b"\xfd7zXZ") else ".tar.gz"
            shutil.copyfile(origin, folder / (item["id"] + ext))
    with (inputs / "PlayerNotices.txt").open("a", encoding="utf-8") as notes:
        notes.write("\n\n" + notice_block(rows, folder) + "\n")


def verify(inputs, fingerprint):
    lock = json.loads((inputs / "NativeEvidence/Inputs.lock.json").read_text())
    rows = inventory(fingerprint, lock["apple"]["dependencies"])
    folder = inputs.parent / "PlayerSources"
    if any(digest(folder / "lgpl" / path.name) != digest(path) for path in (INDEX, RECIPES)):
        raise ValueError("Reference source index differs from the reviewed version")
    recipe_archives(lock["apple"]["dependencies"], folder / "Recipes")
    notices = (inputs / "PlayerNotices.txt").read_text()
    unicode_license = folder / "lgpl/Unicode-LICENSE.txt"
    if unicode_license.exists() and (digest(unicode_license) != digest(INDEX.with_name(unicode_license.name))
                                     or unicode_license.read_text() not in notices):
        raise ValueError("Incomplete Unicode data credit")
    if notice_block(rows, folder / "Reference") not in notices:
        raise ValueError("Missing or altered native credits")
