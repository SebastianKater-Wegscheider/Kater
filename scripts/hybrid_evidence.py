#!/usr/bin/env python3
"""Trace published XCFramework assets to the exact thin archives in a local hybrid build."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import tarfile
import tempfile
import zipfile

import lgpl
import native_credits as credits
import relink


def published(repo, pin, folder, refresh):
    url = f"https://api.github.com/repos/mpvkit/{repo}/releases/tags/{pin['tag']}"
    path = folder / (repo + ".json")
    if refresh:
        folder.mkdir(parents=True, exist_ok=True)
        raw = subprocess.check_output(["curl", "-qfsSL", "--proto", "=https", "--proto-redir", "=https",
                                       "--retry", "2", "--max-time", "60", url])
        remote = json.loads(raw)
        refs = "refs/tags/" + pin["tag"]
        lines = lgpl.output("git", "ls-remote", "https://github.com/mpvkit/" + repo + ".git", refs, refs + "^{}")
        lgpl.require(lines and lines.splitlines()[-1].split()[0] == pin["commit"], "Changed tag " + repo)
        path.write_bytes(raw)
        (folder / (repo + ".tag")).write_text(pin["commit"] + "\n")
    else:
        remote = lgpl.read(path)
    lgpl.require((folder / (repo + ".tag")).read_text().strip() == pin["commit"], "Recipe tag mismatch")
    lgpl.require(remote["id"] == pin["releaseID"] and remote["tag_name"] == pin["tag"]
                 and not remote["draft"] and not remote["prerelease"], "Wrong release " + repo)
    return remote


def published_asset(remote, component, lock, downloads):
    items = [a for a in remote["assets"] if a["browser_download_url"] == lock["url"]]
    h = lock["sha256"]
    lgpl.require(len(items) == 1 and re.fullmatch("[0-9a-f]{64}", h), "Missing or ambiguous release asset")
    item = items[0]
    name = lock["url"].split("/")[-1]
    lgpl.require(item["name"] == name and item["id"] == component["assets"][name]
                 and item["digest"] == "sha256:" + h, "Changed release asset " + name)
    archive = downloads / h / h / "archive.zip"
    lgpl.require(archive.stat().st_size == item["size"] and credits.digest(archive) == h,
                 "Unexpected vendor ZIP " + name)
    return archive


def sliced(archive, target, keys):
    """Select device libraries by platform, never by a simulator-compatible CPU alone."""
    with zipfile.ZipFile(archive) as z, tempfile.TemporaryDirectory() as work:
        names = z.namelist()
        info, = [name for name in names if name.endswith(".xcframework/Info.plist") and not name.startswith("__MACOSX/")]
        entries = plistlib.loads(z.read(info))["AvailableLibraries"]
        for key in keys:
            platform, arch = key.split("/")
            item, = [e for e in entries if e["SupportedPlatform"] == platform
                     and not e.get("SupportedPlatformVariant") and arch in e["SupportedArchitectures"]]
            member = "/".join([info.rsplit("/", 1)[0], item["LibraryIdentifier"], item["BinaryPath"]])
            lgpl.require(names.count(member) == 1, "Missing or duplicate binary " + member)
            src = Path(work) / "library.a"
            with z.open(member) as stream, src.open("wb") as dest:
                shutil.copyfileobj(stream, dest)
            out = src
            if len(item["SupportedArchitectures"]) > 1:
                out = Path(work) / "thin.a"
                lgpl.run("/usr/bin/lipo", src, "-thin", arch, "-output", out)
            lgpl.require(lgpl.output("/usr/bin/lipo", "-archs", out) == arch, "Wrong CPU in " + target)
            yield key, member, credits.digest(out)


def reference_sources(directory, name, spec):
    # Vendor comparisons can predate our replacement sources. Keep that
    # older archive in the audit cache, outside the distribution sources.
    if "referenceArchive" in spec:
        ref = spec["referenceArchive"]
        source = credits.fetch(ref)
        lgpl.require(ref["id"] == name and credits.digest(source) == ref["sha256"],
                     "Unexpected vendor reference " + name)
        return source, [ref["url"]]
    source, = (directory / "Reference").glob(name + ".tar.*")
    return source, [x["id"] for x in lgpl.read(credits.INDEX)["archives"]
                    if x["group"] == name or x["id"] == name]


def evidence(build, releases, refresh=False, kit=None):
    inputs = build / "Inputs"
    directory = build / "PlayerSources"
    lock = lgpl.read(inputs / "NativeEvidence/Inputs.lock.json")
    deps = lock["apple"]["dependencies"]
    lgpl.verify_inputs(inputs / "MPVUI/Libmpv.xcframework", inputs / "NativeEvidence")
    relink.verify_inventory(inputs)
    credits.verify(inputs, lgpl.NATIVE_INPUTS)
    index = lgpl.read(directory / "LinkInputs.json")
    expected = {(key, row["target"]): row["sha256"] for key, records in index["slices"].items()
                for row in records if row["component"] not in ("ffmpeg", "mpv")}
    if kit:
        for key, records in index["slices"].items():
            for row in records:
                lgpl.require(credits.digest(kit / key / (row["target"] + ".a")) == row["sha256"],
                             "Mismatched link kit " + key + "/" + row["target"])
    data = lgpl.read(credits.RECIPES)
    assets = {repo: published(repo, pin, releases, refresh) for repo, pin in data["repositories"].items()}
    report = {}
    seen = set()
    for dep in deps:
        name = dep["id"]
        spec = data["components"][name]
        repo = spec["recipe"]
        pin = data["repositories"][repo]
        source, references = reference_sources(directory, name, spec)
        with tarfile.open(source) as src:
            lgpl.require(src.pax_headers.get("comment") == spec["referenceCommit"], "Source revision " + name)
        with tarfile.open(directory / "Recipes" / (repo + ".tar.gz")) as t:
            patches = {m.name.split("/", 1)[1]: hashlib.sha256(t.extractfile(m).read()).hexdigest()
                       for m in t if m.isfile() and m.name.endswith(".patch")}
        row = dict(recipe=repo, recipeCommit=pin["commit"], release=assets[repo]["html_url"],
                   referenceSHA256=credits.digest(source), referenceCommit=spec["referenceCommit"],
                   recipeRef=spec["recipeRef"], licenseRoute=spec["licenseRoute"], recipePatches=patches,
                   referenceFiles=references,
                   inputs=[], sourceToBinary="unattested")
        for a in [dep, *dep["runtime"]]:
            path = published_asset(assets[repo], spec, a, lgpl.STORE / "downloads")
            entry = dict(url=a["url"], sha256=a["sha256"], id=spec["assets"][a["url"].split("/")[-1]])
            if "target" in a:
                slices = {}
                keys = [k for k in index["slices"] if k.split("/")[0] in dep["slices"]]
                for key, member, digest in sliced(path, a["target"], keys):
                    pair = key, a["target"]
                    lgpl.require(pair not in seen and expected[pair] == digest, "Mismatched input " + str(pair))
                    slices[key] = dict(member=member, sha256=digest)
                    seen.add(pair)
                entry.update(target=a["target"], slices=slices)
            row["inputs"].append(entry)
        report[name] = row
        print(name, "verified", flush=True)
    lgpl.require(seen == set(expected), "Incomplete support archive coverage")
    return dict(nativeInput=index["nativeInput"], components=report, sliceCount=len(seen),
                releaseCount=len(assets), kitChecked=bool(kit))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("build", type=Path)
    parser.add_argument("releases", type=Path, help="Local records of GitHub release assets and Git tags")
    parser.add_argument("output", type=Path)
    parser.add_argument("--kit", type=Path, help="Also compare every archive in the private link kit")
    parser.add_argument("--refresh", action="store_true", help="Refresh public metadata from GitHub")
    args = parser.parse_args()
    os.umask(0o077)
    result = evidence(args.build, args.releases, args.refresh, args.kit)
    args.output.write_text(json.dumps(result, indent=2) + "\n")
    print("Verified", result["sliceCount"], "support inputs. Source-to-binary attestation remains separate.")
