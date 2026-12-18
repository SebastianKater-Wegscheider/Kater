"""Private source companion for Kater archives. No upload or account access."""
import hashlib
import json
from pathlib import Path
import re
import subprocess
import tarfile

ROOT = Path(__file__).resolve().parents[1]
# Include the app, tests, build recipes and notices. No private kits, gallery or build products.
PATHS = ("Sources", "Tests", "Config", "scripts", "LICENSE", "NOTICE.md", "Package.swift",
         "Package.resolved", "project.yml", "testflight.yml", "testflight-lgpl.yml")


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT, text=True).strip()


def revision():
    commit = git("rev-parse", "--verify", "HEAD")
    dirty = git("status", "--porcelain", "--untracked-files=all", "--", *PATHS)
    return commit[:12] + ("-modified" if dirty else "")


def prepare(folder, build_revision):
    if build_revision.endswith("-modified"):
        print("Local test only. Commit all build inputs for a source companion.")
        return
    commit = git("rev-parse", "--verify", build_revision + "^{commit}")
    dest = folder / "KaterSource.tar.gz"
    git("archive", "--format=tar.gz", "--prefix=Kater/", "-o", str(dest.resolve()), commit, *PATHS)
    (folder / "KaterSource.json").write_text(json.dumps({
        "commit": commit, "archive": dest.name, "sha256": hashlib.sha256(dest.read_bytes()).hexdigest()
    }, indent=2) + "\n")
    verify(folder, build_revision)


def verify(folder, build_revision):
    if not re.fullmatch("[0-9a-f]{12}", build_revision or ""):
        raise ValueError("A clean source revision is required")
    archive = folder / "KaterSource.tar.gz"
    record = json.loads((folder / "KaterSource.json").read_text())
    if (not re.fullmatch("[0-9a-f]{40}", record["commit"]) or not record["commit"].startswith(build_revision)
            or record["archive"] != archive.name
            or record["sha256"] != hashlib.sha256(archive.read_bytes()).hexdigest()):
        raise ValueError("Mismatched Kater source package")
    with tarfile.open(archive, "r:gz") as source:
        if source.pax_headers.get("comment") != record["commit"]:
            raise ValueError("Kater archive revision differs from the app")
        for path in ("LICENSE", "NOTICE.md", "scripts/testflight.py", "testflight.yml"):
            source.getmember("Kater/" + path)
        inputs = folder / "Inputs"
        for root in ("Sources", "Config", "Tests"):
            for path in (inputs / root).rglob("*"):
                if not path.is_file():
                    continue
                relative = path.relative_to(inputs).as_posix()
                expected = source.extractfile("Kater/" + relative).read()
                # The hybrid recipe removes the encryption answer from both distribution plists.
                if (inputs / "NativeEvidence").is_dir() and relative in (
                        "Config/Distribution.plist", "Config/DistributionMobile.plist"):
                    import plistlib
                    info = plistlib.loads(expected)
                    info.pop("ITSAppUsesNonExemptEncryption", None)
                    expected = plistlib.dumps(info)
                if expected != path.read_bytes():
                    raise ValueError("Source differs from frozen input " + relative)
        for name in ("project.yml", "testflight.yml", "testflight-lgpl.yml", "LICENSE"):
            frozen = inputs / name
            if frozen.exists() and source.extractfile("Kater/" + name).read() != frozen.read_bytes():
                raise ValueError("Source differs from build specification " + name)
    return record
