"""Open a local Kater release on a dedicated, reusable simulator."""
import argparse
import json
import os
from pathlib import Path
import plistlib
import subprocess

from simulators import destination, output, sim


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("device", choices=["phone", "pad", "tv"])
    parser.add_argument("--revision", default="HEAD", help="Git revision with a local simulator snapshot.")
    parser.add_argument("--headless", action="store_true", help="Launch without opening the Simulator window.")
    args = parser.parse_args()
    os.chdir(Path(__file__).resolve().parents[1])
    commit = output("git", "rev-parse", "--verify", "--end-of-options", args.revision + "^{commit}")
    snapshot = Path(".local/releases") / output("git", "rev-parse", "--short", commit)
    platform, sdk = ("tvOS", "appletvsimulator") if args.device == "tv" else ("iOS", "iphonesimulator")
    app = snapshot / "Simulator" / platform / "Kater.app"
    previous = app.with_name("Player.app")
    if not app.is_dir() and previous.is_dir():
        app = previous
    if not app.is_dir():
        raise SystemExit(f"Missing {app}. Build the revision with python3 scripts/snapshot-mac.py --simulators.")
    info = plistlib.loads((app / "Info.plist").read_bytes())
    if (info["DTPlatformName"] != sdk or info["CFBundleIdentifier"] != "cloud.kater.player"
            or info["PlayerRevision"] != commit[:12] or (snapshot / "REVISION").read_text().strip() != commit):
        raise SystemExit("Incorrect platform, bundle or revision in the local snapshot.")
    subprocess.run(["codesign", "--verify", "--strict", app], check=True)

    runtime, model = destination(args.device, platform)
    name = "Kater Preview " + model["name"]
    state = Path(".local/previews") / (args.device + "-" + runtime["identifier"])
    state.parent.mkdir(parents=True, exist_ok=True)
    saved = state.read_text().strip() if state.is_file() else None
    devices = json.loads(sim("list", "devices", "available", "-j"))["devices"].get(runtime["identifier"], [])
    names = (name, "Player Preview " + model["name"])
    device = next((d["udid"] for d in devices if d["udid"] == saved and d["name"] in names), None)
    if not device:
        device = sim("create", name, model["identifier"], runtime["identifier"])
        state.write_text(device + "\n")
    print(f"{name} · {runtime['name']} · build {info['CFBundleVersion']} · {device}", flush=True)
    sim("bootstatus", device, "-b")
    if not args.headless:
        developer = Path(os.environ.get("DEVELOPER_DIR") or output("xcode-select", "--print-path"))
        subprocess.run(["open", developer / "Applications/Simulator.app"], check=True)
    identifier = info["CFBundleIdentifier"]
    current = subprocess.run(["xcrun", "simctl", "get_app_container", device, identifier, "app"],
                             text=True, capture_output=True)
    installed = Path(current.stdout.strip()) / "Info.plist" if current.returncode == 0 else None
    if not installed or not installed.is_file() or plistlib.loads(installed.read_bytes()).get("PlayerRevision") != commit[:12]:
        sim("install", device, app.resolve())
    print(sim("launch", device, identifier))


if __name__ == "__main__":
    main()
