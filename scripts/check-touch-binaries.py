"""Inspect a built device app without modifying it. Require both native clients by default."""
import argparse
from pathlib import Path
import plistlib
import re
import subprocess


def output(tool, *args):
    return subprocess.check_output(["xcrun", tool, *args], text=True).strip()


def version(value):
    numbers = list(map(int, value.split(".")))
    return tuple(numbers + [0] * (3 - len(numbers)))


def inspect(app, mode, *, mobile=False):
    failures = []
    expected = {"hybrid": {"Libmpv", "libsmb2"}, "smb": {"libsmb2"}, "av": set()}[mode]
    info = plistlib.loads((app / "Info.plist").read_bytes())
    if 1 not in info.get("UIDeviceFamily", []):
        failures.append("No iPhone/iPod device family")
    features = info.get("UIRequiredDeviceCapabilities", [])
    if set(features) - {"arm64"} or isinstance(features, dict) and features.get("arm64") is False:
        failures.append(f"Review device capabilities {features}")
    if version(info["MinimumOSVersion"]) > (15, 0, 0):
        failures.append("App requires iOS " + info["MinimumOSVersion"])

    main = app / info["CFBundleExecutable"]
    runtimes = {app / "Frameworks" / (name + ".framework") / name: minimum
                for name, minimum in (("KaterCompact", "15.0"), ("KaterModern", "26.0"))} if mobile else {}
    if mobile and (sorted(info["UIDeviceFamily"]) != [1, 2] or info["MinimumOSVersion"] != "15.0"):
        failures.append("Expected iOS 15.0 and both mobile device families")
    binaries = [main, *app.rglob("*.dylib")]
    for framework in sorted(app.rglob("*.framework")):
        plist = plistlib.loads((framework / "Info.plist").read_bytes())
        binaries.append(framework / plist["CFBundleExecutable"])
        if binaries[-1] in runtimes:
            if plist.get("MinimumOSVersion") != runtimes[binaries[-1]]:
                failures.append(framework.name + " has the wrong interface minimum")
        elif version(plist.get("MinimumOSVersion", "0")) > (15, 0, 0):
            failures.append(framework.name + " plist requires iOS " + plist["MinimumOSVersion"])

    if not runtimes.keys() <= set(binaries):
        failures.append("Missing a mobile interface")
    links = set()
    native = {"Libmpv", "libsmb2"}
    for binary in binaries:
        if "arm64" not in output("lipo", "-archs", binary).split():
            failures.append(binary.name + " lacks arm64")
            continue
        metadata = output("otool", "-arch", "arm64", "-l", binary)
        records = re.findall(r"cmd LC_BUILD_VERSION\s+cmdsize \d+\s+platform (\w+)\s+minos ([\d.]+)", metadata)
        if len(records) != 1 or records[0][0] not in ("2", "IOS"):
            failures.append(binary.name + " lacks an unambiguous iOS device minimum")
            continue
        minimum = records[0][1]
        print(binary.name, "arm64 iOS", minimum)
        if binary in runtimes:
            if minimum != runtimes[binary]:
                failures.append(binary.name + " has the wrong deployment target")
        elif version(minimum) > (15, 0, 0):
            failures.append(binary.name + " requires iOS " + minimum)
        imports = set()
        for link in re.findall(r"cmd LC_(?:LOAD|REEXPORT|LOAD_WEAK)_DYLIB\s+cmdsize \d+\s+name (\S+)", metadata):
            if link.startswith(("/System/Library/", "/usr/lib/", "@rpath/libswift")):
                continue
            candidates = [Path(link.replace("@loader_path", str(binary.parent))
                                 .replace("@executable_path", str(app)).replace("@rpath", str(root)))
                          for root in (app / "Frameworks", app)]
            if not any(path in binaries for path in candidates):
                failures.append(binary.name + " unresolved local import " + link)
            imports.add(Path(link).name)
            if any(path in runtimes for path in candidates):
                failures.append(binary.name + " links a runtime before OS selection")
        if binary in runtimes and imports & native != expected:
            failures.append(binary.name + " has the wrong native playback dependencies")
        if binary == main or binary.name == main.name + ".debug.dylib":
            links.update(imports)
    launcher = set() if mobile else expected
    if links & native != launcher or {b.name for b in binaries} & native != expected:
        failures.append(f"Expected embedded and linked libraries for {mode} build")
    if failures:
        raise SystemExit("\n".join(failures))
    print("Device minimums and embedded dependencies passed for", mode)


def inspect_inputs(directory):
    """Report each archive that needs recompiling before a hybrid link."""
    libraries = sorted(directory.glob("*.a"))
    if not libraries:
        raise SystemExit("No static link inputs")
    incompatible = []
    for path in libraries:
        members = sum(1 for line in output("ar", "-t", path).splitlines() if not line.startswith("__.SYMDEF"))
        if output("lipo", "-archs", path) != "arm64":
            raise SystemExit("Unexpected architecture in " + path.name)
        commands = output("otool", "-l", path)
        records = re.findall(r"cmd LC_BUILD_VERSION\s+cmdsize \d+\s+platform (\w+)\s+minos ([\d.]+)", commands)
        records += [("2", v) for v in re.findall(
            r"cmd LC_VERSION_MIN_IPHONEOS\s+cmdsize \d+\s+version ([\d.]+)", commands)]
        if len(records) != members or not records or any(os_name != "2" for os_name, _ in records):
            raise SystemExit("Missing or unexpected member metadata in " + path.name)
        latest = max((value for _, value in records), key=version)
        print(path.name, members, "objects, highest minimum", latest)
        if version(latest) > (15, 0, 0):
            incompatible.append(path.name)
    if incompatible:
        raise SystemExit(f"{len(incompatible)} of {len(libraries)} libraries require a rebuild")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("path", type=Path)
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--mobile", action="store_true", help="Check both isolated iOS interfaces and launcher")
    group.add_argument("--static", action="store_true", help="Inspect a LinkKit/ios/arm64 directory")
    parser.add_argument("--mode", choices=["hybrid", "av", "smb"], default="hybrid")
    args = parser.parse_args()
    if args.static:
        inspect_inputs(args.path)
    else:
        inspect(args.path.resolve(), args.mode, mobile=args.mobile)
