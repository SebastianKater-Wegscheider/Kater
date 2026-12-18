"""Build the committed app in isolation and keep earlier local snapshots intact."""
import argparse
import os
from pathlib import Path
import subprocess
import tempfile


def output(*args):
    return subprocess.check_output(args, text=True).strip()


def run(*args, **kwargs):
    subprocess.run(args, check=True, **kwargs)


def build_simulators(source, staging, commit, env):
    run("xcodegen", "generate", cwd=source, env=env)
    derived = source / "DerivedData"
    for scheme, platform, sdk in (("KaterMobile", "iOS", "iphonesimulator"), ("KaterTV", "tvOS", "appletvsimulator")):
        run("xcodebuild", "-quiet", "-project", "Kater.xcodeproj", "-scheme", scheme,
            "-configuration", "Release", "-destination", f"generic/platform={platform} Simulator",
            "-derivedDataPath", derived, "-jobs", "3", "ARCHS=arm64", "build", cwd=source, env=env)
        app = derived / "Build/Products" / f"Release-{sdk}" / "Kater.app"
        if output("plutil", "-extract", "DTPlatformName", "raw", app / "Info.plist") != sdk:
            raise SystemExit(f"Unexpected platform for {scheme}")
        if any(flag in (app / "Kater").read_bytes() for flag in (b"--local-fixtures", b"--playback-check", b"--continuity")):
            raise SystemExit(f"Fixture hooks in {scheme} release binary")
        run("plutil", "-insert", "PlayerRevision", "-string", commit[:12], app / "Info.plist")
        run("codesign", "--force", "--sign", "-", app)
        run("codesign", "--verify", "--strict", app)
        destination = staging / "Simulator" / platform
        destination.mkdir(parents=True)
        app.rename(destination / "Kater.app")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--simulators", action="store_true", help="Also build arm64 iPhone, iPad and Apple TV Simulator apps.")
    args = parser.parse_args()
    os.chdir(Path(__file__).resolve().parents[1])
    if output("git", "status", "--porcelain", "--", "LICENSE", "Sources", "Config", "Package.swift", "Package.resolved",
              "project.yml", "scripts/build-mac.sh", "scripts/snapshot-mac.py"):
        raise SystemExit("Commit changes to the build inputs before taking a snapshot.")
    commit = output("git", "rev-parse", "--verify", "HEAD")
    directory = Path(".local/releases").resolve()
    directory.mkdir(parents=True, exist_ok=True)
    target = directory / output("git", "rev-parse", "--short", commit)
    if target.exists():
        raise SystemExit(f"Snapshot already exists at {target}. Keeping it unchanged.")
    with tempfile.TemporaryDirectory(dir=directory) as tmp:
        folder = Path(tmp)
        source = folder / "Kater"
        source.mkdir()
        archive = folder / "source.tar"
        run("git", "archive", "-o", archive, commit, "LICENSE", "Sources", "Tests", "Config",
            "Package.swift", "Package.resolved", "project.yml", "scripts/build-mac.sh")
        run("tar", "-xf", archive, "-C", source)
        env = dict(os.environ, GIT_CEILING_DIRECTORIES=str(folder))
        for key in ("GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE"):
            env.pop(key, None)
        env["KATER_MAC_REVISION"] = commit[:12]
        if not env.get("KATER_MAC_SIGN_IDENTITY"):
            env["KATER_MAC_SIGN_IDENTITY"] = output(
                "git", "config", "--local", "--default", "-", "--get", "kater.macSigningIdentity")
        run("scripts/build-mac.sh", "release", cwd=source, env=env)
        bundle = source / ".local/Kater.app"
        info = bundle / "Contents/Info.plist"
        run("codesign", "--verify", "--strict", bundle)
        if output("plutil", "-extract", "PlayerRevision", "raw", info) != commit[:12]:
            raise SystemExit("Snapshot has an unexpected revision")
        staging = folder / "snapshot"
        staging.mkdir()
        bundle.rename(staging / "Kater.app")
        if args.simulators:
            build_simulators(source, staging, commit, env)
        (staging / "REVISION").write_text(commit + "\n")
        staging.rename(target)
    for app in sorted(target.rglob("Kater.app")):
        print(app)


if __name__ == "__main__":
    main()
