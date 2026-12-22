"""Rebuild groups of private, pinned playback inputs for arm64 iOS 15."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

import native_build
import rebuild_support

# Separate prefixes keep host packages out of discovery and allow a fresh
# rebuild of one dependency chain without reusing a release directory.
GROUPS = {
    "media": ("libunibreak", "libfribidi", "libfreetype", "libharfbuzz", "libass",
              "libbluray", "libdav1d", "libuchardet", "lcms2", "libuavs3d"),
    "tls": ("gmp", "nettle", "gnutls", "openssl"),
    "render": ("libshaderc", "vulkan"),
}
KEY = "ios/arm64"


def build_component(base, sources, name, jobs):
    print("Building", name, "for iOS 15", flush=True)
    with tempfile.TemporaryDirectory(dir=base) as tmp:
        job = native_build.Build(base, sources, KEY, Path(tmp), jobs)
        if job.target != "arm64-apple-ios15.0":
            raise ValueError("Unexpected deployment target")
        if name == "libuavs3d":
            root, row = rebuild_support.unpack(name, job.work, sources)
            lib = rebuild_support.compile_support(name, root, "ios", "arm64", jobs)
            job.save(lib, "Libuavs3d")
            job.record["sources"][name] = row["sha256"]
            job.record["cmake"] = native_build.output("cmake", "--version").splitlines()[0]
        else:
            getattr(job, name)()
        job.record.update(python=sys.version, touchRecipe=native_build.digest(Path(__file__)),
                          supportRecipe=native_build.digest(Path(rebuild_support.__file__)))
        (base / "records" / (name + ".json")).write_text(json.dumps(job.record, indent=2) + "\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("group", choices=GROUPS)
    parser.add_argument("destination", type=Path)
    parser.add_argument("references", type=Path, help="Local PlayerSources/Reference directory")
    parser.add_argument("--jobs", type=int, default=2)
    args = parser.parse_args()
    if args.jobs < 1:
        parser.error("--jobs must be positive")
    sources = args.references.resolve(strict=True)
    base = args.destination.resolve()
    base.mkdir(parents=True, exist_ok=False)
    (base / "records").mkdir()

    # Override the lookup only in this dedicated process. Keep both pinned
    # recipe files and the normal build's target mapping untouched on disk.
    target = {"ios": ("iOS", "iphoneos", "15.0")}
    original = native_build.TARGETS, rebuild_support.TARGETS
    try:
        native_build.TARGETS = rebuild_support.TARGETS = target
        for name in GROUPS[args.group]:
            build_component(base, sources, name, args.jobs)
    finally:
        native_build.TARGETS, rebuild_support.TARGETS = original
    check = Path(__file__).with_name("check-touch-binaries.py")
    subprocess.run([sys.executable, check, "--static", base / "replace" / KEY], check=True)


if __name__ == "__main__":
    os.umask(0o077)
    main()
