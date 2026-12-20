"""Build the two floating upstream recipes from reviewed source archives, offline."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tarfile
import tempfile

import lgpl
import native_credits as credits

TARGETS = {"macos": ("Darwin", "macosx", "13.0"),
           "ios": ("iOS", "iphoneos", "16.0"), "tvos": ("tvOS", "appletvos", "16.0")}
PINS = {"libuavs3d": "0e20d2c291853f196c68922a264bcd8471d75b68",
        "libluajit": "2460b3ff93a1c955de3d62cfc825de7d68dc272e"}


def unpack(dep, tmp, references):
    row, = [r for r in lgpl.read(credits.INDEX)["archives"] if r["id"] == dep]
    lgpl.require(row["url"].endswith("/tar.gz/" + PINS[dep]), "Unexpected source pin")
    archive = references / (dep + ".tar.gz") if references else credits.CACHE / row["sha256"]
    lgpl.require(credits.digest(archive) == row["sha256"], "Source checksum mismatch for " + dep)
    with tarfile.open(archive, "r:gz") as src:
        src.extractall(tmp, filter="data")
    root, = tmp.iterdir()
    return root, row


def compile_support(dep, root, platform, arch, jobs):
    system, sdk, minimum = TARGETS[platform]
    sdk_path = lgpl.output("xcrun", "--sdk", sdk, "--show-sdk-path")
    if dep == "libluajit":
        # Run host code generators natively, even for an Intel target on Apple silicon.
        flags = f"--target={arch}-apple-macos{minimum} -isysroot {sdk_path}"
        env = dict(os.environ, MACOSX_DEPLOYMENT_TARGET=minimum, SDKROOT=sdk_path)
        lgpl.run("make", "-C", root / "src", "-j", str(jobs), "BUILDMODE=static",
                 "DEFAULT_CC=clang", "HOST_CC=clang", "TARGET_FLAGS=" + flags, "libluajit.a", env=env)
        return root / "src/libluajit.a"
    # The upstream version script probes the enclosing Git repository. The archive
    # has no Git history. Record its own commit rather than the application HEAD.
    script = root / "version.sh"
    script.write_text('cat > "$1/version.h" <<EOF\n#define VER_MAJOR 1\n#define VER_MINOR 2\n'
                      '#define VER_BUILD 0\n#define VERSION_TYPE "source"\n#define VERSION_STR "1.2.0"\n'
                      f'#define VERSION_SHA1 "{PINS[dep]}"\nEOF\n')
    build = root.parent / "build"
    lgpl.run("cmake", "-S", root, "-B", build, "-DCMAKE_POLICY_VERSION_MINIMUM=3.5",
             "-DCMAKE_BUILD_TYPE=Release", "-DBUILD_SHARED_LIBS=OFF", "-DCOMPILE_10BIT=ON",
             "-DCMAKE_SYSTEM_NAME=" + system, "-DCMAKE_SYSTEM_PROCESSOR=" + arch,
             "-DCMAKE_OSX_ARCHITECTURES=" + arch, "-DCMAKE_OSX_DEPLOYMENT_TARGET=" + minimum,
             "-DCMAKE_OSX_SYSROOT=" + sdk_path, "-DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY")
    lgpl.run("cmake", "--build", build, "--target", "uavs3d", "--parallel", str(jobs))
    return build / "source/libuavs3d.a"


def build(dest, platforms, jobs, references=None):
    for platform in platforms:
        for arch in lgpl.ARCHES[platform]:
            for dep in PINS:
                if dep == "libluajit" and platform != "macos":
                    continue
                out = dest / platform / arch / dep
                print(f"Building {dep} for {platform}/{arch}", flush=True)
                with tempfile.TemporaryDirectory() as work:
                    root, row = unpack(dep, Path(work), references)
                    lib = compile_support(dep, root, platform, arch, jobs)
                    lgpl.require(lgpl.output("xcrun", "lipo", "-archs", lib) == arch, "Wrong CPU")
                    out.mkdir(parents=True, exist_ok=True)
                    shutil.copyfile(lib, out / lib.name)
                    info = {"platform": platform, "arch": arch, "id": dep, "commit": PINS[dep],
                            "sourceSHA256": row["sha256"], "archiveSHA256": credits.digest(lib),
                            "recipeSHA256": credits.digest(Path(__file__)),
                            "xcode": lgpl.output("xcodebuild", "-version"),
                            "sdk": lgpl.output("xcrun", "--sdk", TARGETS[platform][1], "--show-sdk-build-version"),
                            "cmake": lgpl.output("cmake", "--version").splitlines()[0]}
                    (out / "source.json").write_text(json.dumps(info, indent=2) + "\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("dest", type=Path)
    parser.add_argument("--platform", action="append", choices=TARGETS)
    parser.add_argument("--references", type=Path, help="Verified PlayerSources/Reference directory")
    parser.add_argument("--jobs", type=int, default=2)
    args = parser.parse_args()
    if args.jobs < 1:
        parser.error("Expected positive --jobs")
    build(args.dest, args.platform or TARGETS, args.jobs, args.references)
