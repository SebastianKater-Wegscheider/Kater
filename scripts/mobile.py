"""Generate an unsigned dual-interface iOS development project in a new directory."""
import argparse
import json
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
MINIMUM = "15.0"
MODERN = "26.0"


def read_spec(filename):
    with tempfile.TemporaryDirectory() as temp:
        path = Path(temp) / "spec.json"
        subprocess.run(["xcodegen", "dump", "--spec", filename, "--type", "json", "--file", path],
                       cwd=ROOT, check=True)
        return json.loads(path.read_text())


def ios_target(kind, version, sources, settings, dependencies=()):
    return dict(type=kind, platform="iOS", deploymentTarget=version, sources=sources,
                settings={"base": settings}, dependencies=list(dependencies))


def runtime_resources(resources):
    # AppShortcuts.xcstrings requires iOS 17 and the target that emits the
    # intents metadata. The iOS 15 launcher has no App Intents of its own.
    launcher, modern = [], []
    for resource in resources:
        path = resource.get("path") if isinstance(resource, dict) else resource
        destination = modern if path == "Config/AppShortcuts.xcstrings" else launcher
        destination.append(resource)
    return launcher, modern


def add_native(spec, folder, inputs):
    """Reuse only private player inputs, never the staged app, settings or signature."""
    from touch_player import apply_patch

    targets = spec["targets"]
    spec["packages"] = {}
    for package in ("MPVUI", "SwiftSMB"):
        shutil.copytree(inputs / package, folder / package, symlinks=True)
        spec["packages"][package] = {"path": package}
    shutil.copyfile(inputs / "PlayerNotices.txt", folder / "PlayerNotices.txt")
    app = targets["KaterMobile"]
    app["sources"].append({"path": "PlayerNotices.txt", "buildPhase": "resources"})
    smb = dict(package="SwiftSMB", product="libsmb2")
    app["dependencies"].append(dict(smb, embed=True, link=False))
    app["dependencies"].append(dict(framework="MPVUI/Libmpv.xcframework", embed=True, link=False))

    # Only the compact session needs the iOS 15 synchronization backport.
    # Both use the same decoder. The modern session retains Observation.
    player = folder / "Sources/MPVPlayback"
    with tempfile.TemporaryDirectory() as temp:
        patched = Path(temp) / "Sources/MPVPlayback"
        shutil.copytree(player, patched)
        apply_patch(Path(temp), "touch-session.patch")
        shutil.copytree(patched, folder / "Sources/CompactPlayer")
    session = player / "MPVSession.swift"
    # MPVUI's backport supplies track times, Swift Concurrency owns deadlines.
    session.write_text("import typealias MPVUI.Duration\nimport struct _Concurrency.ContinuousClock\n"
                       + session.read_text())

    for name in ("Compact", "Modern"):
        core = targets[name + "Core"]
        settings = core["settings"]["base"]
        settings["SWIFT_ACTIVE_COMPILATION_CONDITIONS"] += " KATER_SMB"
        settings["SWIFT_INCLUDE_PATHS"] = '$(inherited) "$(SRCROOT)/SwiftSMB/Sources/libsmb2/include"'
        core["dependencies"].append(smb)
        runtime = targets["Kater" + name]
        runtime["sources"].append("Sources/CompactPlayer" if name == "Compact" else "Sources/MPVPlayback")
        runtime["dependencies"].extend([smb, dict(package="MPVUI", product="MPVUI")])
        settings = runtime["settings"]["base"]
        settings["SWIFT_ACTIVE_COMPILATION_CONDITIONS"] = settings["SWIFT_ACTIVE_COMPILATION_CONDITIONS"].replace(
            "KATER_AV_ONLY", "KATER_LGPL")


def generate(folder, native=None):
    mobile = read_spec("testflight.yml")
    touch = read_spec("ipod.yml")
    template = mobile["targetTemplates"]["App"]
    regular = mobile["targets"]["KaterMobile"]
    if touch["options"]["deploymentTarget"]["iOS"] != MINIMUM or mobile["options"]["deploymentTarget"]["iOS"] != MODERN:
        raise ValueError("Check both interface requirements before changing the mobile deployment range")
    if any(folder.is_relative_to(ROOT / name) for name in ("Sources", "Config", "Tests")):
        raise ValueError("Keep the generated project outside the source and test trees")
    if native and (folder.is_relative_to(native) or not (native / "MPVUI/Libmpv.xcframework/ios-arm64").is_dir()):
        raise ValueError("Use a separate destination and the iOS 15 player inputs")
    folder.mkdir(parents=True, exist_ok=False)
    for name in ("Sources", "Config", "Tests/PlayerUITests", "Tests/MobileCompatibility"):
        shutil.copytree(ROOT / name, folder / name)
    shutil.copyfile(ROOT / "LICENSE", folder / "LICENSE")

    targets = {}
    spec = dict(name="KaterMobile", options={"deploymentTarget": {"iOS": MINIMUM}},
                settings=mobile["settings"], targets=targets)
    spec["settings"]["base"].update({"CODE_SIGNING_ALLOWED[sdk=iphoneos*]": False, "SUPPORTS_MACCATALYST": False})
    resources, shortcuts = runtime_resources([s for s in template["sources"] if isinstance(s, dict)] + regular["sources"])
    resources += ["Sources/MediaPlayer/Localizable.xcstrings", "Sources/Mobile/main.m"]
    app_settings = {**template["settings"]["base"], **regular["settings"]["base"],
                    "ALWAYS_EMBED_SWIFT_STANDARD_LIBRARIES": True}
    # The Objective-C launcher embeds the frameworks without importing either.
    app_settings.pop("SWIFT_ACTIVE_COMPILATION_CONDITIONS")
    app = ios_target("application", MINIMUM, resources, app_settings)
    app["scheme"] = regular["scheme"]
    app["preBuildScripts"] = template["preBuildScripts"]
    targets["KaterMobile"] = app
    targets["MobileUITests"] = dict(mobile["targets"]["MobileUITests"], deploymentTarget=MODERN)
    targets["MobileUITests"]["sources"].append("Tests/MobileCompatibility")

    # Reuse the exact Swift source selection of the standalone four-inch app.
    compact = [s for s in touch["targets"]["KaterTouch"]["sources"]
               if isinstance(s, str) and s.startswith("Sources/") and not s.endswith(".xcstrings")]
    modern = [dict(path="Sources/MediaPlayer", excludes=["Localizable.xcstrings"]), *shortcuts]
    for name, version, sources in [("Compact", MINIMUM, compact), ("Modern", MODERN, modern)]:
        runtime = "Kater" + name
        core = name + "Core"
        flags = "$(inherited)" + (" KATER_IOS15" if name == "Compact" else "")
        alias = "$(inherited) -module-alias MediaCore=" + core
        core_settings = dict(SKIP_INSTALL=True, OTHER_SWIFT_FLAGS=alias, SWIFT_ACTIVE_COMPILATION_CONDITIONS=flags)
        targets[core] = ios_target("library.static", version, ["Sources/MediaCore"], core_settings)
        settings = dict(SKIP_INSTALL=True, PRODUCT_BUNDLE_IDENTIFIER="cloud.kater.player." + name.lower(),
                        OTHER_SWIFT_FLAGS=alias,
                        SWIFT_ACTIVE_COMPILATION_CONDITIONS=flags + " KATER_MOBILE_RUNTIME KATER_AV_ONLY")
        settings["EXCLUDED_SOURCE_FILE_NAMES[sdk=iphoneos*]"] = "CarScene.swift"
        sources.append("Sources/Mobile/Entry.swift")
        targets[runtime] = ios_target("framework", version, sources, settings, [dict(target=core, link=True)])
        app["dependencies"].append(dict(target=runtime, embed=True, link=False))
    if native:
        add_native(spec, folder, native)
    (folder / "mobile.json").write_text(json.dumps(spec, indent=2))
    subprocess.run(["xcodegen", "generate", "--spec", "mobile.json"], cwd=folder, check=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path)
    parser.add_argument("--touch-inputs", type=Path, help="Local Inputs from scripts/touch_player.py")
    args = parser.parse_args()
    generate(args.destination.resolve(), args.touch_inputs)
