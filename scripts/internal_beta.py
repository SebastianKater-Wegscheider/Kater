#!/usr/bin/env python3
"""Check all AVPlayer archives and optionally export locally for TestFlight Internal Only."""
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


def check_build(folder):
    if (folder / "Inputs/NativeEvidence").exists():
        raise ValueError("The internal AVPlayer profile excludes hybrid binaries")
    if not (folder / "report.json").is_file():
        raise ValueError("Start with a completed scripts/testflight.py archive set")
    recorded = json.loads((folder / "report.json").read_text())
    actual = []
    teams = set()
    for scheme in testflight.PLATFORMS:
        archive = folder / (scheme + ".xcarchive")
        app = archive / "Products/Applications/Kater.app"
        result = testflight.inspect(archive, scheme)
        binary = app / ("Contents/MacOS/Kater" if scheme == "KaterMac" else "Kater")
        uuids = uuid_set(binary)
        if not uuids or uuid_set(archive / "dSYMs/Kater.app.dSYM") != uuids:
            raise ValueError("Missing or mismatched debug symbols for " + scheme)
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
    parser.add_argument("--export", action="store_true", help="Export all three signed packages locally")
    args = parser.parse_args()
    os.umask(0o077)
    if not os.getenv("DEVELOPER_DIR") and testflight.output("xcode-select", "-p").endswith("/CommandLineTools"):
        os.environ["DEVELOPER_DIR"] = "/Applications/Xcode.app/Contents/Developer"
    folder = args.folder.resolve(strict=True)
    builds, source, team = check_build(folder)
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
