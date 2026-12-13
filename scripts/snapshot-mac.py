"""Build the committed app in isolation and keep earlier local snapshots intact."""
import os
from pathlib import Path
import subprocess
import tempfile


def output(*args):
    return subprocess.check_output(args, text=True).strip()


def run(*args, **kwargs):
    subprocess.run(args, check=True, **kwargs)


def main():
    os.chdir(Path(__file__).resolve().parents[1])
    if output("git", "status", "--porcelain", "--", "Sources", "Config", "Package.swift",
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
        source = folder / "Player"
        source.mkdir()
        archive = folder / "source.tar"
        run("git", "archive", "-o", archive, commit, "Sources", "Tests", "Config",
            "Package.swift", "project.yml", "scripts/build-mac.sh")
        run("tar", "-xf", archive, "-C", source)
        env = dict(os.environ, GIT_CEILING_DIRECTORIES=str(folder))
        for key in ("GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE"):
            env.pop(key, None)
        run("scripts/build-mac.sh", "release", cwd=source, env=env)
        bundle = source / ".local/Player.app"
        info = bundle / "Contents/Info.plist"
        run("plutil", "-insert", "PlayerRevision", "-string", commit[:12], info)
        run("codesign", "--force", "--sign", "-", bundle)
        run("codesign", "--verify", "--strict", bundle)
        if output("plutil", "-extract", "PlayerRevision", "raw", info) != commit[:12]:
            raise SystemExit("Snapshot has an unexpected revision")
        staging = folder / "snapshot"
        staging.mkdir()
        bundle.rename(staging / "Player.app")
        (staging / "REVISION").write_text(commit + "\n")
        staging.rename(target)
    print(target / "Player.app")


if __name__ == "__main__":
    main()
