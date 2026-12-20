#!/usr/bin/env python3
"""Check all three archives and optionally export locally for TestFlight Internal Only."""
import argparse
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys
import tempfile

import source_pack
import testflight
import lgpl
import native_credits
import relink

OPTIONS = {
    "method": "app-store-connect",
    "destination": "export",
    "testFlightInternalTestingOnly": True,
    "manageAppVersionAndBuildNumber": False,
    "signingStyle": "automatic",
    "uploadSymbols": False,
}


def uuid_set(path):
    records = testflight.output("xcrun", "dwarfdump", "--uuid", path)
    return set(re.findall(r"^UUID: ([0-9A-Fa-f-]+) \(([^)]+)\)", records, re.M))


def check_symbols(binary, symbols):
    uuids = uuid_set(binary)
    if not uuids or uuid_set(symbols) != uuids:
        raise ValueError("Missing or mismatched debug symbols for " + symbols.name)


def check_native_sources(folder):
    inputs = folder / "Inputs"
    sources = folder / "PlayerSources"
    files = sorted(sources.rglob("*"))
    if any(p.is_symlink() for p in files):
        raise ValueError("Unexpected symlink in the player source package")
    expected = "".join(f"{native_credits.digest(p)}  {p.relative_to(sources)}\n"
                       for p in files if p.is_file() and p != sources / "SHA256SUMS")
    if (sources / "SHA256SUMS").read_text() != expected:
        raise ValueError("Incomplete or changed player source package")
    native_credits.verify(inputs, lgpl.NATIVE_INPUTS)
    relink.verify_inventory(inputs)
    for path in ("MPVUI.tar.gz", "mpv.tar.gz", "ffmpeg.tar.gz", "SwiftSMB.tar.gz", "libsmb2.tar.gz",
                 "SMB-Package.swift", "lgpl/mpvui.patch", "lgpl/sources.json", "lgpl/recipes.json"):
        if not (sources / path).is_file():
            raise ValueError("Missing hybrid source " + path)
    if (sources / "SMB-Package.swift").read_bytes() != (inputs / "SwiftSMB/Package.swift").read_bytes():
        raise ValueError("Mismatched SMB build recipe")


def check_build(folder, hybrid=False):
    if (folder / "Inputs/NativeEvidence").exists() != hybrid:
        raise ValueError("Select --lgpl only for the full hybrid archive set")
    if hybrid:
        check_native_sources(folder)
    if not (folder / "report.json").is_file():
        raise ValueError("Start with a completed scripts/testflight.py archive set")
    recorded = json.loads((folder / "report.json").read_text())
    actual = []
    teams = set()
    for scheme in testflight.PLATFORMS:
        archive = folder / (scheme + ".xcarchive")
        app = archive / "Products/Applications/Kater.app"
        result = testflight.inspect(archive, scheme, hybrid=hybrid)
        binary = app / ("Contents/MacOS/Kater" if scheme == "KaterMac" else "Kater")
        check_symbols(binary, archive / "dSYMs/Kater.app.dSYM")
        if hybrid:
            contents = app / "Contents" if scheme == "KaterMac" else app
            check_symbols(contents / "Frameworks/libsmb2.framework/libsmb2",
                          archive / "dSYMs/libsmb2.framework.dSYM")
            if scheme == "KaterTV":
                check_symbols(app / "PlugIns/KaterTopShelf.appex/KaterTopShelf",
                              archive / "dSYMs/KaterTopShelf.appex.dSYM")
        if result["signed"]:
            entitlements = plistlib.loads(subprocess.check_output(
                ["codesign", "-d", "--entitlements", "-", "--xml", app], stderr=subprocess.DEVNULL))
            team = entitlements.get("com.apple.developer.team-identifier", "")
            if re.fullmatch("[A-Z0-9]{10}", team):
                teams.add(team)
            else:
                teams.add(None)
        actual.append(result)
    if recorded != actual:
        raise ValueError("Archive contents differ from the build report")
    if len({(r["version"], r["build"], r["revision"], r["signed"]) for r in actual}) != 1:
        raise ValueError("Mixed versions, source revisions or signing states")
    if hybrid and {r.get("nativeBuild") for r in actual} != {lgpl.NATIVE_INPUTS}:
        raise ValueError("Different native framework versions")
    source = source_pack.verify(folder, actual[0]["revision"])
    return actual, source, next(iter(teams)) if len(teams) == 1 else None


def export_local(folder, team):
    if not team:
        raise ValueError("All three archives need signatures from the same Apple development team")
    help_text = subprocess.run(["xcodebuild", "-help"], text=True, capture_output=True, check=True)
    if "testFlightInternalTestingOnly" not in help_text.stdout + help_text.stderr:
        raise ValueError("Installed Xcode does not advertise internal-only exports")
    dest = folder / "InternalOnly"
    if dest.exists():
        raise ValueError("An export already exists. Keep it and start a fresh archive set.")
    # Xcode handles signing. No automatic provisioning, upload, App Store API key or invitation.
    with tempfile.TemporaryDirectory(dir=folder) as temp:
        staging = Path(temp)
        options = staging / "ExportOptions.plist"
        options.write_bytes(plistlib.dumps(dict(OPTIONS, teamID=team)))
        for scheme in testflight.PLATFORMS:
            log = folder / (scheme + "-export.log")
            with log.open("w") as stream:
                result = subprocess.run(["xcodebuild", "-exportArchive", "-archivePath",
                                         folder / (scheme + ".xcarchive"), "-exportPath", staging / scheme,
                                         "-exportOptionsPlist", options], stdout=stream, stderr=stream)
            if result.returncode:
                raise ValueError("Local export failed for " + scheme + ". Review the private export log.")
            products = list((staging / scheme).rglob("*.pkg" if scheme == "KaterMac" else "*.ipa"))
            if len(products) != 1 or not products[0].stat().st_size:
                raise ValueError("Missing or ambiguous signed package for " + scheme)
        staging.rename(dest)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    parser.add_argument("--lgpl", action="store_true", help="Require the full AVPlayer, mpv and SMB build")
    parser.add_argument("--export", action="store_true", help="Export all three signed packages locally")
    args = parser.parse_args()
    os.umask(0o077)
    if not os.getenv("DEVELOPER_DIR") and testflight.output("xcode-select", "-p").endswith("/CommandLineTools"):
        os.environ["DEVELOPER_DIR"] = "/Applications/Xcode.app/Contents/Developer"
    folder = args.folder.resolve(strict=True)
    builds, source, team = check_build(folder, args.lgpl)
    for result in builds:
        print(result["platform"], result["version"], result["build"], "archive and dSYM verified")
    print("Source snapshot verified", source["commit"][:12])
    print("Same signing team on all platforms:", "yes" if team else "no")
    if args.export:
        export_local(folder, team)
        print("Internal-only packages exported locally.")
    print("No upload. Account, privacy, rights and device checks are separate.")


if __name__ == "__main__":
    try:
        main()
    except (OSError, KeyError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(f"Internal beta check failed: {error}")
