"""Run Kater's Apple checks manually in disposable, offline Tart guests.

Install the reviewed launcher outside any checkout. Only public Git objects,
pinned public dependencies and XcodeGen cross into the guest.
"""
import argparse
import contextlib
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import signal
import socket
import subprocess
import tempfile
import time
import urllib.request
import uuid

REPO = "SebastianKater-Wegscheider/Kater"
REMOTE = f"https://github.com/{REPO}.git"
ROOT = Path.home() / "Library/Application Support/KaterCI"
IMAGE = ("ghcr.io/cirruslabs/macos-tahoe-xcode@sha256:"
         "f8315a2f627daf64ab2c4e11d29a4d267953902a16151ee28fcdd7185927c317")
PACKAGES = {
    "MPVUI-1f157a3d": "LePips/MPVUI",
    "PathWorks-1a77cee4": "RuiNelson/PathWorks.git",
    "SwiftSMB-238a8aeb": "RuiNelson/SwiftSMB.git",
}
ARTIFACT = "https___github_com_LePips_MPVUI_releases_download_0_11_0_Libmpv_xcframework_zip"
DIGEST = "e7a35bbc4bdf753b11724a6295130dad5757c867ce4a6732a80b19bdf8028eb5"
# macOS also lists interface-scoped IPv6 placeholders on the guest's utun devices.
# The NIC has no bridge. Reject any other default route before checkout.
OFFLINE_CHECK = """routes="$(/usr/sbin/netstat -nr)"
awk '$1 == "Destination" {seen=1}
     $1 == "default" && $2 == "fe80::%" $4 && $3 ~ /I/ && $4 ~ /^utun[0-9]+$/ {next}
     $1 == "default" || $1 == "0.0.0.0/0" || $1 == "::/0" {bad=1}
     END {exit (!seen || bad)}' <<<"$routes" || { echo "Unexpected routing table"; exit 1; }
"""
PRELUDE = """set -euo pipefail
export PATH="$HOME/kater-ci/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
cd "$HOME/kater-ci/source"
export DEVELOPER_DIR="$(xcode-select -p)"
xcodebuild -version | grep -Fx 'Xcode 27.2'
"""
JOBS = {
    "swift": (35, """export GIT_ALLOW_PROTOCOL=file GIT_CONFIG_COUNT=1
export GIT_CONFIG_KEY_0="url.file://$HOME/kater-ci/libsmb2.insteadOf"
export GIT_CONFIG_VALUE_0=https://github.com/RuiNelson/libsmb2-SwiftSMB
swift package resolve --force-resolved-versions
scripts/check-ios15-core.sh
scripts/test.sh --jobs 3
python3 scripts/check-files.py
scripts/build-mac.sh release
codesign --verify --deep --strict .local/Kater.app
git diff --exit-code -- Package.resolved
"""),
    "archives": (45, """xcodegen --version
python3 scripts/testflight.py --av-only
python3 scripts/internal_beta.py --av-only .local/testflight/20*T*Z
scripts/check-touch.sh
"""),
}


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def public(path):
    with urllib.request.urlopen(f"https://api.github.com/repos/{REPO}/{path}", timeout=30) as reply:
        return json.load(reply)


def validate_pr(pr, sha, base):
    require(pr["state"] == "open" and pr["base"]["ref"] == "main"
            and pr["base"]["repo"]["full_name"] == REPO
            and (pr["head"]["repo"] or {}).get("full_name") == REPO
            and pr["head"]["ref"].startswith("codex/")
            and pr["head"]["sha"] == sha and pr["base"]["sha"] == base,
            "Expected an open Kater topic PR at the reviewed head and current main")


def git(cwd, *args, raw=False):
    env = dict(PATH="/usr/bin:/bin", HOME=str(cwd), GIT_CONFIG_GLOBAL="/dev/null",
               GIT_CONFIG_NOSYSTEM="1", GIT_TERMINAL_PROMPT="0", LC_ALL="C")
    output = subprocess.check_output(["/usr/bin/git", "-c", "core.logAllRefUpdates=false", *args],
                                     cwd=cwd, env=env, timeout=300)
    return output if raw else output.decode().strip()


# Only ordinary documentation and its previews qualify. Keep source companion
# inputs (scripts/source_pack.py) on the archive path even when they are Markdown.
ROOT_DOCS = {b"AGENTS.md", b"ALPHA.md", b"CONTRIBUTING.md", b"MANIFESTO.md",
             b"README.md", b"ROADMAP.md", b"SECURITY.md", b".github/PULL_REQUEST_TEMPLATE.md"}
PACKAGED_DOCS = {b"docs/LGPL-BUILD.md", b"docs/HYBRID-TESTFLIGHT.md",
                 b"docs/NATIVE-FROM-SOURCE.md", b"docs/RELINKING.md"}


def documentation_only(source, base, sha):
    # Treat a move as a deletion and an addition so both paths and modes count.
    diff = git(source, "diff-tree", "-r", "--raw", "--no-commit-id", "--no-renames",
               "--ignore-submodules=none", "-z", base, sha, "--", raw=True)
    if not diff:
        return False
    fields = diff.split(b"\0")
    require(fields.pop() == b"" and len(fields) % 2 == 0, "Incomplete Git diff")
    for header, path in zip(fields[::2], fields[1::2]):
        old, new, _, _, status = header.split()
        if (old, new, status) not in {(b":000000", b"100644", b"A"),
                                      (b":100644", b"100644", b"M"),
                                      (b":100644", b"000000", b"D")}:
            return False
        if path in ROOT_DOCS:
            continue
        if path in PACKAGED_DOCS or not re.fullmatch(
                rb"(docs|design)/([A-Za-z0-9_-][A-Za-z0-9_. -]*/)*"
                rb"[A-Za-z0-9_-][A-Za-z0-9_. -]*\.(md|png|jpe?g|gif|svg)", path):
            return False
    return True


def snapshot(folder, number, sha):
    # No worktree, checkout, local Git config, submodules or PR hooks on the host.
    source = folder / "source"
    source.mkdir()
    git(source, "init", "-q", "--template=")
    ref = f"refs/pull/{number}/head" if number else "refs/heads/main"
    git(source, "fetch", "-q", "--no-tags", REMOTE, ref, "refs/heads/main")
    require(git(source, "rev-parse", "FETCH_HEAD") == sha, "Reviewed commit changed")
    base = git(source, "ls-remote", "--refs", REMOTE, "refs/heads/main").split()[0]
    git(source, "merge-base", "--is-ancestor", base, sha)
    git(source, "update-ref", "--no-deref", "HEAD", sha)
    if number:
        validate_pr(public(f"pulls/{number}"), sha, base)
    else:
        require(sha == base, "Expected current main")
    return base


def dependencies(folder):
    # Recreate public mirrors. An existing SwiftPM cache may contain private Git config.
    dest = folder / "repositories"
    dest.mkdir()
    for name, repo in PACKAGES.items():
        git(dest, "clone", "--quiet", "--mirror", f"https://github.com/{repo}", name)
    git(folder, "clone", "--quiet", "--mirror", "https://github.com/RuiNelson/libsmb2-SwiftSMB", "libsmb2")
    artifact = Path.home() / "Library/Caches/org.swift.swiftpm/artifacts" / ARTIFACT
    shutil.copyfile(artifact, folder / ARTIFACT)
    with (folder / ARTIFACT).open("rb") as stream:
        require(hashlib.file_digest(stream, "sha256").hexdigest() == DIGEST, "Unexpected MPVUI archive")


def bundle(folder, swift):
    if swift:
        dependencies(folder)
    else:
        presets = ROOT / "share/xcodegen/SettingPresets"
        for path in ["base", "Configs/debug", "Configs/release", "Platforms/iOS",
                     "Platforms/tvOS", "Platforms/macOS"]:
            require((presets / f"{path}.yml").is_file(), "Missing XcodeGen settings")
        (folder / "bin").mkdir()
        shutil.copyfile(ROOT / "bin/xcodegen", folder / "bin/xcodegen")
        (folder / "bin/xcodegen").chmod(0o755)
        shutil.copytree(presets, folder / "share/xcodegen/SettingPresets", symlinks=True)
    payload = folder.parent / ("swift" if swift else "archives")
    payload.mkdir()
    archive = payload / "input.tar"
    paths = ["repositories", "libsmb2", ARTIFACT] if swift else ["bin", "share/xcodegen"]
    subprocess.run(["/usr/bin/tar", "-cf", archive, "source/.git", *paths],
                   cwd=folder, env={"COPYFILE_DISABLE": "1"}, check=True, timeout=120)
    image = payload.with_suffix(".iso")
    subprocess.run(["/usr/bin/hdiutil", "makehybrid", "-iso", "-joliet",
                    "-default-volume-name", "KATER", "-o", image, payload],
                   check=True, timeout=120)
    return image


def tart(*args):
    return [str(ROOT / "bin/tart"), *args]


@contextlib.contextmanager
def guest(log, image):
    name = "kater-check-" + uuid.uuid4().hex
    # The other end stays here with no network bridge or forwarding.
    nic, sink = socket.socketpair(socket.AF_UNIX, socket.SOCK_DGRAM)
    with nic, sink:
        subprocess.run(tart("clone", IMAGE, name), check=True, timeout=900)
        try:
            subprocess.run(tart("set", name, "--cpu", "8", "--memory", "16384"), check=True, timeout=30)
            cmd = tart("run", name, "--no-graphics", "--no-audio", "--no-usb-accessories",
                       "--no-clipboard", "--net-fd", str(nic.fileno()), "--disk", f"{image}:ro")
            process = subprocess.Popen(cmd, pass_fds=(nic.fileno(),), stdin=subprocess.DEVNULL,
                                       stdout=log, stderr=subprocess.STDOUT)
            try:
                limit = time.monotonic() + 180
                while process.poll() is None and time.monotonic() < limit:
                    try:
                        probe = subprocess.run(tart("exec", name, "/bin/bash", "-c", "exit 37"),
                                               stdout=log, stderr=subprocess.STDOUT, timeout=8)
                        if probe.returncode == 37:
                            yield name
                            return
                    except subprocess.TimeoutExpired:
                        pass
                    time.sleep(2)
                raise RuntimeError("Guest agent unavailable or did not propagate failure")
            finally:
                if process.poll() is None:
                    subprocess.run(tart("stop", name, "--timeout", "15"), timeout=45,
                                   stdout=log, stderr=subprocess.STDOUT)
                process.wait(timeout=30)
        finally:
            subprocess.run(tart("delete", name), check=True, timeout=60)


def execute(name, log, command, timeout):
    marker = "kater-finished-" + uuid.uuid4().hex
    before = log.tell()
    command += f"\necho {marker}\n"
    subprocess.run(tart("exec", name, "/bin/bash", "-c", command),
                   check=True, stdin=subprocess.DEVNULL, stdout=log,
                   stderr=subprocess.STDOUT, timeout=timeout)
    # A transport disconnect can end the stream before the guest returns its exit code.
    tail = os.pread(log.fileno(), 4096, max(before, log.tell() - 4096))
    require(marker.encode() in tail.splitlines(), "Incomplete guest command")


def run_job(folder, name, sha):
    image = bundle(folder, name == "swift")
    minutes, script = JOBS[name]
    setup = "set -euo pipefail\n" + OFFLINE_CHECK + """
mkdir "$HOME/kater-ci"
cd "$HOME/kater-ci"
for i in {1..30}; do
    if test -f /Volumes/KATER/input.tar; then break; fi
    sleep 1
done
tar -xf /Volumes/KATER/input.tar
cd source
git checkout -q --detach """ + sha + """
test "$(git rev-parse HEAD)" = """ + sha + """
test -z "$(git status --porcelain)"
"""
    if name == "swift":
        setup += f"""mkdir .build
mv ../repositories .build/
cache="$HOME/Library/Caches/org.swift.swiftpm/artifacts"
mkdir -p "$cache"
cp ../{ARTIFACT} "$cache/"
"""
    else:
        # testflight.py redirects Xcode errors to guest files that disappear on teardown.
        script = """trap 'for f in .local/testflight/*/*.log; do
    if test -f "$f"; then
        grep -m 10 -E "error:|ARCHIVE FAILED" "$f" | cut -c1-512 || true
    fi
done' ERR
""" + script
    logfile = ROOT / f"{sha[:12]}-{name}-{time.time_ns()}.log"
    print(f"{name} · {logfile.name}", flush=True)
    with logfile.open("x+b", buffering=0) as log, guest(log, image) as vm:
        execute(vm, log, setup, 360)
        execute(vm, log, PRELUDE + script, minutes * 60)


def check_current(folder, number, sha, base):
    current = git(folder, "ls-remote", "--refs", REMOTE, "refs/heads/main").split()[0]
    require(current == base, "main changed during the run")
    if number:
        validate_pr(public(f"pulls/{number}"), sha, base)


@contextlib.contextmanager
def vm_lock():
    with (ROOT / "lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        yield


def check(folder, number, sha, publish):
    base = snapshot(folder, number, sha)
    skip = bool(number) and documentation_only(folder / "source", base, sha)
    with contextlib.nullcontext() if skip else vm_lock():
        report_jobs(folder, number, sha, base, publish, skip)


def report_jobs(folder, number, sha, base, publish, skip):
    reporter = None
    if publish:
        require(number and Path(__file__).resolve().parent == ROOT,
                "Publishing requires the installed launcher and a reviewed PR")
        from kater_check_app import Reporter
        reporter = Reporter(ROOT, REPO, sha)
    failed = []
    for name in JOBS:
        check_current(folder, number, sha, base)
        run_id = reporter.start(name) if reporter else None
        result = "cancelled"
        try:
            if not skip:
                try:
                    run_job(folder, name, sha)
                except (subprocess.SubprocessError, RuntimeError, OSError) as exc:
                    print(f"{name} failed ({type(exc).__name__})", flush=True)
                    failed.append(name)
            check_current(folder, number, sha, base)
            result = "skipped" if skip else "success"
            if name in failed:
                result = "failure"
        finally:
            if reporter:
                reporter.finish(name, run_id, result)
        print(f"{name} · {result}", flush=True)
    require(not failed, "Failed checks: " + ", ".join(failed))


def interrupted(signum, frame):
    raise KeyboardInterrupt


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--pr", type=int)
    source.add_argument("--main", action="store_true", help="Local validation of current main only")
    parser.add_argument("--head", required=True, help="Full reviewed commit SHA")
    parser.add_argument("--publish", action="store_true", help="Report both results to the PR via GitHub App")
    args = parser.parse_args()
    if not re.fullmatch("[0-9a-f]{40}", args.head) or (args.pr is not None and args.pr < 1):
        parser.error("Provide a full lowercase commit SHA and a valid target")
    if args.publish and not args.pr:
        parser.error("Only PR checks can be published")
    os.umask(0o077)
    ROOT.mkdir(mode=0o700, parents=True, exist_ok=True)
    require(ROOT.stat().st_uid == os.getuid() and not ROOT.stat().st_mode & 0o077, "Private directory required")
    os.chdir(ROOT)
    os.environ.update(TART_HOME=str(ROOT / "tart-data"), TART_NO_AUTO_PRUNE="1", TART_NO_TELEMETRY="1")
    signal.signal(signal.SIGTERM, interrupted)
    with tempfile.TemporaryDirectory(dir=ROOT) as temp:
        folder = Path(temp) / "input"
        folder.mkdir()
        check(folder, args.pr, args.head, args.publish)


if __name__ == "__main__":
    main()
