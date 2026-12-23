#!/usr/bin/env python3
"""Install the local release in ~/Applications and keep a single Dock shortcut."""
import argparse
import filecmp
import os
from pathlib import Path
import plistlib
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]
BUNDLE_ID = "cloud.kater.player.mac"
REGISTER = Path("/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister")


def verify(app):
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    if info.get("CFBundleIdentifier") != BUNDLE_ID or info.get("CFBundleExecutable") != "Kater":
        raise SystemExit(f"Unexpected application at {app}")
    subprocess.run(["codesign", "--verify", "--strict", app], check=True)


def install(source, target):
    verify(source)
    icon = Path("Contents/Resources/Kater.icns")
    icon_changed = True
    if target.is_symlink():
        raise SystemExit(f"Refusing to replace a symlink at {target}")
    if target.exists():
        verify(target)
        if subprocess.run(["diff", "-qr", source, target], stdout=subprocess.DEVNULL).returncode == 0:
            return False
        # A simulator can have a separate Kater process running at the same time.
        executable = target.resolve() / "Contents/MacOS/Kater"
        running = subprocess.check_output(["ps", "-axww", "-o", "comm="], text=True)
        if str(executable) in running.splitlines():
            raise SystemExit("Quit Kater, then run scripts/install-mac.py --built.")
        icon_changed = not (target / icon).is_file() or not filecmp.cmp(source / icon, target / icon, shallow=False)
    target.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=target.parent) as folder:
        staged = Path(folder) / target.name
        previous = Path(folder) / "previous.app"
        subprocess.run(["ditto", source, staged], check=True)
        verify(staged)
        if target.exists():
            target.rename(previous)
        try:
            staged.rename(target)
        except OSError:
            if previous.exists():
                previous.rename(target)
            raise
    # ditto preserves timestamps. A replacement at the same path can keep the old Dock icon.
    os.utime(target)
    if REGISTER.is_file():
        subprocess.run([REGISTER, "-f", target], check=True)
    return icon_changed


def pin(app):
    dock = plistlib.loads(subprocess.check_output(["defaults", "export", "com.apple.dock", "-"]))
    for tile in dock.get("persistent-apps", []):
        data = tile.get("tile-data", {})
        url = data.get("file-data", {}).get("_CFURLString", "")
        if data.get("bundle-identifier") == BUNDLE_ID or url.rstrip("/") == app.as_uri():
            return False
    tile = {
        "tile-type": "file-tile",
        "tile-data": {
            "file-data": {"_CFURLString": app.as_uri() + "/", "_CFURLStringType": 15},
            "file-label": "Kater", "bundle-identifier": BUNDLE_ID, "file-type": 41,
        },
    }
    xml = plistlib.dumps(tile).decode()
    entry = xml[xml.index("<dict>"):xml.rindex("</dict>") + len("</dict>")]
    subprocess.run(["defaults", "write", "com.apple.dock", "persistent-apps", "-array-add", entry], check=True)
    return True


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--built", action="store_true", help="Install the existing .local/Kater.app without rebuilding.")
    args = parser.parse_args()
    if (ROOT / ".local/kater-test.json").exists():
        parser.error("Personal devices use python3 scripts/kater_test.py mac --install")
    if not args.built:
        subprocess.run([ROOT / "scripts/build-mac.sh", "release"], check=True)
    app = Path.home() / "Applications/Kater.app"
    icon_changed = install(ROOT / ".local/Kater.app", app)
    if pin(app) or icon_changed:
        subprocess.run(["killall", "-u", os.environ["USER"], "Dock"], check=True)
    subprocess.run(["open", app], check=True)
