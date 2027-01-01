#!/usr/bin/env python3
"""Build a signed, local Kater Test from this checkout and reviewed hybrid inputs."""
import argparse
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
NAME = "Kater Test"
TEST = "cloud.kater.player.test"
LEGACY = "cloud.kater.player.mobiletests.xctrunner"
SHELF = TEST + ".topshelf"
MOBILE = ("KaterMobile", "generic/platform=iOS", "-iphoneos")
TARGETS = {
    "iphone": MOBILE,
    "ipad": MOBILE,
    "tv": ("KaterTV", "generic/platform=tvOS", "-appletvos"),
    "mac": ("KaterMac", "platform=macOS", ""),
}
DEVICE_TYPES = {"iphone": "iPhone", "ipad": "iPad", "tv": "appleTV"}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def read(path):
    return plistlib.loads(path.read_bytes())


def identity(platform, legacy):
    return LEGACY if legacy and platform in ("iphone", "ipad") else TEST


def prepare(folder, inputs, limit=None):
    if limit is not None:
        require(type(limit) is int and limit in (64, 80, 96, 112, 128, 160, 192, 224, 256, 320),
                "Invalid droppedNeedleMaxKbps")
    for name in ("Sources", "Tests", "Config", "LICENSE", "project.yml", "testflight.yml",
                 "testflight-lgpl.yml", "kater-test.yml"):
        source = ROOT / name
        if source.is_dir():
            shutil.copytree(source, folder / name)
        else:
            shutil.copyfile(source, folder / name)
    for name in ("MPVUI", "SwiftSMB", "PlayerNotices.txt"):
        source = inputs / name
        if source.is_dir():
            shutil.copytree(source, folder / name, symlinks=True)
        else:
            shutil.copyfile(source, folder / name)
    config = folder / "Config"
    mac = read(config / "DistributionMac.entitlements")
    mac.update(read(config / "CloudDevelopment.entitlements"))
    (config / "TestMac.entitlements").write_bytes(plistlib.dumps(mac))
    for path in [*config.glob("Distribution*.plist"), config / "TopShelf.plist"]:
        info = read(path)
        info["CFBundleDisplayName"] = NAME
        if path.name != "TopShelf.plist":
            if limit is not None:
                info["KaterDroppedNeedleMaxKbps"] = limit
            info["CFBundleURLTypes"] = [{"CFBundleURLName": TEST + ".catalogue",
                                         "CFBundleURLSchemes": ["kater-test"]}]
        path.write_bytes(plistlib.dumps(info))
    (config / "TV.xcassets").rename(config / "TVTest.xcassets")
    project = folder / "project.yml"
    spec = project.read_text().replace("Config/Kater.icon", "Config/KaterTest.icon")
    project.write_text(spec.replace("Config/TV.xcassets", "Config/TVTest.xcassets"))
    subprocess.run(["xcrun", "swift", ROOT / "scripts/icon.swift", "--test"], cwd=folder, check=True)
    subprocess.run(["xcodegen", "generate", "--spec", "kater-test.yml"], cwd=folder, check=True)


def build(folder, platform, team, bundle, version, number):
    scheme, destination, suffix = TARGETS[platform]
    derived = folder / "DerivedData"
    revision = subprocess.check_output(["git", "rev-parse", "--short=12", "HEAD"], cwd=ROOT, text=True).strip()
    args = ["xcodebuild", "-project", "KaterTest.xcodeproj", "-scheme", scheme,
            "-configuration", "Debug", "-destination", destination, "-derivedDataPath", derived,
            "-jobs", "3", "-allowProvisioningUpdates", "CODE_SIGN_IDENTITY=Apple Development",
            f"DEVELOPMENT_TEAM={team}", f"KATER_MOBILE_TEST_ID={bundle}",
            f"KATER_REVISION={revision}", "COMPILER_INDEX_STORE_ENABLE=NO", "ENABLE_DEBUG_DYLIB=NO",
            "SWIFT_EMIT_LOC_STRINGS=YES", "DEBUG_INFORMATION_FORMAT=dwarf", "ONLY_ACTIVE_ARCH=YES"]
    args += [f"MARKETING_VERSION={version}", f"CURRENT_PROJECT_VERSION={number}"]
    subprocess.run([*args, "build"], cwd=folder, check=True)
    subprocess.run([sys.executable, ROOT / "scripts/check-localizations.py", derived / "Build/Intermediates.noindex"],
                   check=True)
    return derived / f"Build/Products/Debug{suffix}" / (NAME + ".app")


def check_identity(info, rights, platform, bundle, team, extension=False):
    expected = SHELF if extension else bundle
    require(bundle in ({TEST, LEGACY} if platform in ("iphone", "ipad") else {TEST}),
            "Refusing an unknown app identifier")
    require(info.get("CFBundleIdentifier") == expected and info.get("CFBundleDisplayName") == NAME,
            "Expected Kater Test")
    prefix = "com.apple." if platform == "mac" else ""
    require(rights.get(prefix + "application-identifier") == team + "." + expected
            and rights.get("com.apple.developer.team-identifier") == team,
            "Wrong signed app or team")
    groups = ["group." + SHELF] if platform == "tv" else []
    require(rights.get("com.apple.security.application-groups", []) == groups, "Unexpected app groups")
    if extension:
        require(platform == "tv" and info.get("KaterShelfGroup") == groups[0], "Wrong Top Shelf group")
        return
    require([scheme for entry in info.get("CFBundleURLTypes", []) for scheme in entry["CFBundleURLSchemes"]]
            == ["kater-test"], "Unexpected app links")
    require(rights.get("com.apple.developer.icloud-container-environment") == "Development"
            and rights.get("com.apple.developer.icloud-container-identifiers") == ["iCloud.cloud.kater.player"]
            and rights.get("com.apple.developer.icloud-services") == ["CloudKit"],
            "Expected CloudKit Development")
    if platform == "mac":
        require(rights.get("com.apple.security.app-sandbox") is True, "Missing Mac sandbox")
    if platform in ("iphone", "ipad"):
        require(info["CFBundleIcons"]["CFBundlePrimaryIcon"]["CFBundleIconName"] == "KaterTest",
                "Unexpected test icon")


def verify(app, platform, bundle, team, version=None, number=None):
    subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)
    contents = app / "Contents" if platform == "mac" else app
    info = read(contents / "Info.plist")
    actual = info["CFBundleShortVersionString"], info["CFBundleVersion"]
    require(all(actual) and (not version or actual == (version, number)), "Wrong app version")
    extensions = list((contents / "PlugIns").glob("*.appex"))
    require(len(extensions) == int(platform == "tv"), "Unexpected extensions")
    for item in [app, *extensions]:
        metadata = info if item == app else read(item / "Info.plist")
        details = subprocess.check_output(["codesign", "-dvv", item], stderr=subprocess.STDOUT)
        require(b"Authority=Apple Development:" in details, "Expected Apple Development signing")
        rights = subprocess.check_output(["codesign", "-d", "--entitlements", ":-", item],
                                         stderr=subprocess.DEVNULL)
        check_identity(metadata, plistlib.loads(rights), platform, bundle, team, item != app)
        require((metadata["CFBundleShortVersionString"], metadata["CFBundleVersion"]) == actual,
                "Mismatched extension version")
    binary = contents / "MacOS" if platform == "mac" else contents
    links = subprocess.check_output(["xcrun", "otool", "-L", binary / info["CFBundleExecutable"]], text=True)
    for name in ("Libmpv", "libsmb2"):
        require((contents / f"Frameworks/{name}.framework").is_dir() and f"{name}.framework/" in links,
                f"Missing hybrid component {name}")
    return actual


def device(*args):
    with tempfile.TemporaryDirectory() as work:
        output = Path(work) / "result.json"
        subprocess.run(["xcrun", "devicectl", *args, "--quiet", "--timeout", "150",
                        "--json-output", output], check=True)
        return json.loads(output.read_text())["result"]


def select_device(platform, selector):
    devices = device("list", "devices")["devices"]
    matches = [d["identifier"] for d in devices
               if d["hardwareProperties"]["deviceType"] == DEVICE_TYPES[platform]
               and d["connectionProperties"].get("pairingState") == "paired"
               and d["connectionProperties"].get("transportType") not in (None, "sameMachine")
               and (not selector or selector == d["identifier"])]
    require(len(matches) == 1, f"Expected one paired {platform}. Check devicectl list devices and --device.")
    return matches[0]


def applications(target):
    apps = device("device", "info", "apps", "--device", target, "--include-default-apps",
                  "--include-container-paths", "--include-app-group-identifiers")["apps"]
    return {item["bundleIdentifier"]: item for item in apps if item["bundleIdentifier"].startswith("cloud.kater.")}


def existing(app):
    require(app.get("builtByDeveloper") is True and app.get("name") == NAME,
            "Refusing to replace an unexpected installation")


def install_device(app, target, bundle, actual):
    require(bundle in (TEST, LEGACY), "Refusing to install a regular app")
    before = applications(target)
    if bundle in before:
        existing(before[bundle])
    device("device", "install", "app", "--device", target, app)
    after = applications(target)
    for key in before.keys() - {bundle}:
        for field in ("version", "bundleVersion", "url", "dataContainerPath"):
            require(before[key].get(field) == after[key].get(field), "Another installation changed")
    installed = after[bundle]
    existing(installed)
    require((installed["version"], installed["bundleVersion"]) == actual, "Device version mismatch")
    # iOS can move the updated app's container. Its path is not a data identifier.
    if installed.get("appGroupIdentifiers"):
        require(installed["appGroupIdentifiers"] == ["group." + SHELF], "Unexpected installed group")
    print("Verified installation. Launching Kater Test.")
    device("device", "process", "launch", "--device", target, "--terminate-existing", bundle)


def install_mac(app, team, actual):
    target = Path.home() / "Applications" / (NAME + ".app")
    target.parent.mkdir(exist_ok=True)
    require(not target.is_symlink(), "Refusing to replace a symlink")
    if target.exists():
        verify(target, "mac", TEST, team)
        running = subprocess.check_output(["ps", "-axww", "-o", "comm="], text=True)
        require(str(target / "Contents/MacOS" / NAME) not in running.splitlines(), "Quit Kater Test first")
    with tempfile.TemporaryDirectory(dir=target.parent) as temp:
        staged = Path(temp) / target.name
        backup = Path(temp) / "previous.app"
        subprocess.run(["ditto", app, staged], check=True)
        verify(staged, "mac", TEST, team, *actual)
        if target.exists():
            target.rename(backup)
        try:
            staged.rename(target)
        except OSError:
            if backup.exists():
                backup.rename(target)
            raise
    subprocess.run(["open", target], check=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("platform", choices=TARGETS)
    parser.add_argument("--install", action="store_true", help="Update and open Kater Test after verification")
    parser.add_argument("--device", help="CoreDevice identifier when multiple devices are paired")
    parser.add_argument("--version")
    parser.add_argument("--build")
    args = parser.parse_args()
    # Keep a system-wide Command Line Tools selection untouched.
    developer = "/Applications/Xcode.app/Contents/Developer"
    if Path(developer).is_dir():
        os.environ.setdefault("DEVELOPER_DIR", developer)
    config = json.loads((ROOT / ".local/kater-test.json").read_text())
    team = config["team"]
    require(re.fullmatch("[A-Z0-9]{10}", team), "Invalid development team")
    if args.version is None and args.build is None:
        project = (ROOT / "project.yml").read_text()
        args.version = re.search(r'(?m)^\s+MARKETING_VERSION: "?([0-9.]+)', project)[1]
        args.build = re.search(r'(?m)^\s+CURRENT_PROJECT_VERSION: "?([0-9.]+)', project)[1]
    require(all(re.fullmatch(r"[0-9]+(?:[.][0-9]+){0,2}", part or "")
                for part in (args.version, args.build)), "Supply a numeric --version and --build")
    require(not args.device or args.platform != "mac", "Mac builds target this computer")
    bundle = identity(args.platform, config.get("legacyMobile") is True)
    target = select_device(args.platform, args.device) if args.install and args.platform != "mac" else None
    with tempfile.TemporaryDirectory(dir=ROOT / ".local") as temp:
        folder = Path(temp)
        prepare(folder, ROOT / config["inputs"], config.get("droppedNeedleMaxKbps"))
        app = build(folder, args.platform, team, bundle, args.version, args.build)
        contents = app / "Contents" if args.platform == "mac" else app
        require(read(contents / "Info.plist").get("KaterDroppedNeedleMaxKbps") == config.get("droppedNeedleMaxKbps"),
                "Unexpected DroppedNeedle quality preference")
        actual = verify(app, args.platform, bundle, team, args.version, args.build)
        print(f"Verified {NAME} {actual[0]} ({actual[1]}) for {args.platform}")
        if args.install:
            if args.platform == "mac":
                install_mac(app, team, actual)
            else:
                install_device(app, target, bundle, actual)


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as error:
        sys.exit(f"Kater Test stopped after {error.cmd[0]} exited with code {error.returncode}")
    except (ValueError, KeyError, OSError) as error:
        sys.exit(f"Kater Test stopped: {error}")
