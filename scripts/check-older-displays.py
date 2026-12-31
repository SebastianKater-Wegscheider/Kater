#!/usr/bin/env python3
# SPDX-License-Identifier: MPL-2.0
"""Verify the development minimums and inspect an optional native app bundle."""
import argparse
import json
from pathlib import Path
import plistlib
import re
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]
DEVELOPMENT = {"iOS": "26.0", "macOS": "15.0", "tvOS": "18.0"}
DISTRIBUTION = {platform: "26.0" for platform in DEVELOPMENT}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def version(value):
    parts = tuple(map(int, value.split(".")))
    return parts + (0,) * (3 - len(parts))


def settings():
    package = json.loads(subprocess.check_output(["swift", "package", "dump-package"], cwd=ROOT))
    expected = {key.lower(): version(value) for key, value in DEVELOPMENT.items()}
    actual = {p["platformName"]: version(p["version"]) for p in package["platforms"]}
    require(expected == actual, "The Swift package no longer matches the development project")
    with tempfile.TemporaryDirectory() as temp:
        output = Path(temp) / "targets.json"
        for project, expected in (("project", DEVELOPMENT), ("kater-test", DEVELOPMENT),
                                  ("testflight", DISTRIBUTION), ("testflight-lgpl", DISTRIBUTION)):
            subprocess.run(["xcodegen", "dump", "--spec", project + ".yml", "--type", "json",
                            "--file", output], check=True, cwd=ROOT)
            spec = json.loads(output.read_text())
            require(spec["options"]["deploymentTarget"] == expected, project + " has incorrect minimums")
            for name in ("KaterMobile", "KaterMac", "KaterTV", "KaterTopShelf"):
                target = spec["targets"][name]
                minimum = expected[target["platform"]]
                require(target.get("deploymentTarget", minimum) == minimum,
                        f"{project} overrides the deployment target of {name}")


def inspect(app):
    mac = (app / "Contents").is_dir()
    platform = "macOS" if mac else "tvOS"
    minimum = version(DEVELOPMENT[platform])
    key = "LSMinimumSystemVersion" if mac else "MinimumOSVersion"
    base = app / "Contents" if mac else app
    expected = "MACOS" if mac else "TVOS"
    entrypoints = set()
    extensions = list(base.glob("PlugIns/*.appex"))
    if not mac:
        require(len(extensions) == 1, "The TV app must embed the Top Shelf extension")
    for bundle in [base, *extensions]:
        info = plistlib.loads((bundle / "Info.plist").read_bytes())
        require(version(info[key]) == minimum, f"Unexpected {key} for {bundle.name}")
        if bundle != base:
            require(info["CFBundleIdentifier"].endswith(".topshelf"), "Unexpected TV extension")
        entrypoints.add((bundle / "MacOS" if mac else bundle) / info["CFBundleExecutable"])
    binaries = entrypoints.union(base.rglob("*.dylib"))
    frameworks = set()
    for framework in base.rglob("*.framework"):
        folder = framework / "Resources" if mac else framework
        info = plistlib.loads((folder / "Info.plist").read_bytes())
        require(version(info.get(key, "0")) <= minimum, f"{framework.name} requires a newer OS")
        executable = framework / info["CFBundleExecutable"]
        frameworks.add(executable.name)
        binaries.add(executable)
    require({"Libmpv", "libsmb2"} <= frameworks, "Expected both native playback and SMB frameworks")
    for binary in sorted(binaries):
        archs = subprocess.check_output(["xcrun", "lipo", "-archs", binary], text=True).split()
        require("arm64" in archs, f"{binary.name} has no arm64 slice")
        details = subprocess.check_output(["xcrun", "vtool", "-show-build", binary], text=True)
        builds = re.findall(r"platform\s+(\w+)\s+minos\s+([\d.]+)", details)
        require(len(builds) == len(archs), f"Missing platform metadata in {binary.name}")
        for system, floor in builds:
            require(system == expected and version(floor) <= minimum,
                    f"{binary.name} requires {system} {floor}")
            if binary in entrypoints:
                require(version(floor) == minimum, f"{binary.name} disagrees with its bundle minimum")
    print(f"Checked {len(binaries)} native binaries for {platform} {DEVELOPMENT[platform]}.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("apps", type=Path, nargs="*")
    args = parser.parse_args()
    settings()
    print("Development, Kater Test and distribution target settings agree with their intended minimums.")
    for path in args.apps:
        inspect(path)
