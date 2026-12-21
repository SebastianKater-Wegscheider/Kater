#!/usr/bin/env python3
"""Archive and check Kater for Apple devices. Source-built hybrid by default. Never uploads."""
import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile

import lgpl
import native_credits
import native_release
import native_symbols
import relink
import smb
import source_pack

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / ".local" / "testflight"
PLATFORMS = {
    "KaterMobile": ("iOS", "iphoneos", [1, 2]),
    "KaterTV": ("tvOS", "appletvos", [3]),
    "KaterMac": ("macOS", "macosx", None),
}
BAD_DEPENDENCY = re.compile(r"libsmb2|mpv(playback|ui|core|kit)|libmpv|ffmpeg|libav(codec|format|filter|util|device)|"
                            r"libsw(scale|resample)|gnutls|libcrypto|libssl|carplay\.framework", re.I)


def check(condition, message):
    if not condition:
        raise ValueError(message)


def packaging_umask(scheme):
    # The installer owns its payload as root. The Mac app signature and profile
    # must stay readable by the logged-in user. Keep the enclosing archive set private.
    return 0o022 if scheme == "KaterMac" else -1


def check_arm64_capability(info, name):
    capabilities = info.get("UIRequiredDeviceCapabilities", [])
    required = (capabilities.get("arm64") is True if isinstance(capabilities, dict)
                else isinstance(capabilities, list) and "arm64" in capabilities)
    check(required, f"{name} must require arm64 in UIRequiredDeviceCapabilities")


def output(*args):
    return subprocess.check_output(args, cwd=ROOT, text=True).strip()


def plist(path):
    return plistlib.loads(path.read_bytes())


def verify_privacy(resources, scheme):
    manifest = plist(resources / "PrivacyInfo.xcprivacy")
    path = {"KaterTV": "TV", "KaterTopShelf": "TopShelf", "KaterMac": "", "KaterMobile": ""}[scheme]
    check(manifest == plist(ROOT / "Config" / path / "PrivacyInfo.xcprivacy"), f"{scheme}: stale privacy manifest")
    check(manifest["NSPrivacyTracking"] is False and not manifest["NSPrivacyTrackingDomains"],
          f"{scheme}: review tracking disclosure")
    # Check the reason set independently of the bundled file, including the extension.
    expected = {} if scheme == "KaterTopShelf" else {
        "UserDefaults": ["CA92.1"],
        "FileTimestamp": ["C617.1"] if scheme == "KaterTV" else ["3B52.1", "C617.1"],
        "DiskSpace": ["E174.1"],
        "SystemBootTime": ["35F9.1"],
    }
    rows = manifest["NSPrivacyAccessedAPITypes"]
    actual = {row["NSPrivacyAccessedAPIType"]: sorted(row["NSPrivacyAccessedAPITypeReasons"]) for row in rows}
    check(len(actual) == len(rows) and actual == {"NSPrivacyAccessedAPICategory" + k: v for k, v in expected.items()},
          f"{scheme}: missing, duplicate or unreviewed API reasons")


def checked_links(executable, listing, hybrid):
    # otool prints the input path once per slice. A checkout directory can
    # contain a library name. Exclude only the exact executable headers.
    header = re.compile(re.escape(str(executable)) + r"(?: \(architecture [\w-]+\))?:")
    links = "\n".join(line for line in listing.splitlines() if not header.fullmatch(line))
    reviewed = links
    if hybrid:
        reviewed = reviewed.replace(lgpl.INSTALL_NAME, "")
        reviewed = re.sub(r"@rpath/libsmb2\.framework/(?:Versions/A/)?libsmb2(?= )", "", reviewed)
    check(not BAD_DEPENDENCY.search(reviewed),
          "Unexpected player, CarPlay or crypto dependency linked")
    return links


def signing_team(app, entitlements, *, macos=False):
    """Verify the certificate team even when a sandboxed Mac app needs no embedded profile."""
    details = subprocess.check_output(["codesign", "-dv", "--verbose=4", app],
                                      text=True, stderr=subprocess.STDOUT)
    match = re.search(r"^TeamIdentifier=([A-Z0-9]{10})$", details, re.M)
    check(match, "Missing signing team in code signature")
    team = match[1]
    key = "com.apple.developer.team-identifier"
    if not macos or key in entitlements:
        check(entitlements.get(key) == team, "Signing entitlement differs from certificate team")
    requirement = f'anchor apple generic and certificate leaf[subject.OU] = "{team}"'
    subprocess.run(["codesign", "--verify", "--strict", "--deep", "-R=" + requirement, app], check=True)
    return team


def inspect(archive, scheme, team=None, hybrid=False):
    platform, sdk, family = PLATFORMS[scheme]
    app = archive / "Products/Applications/Kater.app"
    check(app.is_dir(), f"Missing {app}")
    contents = app / "Contents" if not family else app
    resources = contents / "Resources" if not family else app
    executable = contents / "MacOS/Kater" if not family else app / "Kater"
    info = plist(contents / "Info.plist")
    check(info["DTPlatformName"] == sdk, f"Expected a {platform} device archive")
    check(info["CFBundleIdentifier"] == "cloud.kater.player", "Unexpected distribution bundle ID")
    schemes = [scheme for item in info.get("CFBundleURLTypes", []) for scheme in item.get("CFBundleURLSchemes", [])]
    check(schemes == ["kater"], "Unexpected app link scheme")
    check(info["CFBundlePackageType"] == "APPL" and info["CFBundleExecutable"] == "Kater", "Invalid bundle")
    check(info["NSAppTransportSecurity"] == {"NSAllowsLocalNetworking": True}, "Unexpected ATS exception")
    check("ITSAppUsesNonExemptEncryption" not in info, "Review the export declaration for this build")
    check(info.get("NSLocalNetworkUsageDescription"), "Missing local network description")
    check("CPTemplateApplicationScene" not in str(info), "Unexpected CarPlay scene")
    check((resources / "Assets.car").is_file(), "Missing compiled assets")
    for lang in ("de", "en"):
        check((resources / f"{lang}.lproj/InfoPlist.strings").is_file(), f"Missing {lang} network prompt")
    # macOS may ship UTF-16 strings tables, device SDKs typically use binary plists.
    strings = json.loads(output("plutil", "-convert", "json", "-o", "-", resources / "de.lproj/Localizable.strings"))
    check("Privacy in Kater" in strings, "Missing privacy notice")
    check((resources / "LICENSE").read_bytes() == (ROOT / "LICENSE").read_bytes(), "Missing or stale MPL")
    check(not (resources / "DevelopmentNotices.txt").exists(), "Unexpected development credits")
    check((resources / "PlayerNotices.txt").exists() == hybrid, "Unexpected player notice configuration")
    check("Credits" in strings and "Open-source licenses" in strings, "Missing localised credit labels")
    verify_privacy(resources, scheme)
    if family:
        check_arm64_capability(info, scheme)
        check(sorted(info["UIDeviceFamily"]) == family, "Unexpected device family")
        check(info["CFBundleIcons"]["CFBundlePrimaryIcon"], "Missing primary icon")
        if sdk == "appletvos":
            shelf = info["TVTopShelfImage"]
            extension = app / "PlugIns/KaterTopShelf.appex"
            verify_privacy(extension, "KaterTopShelf")
            provider = plist(extension / "Info.plist")
            check_arm64_capability(provider, "KaterTopShelf")
            check(provider["CFBundleIdentifier"] == info["CFBundleIdentifier"] + ".topshelf"
                  and provider["CFBundleVersion"] == info["CFBundleVersion"]
                  and provider["KaterShelfGroup"] == "group." + info["CFBundleIdentifier"] + ".topshelf"
                  and provider["NSExtension"]["NSExtensionPointIdentifier"] == "com.apple.tv-top-shelf"
                  and (extension / "KaterTopShelf").is_file(), "Missing or incompatible Top Shelf extension")
            check(shelf["TVTopShelfPrimaryImage"] and shelf["TVTopShelfPrimaryImageWide"], "Missing shelf images")
        if sdk == "iphoneos":
            check(info["CFBundleIcons~ipad"]["CFBundlePrimaryIcon"], "Missing iPad icon")
            check(info["UIBackgroundModes"] == ["audio"], "Unexpected background modes")
    else:
        check(info["LSApplicationCategoryType"] == "public.app-category.video", "Missing Mac video category")
        check(info.get("CFBundleIconName") or info.get("CFBundleIconFile"), "Missing Mac icon")
    # Check the package contents AND the linked binary. The app has its own MPV
    # preference strings and Swift types, so a plain text search is insufficient.
    native = contents / "Frameworks/Libmpv.framework"
    has_smb = hybrid
    if hybrid:
        check((archive.parent / "Inputs/SwiftSMB/Package.swift").is_file(), "Missing hybrid SMB inputs")
    network = contents / "Frameworks/libsmb2.framework"
    metadata = resources / "SwiftSMB_libsmb2.bundle"
    if has_smb and metadata.is_dir():
        bundle = metadata if family else metadata / "Contents"
        check("CFBundleExecutable" not in plist(bundle / "Info.plist"), "Unexpected SMB bundle executable")
        allowed = {bundle / "Info.plist", bundle / "_CodeSignature/CodeResources"}
        check(all(p in allowed for p in metadata.rglob("*") if p.is_file()), "Review SMB bundle contents")
    for path in app.rglob("*"):
        if has_smb and path in (network, metadata):
            continue
        if hybrid and (path == native or (native in path.parents and path.name == "Libmpv")
                       or path.name in {"MPVUI_MPVUI.bundle", "MPVUI_MPVCore.bundle"}):
            continue
        check(path.name.lower() not in {".env", "test-password", "credentials.json", "secrets.plist"} and
              path.suffix.lower() not in {".p8", ".p12", ".pem", ".key", ".m3u", ".m3u8", ".strm", ".strmlnk"},
              "Unexpected account, key or playlist file in application")
        if has_smb and network in path.parents and path.name == "libsmb2":
            continue
        check(not BAD_DEPENDENCY.search(path.name), f"Unexpected dependency {path.name}")
        check(path.suffix not in {".framework", ".xcframework", ".a"}, f"Review bundled library {path.name}")
    links = checked_links(executable, output("xcrun", "otool", "-arch", "all", "-L", executable), hybrid)
    binary = executable.read_bytes()
    for fixture in (b"127.0.0.1:18791", b"127.0.0.1:18792", b"local-fixture-password", b"--local-fixtures"):
        check(fixture not in binary, "Local test server or credential loader present in distribution binary")
    markers = [b"-Dgpl=true", b"--enable-gpl", b"avcodec_configuration"]
    if not hybrid:
        markers.append(b"mpv_client_api_version")
    for marker in markers:
        check(marker not in binary, f"Possible static player dependency {marker!r}")
    architectures = output("xcrun", "lipo", "-archs", executable).split()
    check("arm64" in architectures, "Missing arm64")
    if has_smb:
        check(set(info.get("NSBonjourServices", [])) == {"_smb._tcp", "_nfs._tcp"}, "Missing share discovery services")
        check(network.is_dir(), "Missing dynamic SMB framework")
        client = network / "libsmb2"
        check(set(output("xcrun", "lipo", "-archs", client).split()) == set(architectures), "SMB architecture mismatch")
        check(links.count("libsmb2.framework/") == len(architectures), "Missing dynamic SMB link")
        check(smb.CLIENT in (resources / "PlayerNotices.txt").read_text(), "Missing SMB notices")
    player = {}
    if hybrid:
        check(links.count(lgpl.INSTALL_NAME) == len(architectures), "Missing dynamic Libmpv link")
        player = lgpl.inspect_framework(archive.parent / "Inputs", native, resources,
                                        platform.lower(), architectures)
        reference = lgpl.binary_for(archive.parent / "Inputs" / native_release.FRAMEWORK, platform.lower())
        player["libmpvSymbolsSHA256"] = native_symbols.check_archive(
            archive, reference, platform.lower(), lgpl.read(native_release.LOCK))
    check((archive / "dSYMs/Kater.app.dSYM").is_dir(), "Missing dSYM")
    signed = (contents / "_CodeSignature/CodeResources").exists()
    if signed or team:
        entitlements = plistlib.loads(subprocess.check_output(["codesign", "-d", "--entitlements", "-", "--xml", app]))
        actual_team = signing_team(app, entitlements, macos=sdk == "macosx")
        if team:
            check(actual_team == team, "Wrong signing team")
        player["signingTeam"] = actual_team
        if sdk == "appletvos":
            extension_entitlements = plistlib.loads(subprocess.check_output(
                ["codesign", "-d", "--entitlements", "-", "--xml", extension]))
            check(signing_team(extension, extension_entitlements) == actual_team, "Wrong Top Shelf signing team")
            for bundle in (entitlements, extension_entitlements):
                check(provider["KaterShelfGroup"] in bundle.get("com.apple.security.application-groups", []),
                      "Missing shared Top Shelf group in the signed TV app or extension")
        if not family:
            for name in ("app-sandbox", "network.client", "network.server",
                         "files.user-selected.read-only", "files.bookmarks.app-scope"):
                check(entitlements.get("com.apple.security." + name) is True, f"Missing Mac entitlement {name}")
    return dict(platform=platform, version=info["CFBundleShortVersionString"], build=info["CFBundleVersion"],
                revision=info.get("PlayerRevision"), sdk=info["DTSDKName"], signed=signed, arch=architectures,
                sha256=hashlib.sha256(binary).hexdigest(), **player)


def profiles(parser):
    player = parser.add_mutually_exclusive_group()
    player.add_argument("--lgpl", dest="lgpl", action="store_true", help="Full source-built hybrid (default)")
    player.add_argument("--av-only", dest="lgpl", action="store_false", help="Separate AVPlayer-only profile")
    parser.set_defaults(lgpl=True)


def archive_all(folder, args):
    folder.mkdir(parents=True, exist_ok=False)
    # Freeze the inputs once so that edits during the three archive jobs cannot
    # produce different versions. Never copy the development Package.swift.
    inputs = folder / "Inputs"
    inputs.mkdir()
    for path in ("LICENSE", "project.yml", "testflight.yml"):
        shutil.copy2(ROOT / path, inputs / path)
    for path in ("Config", "Sources/MediaCore", "Sources/MediaPlayer", "Sources/TopShelf", "Tests/PlayerUITests", "Tests/MediaCoreTests"):
        shutil.copytree(ROOT / path, inputs / path, ignore=shutil.ignore_patterns(".DS_Store"))
    if args.lgpl:
        lgpl.stage(inputs)
        relink.freeze(inputs, folder / "LinkKit" if args.prepare_only else None)
        lgpl.save_sources(inputs)
        smb.stage(inputs)
        if not args.prepare_only:
            source_build = args.source_build or native_release.default_build(ROOT / ".local/from-source")
            native_release.install(inputs, source_build.resolve())
        shutil.copy2(ROOT / "testflight-lgpl.yml", inputs)
        shutil.copytree(ROOT / "Sources/MPVPlayback", inputs / "Sources/MPVPlayback")
    project_spec = "testflight-lgpl.yml" if args.lgpl else "testflight.yml"
    subprocess.run(["xcodegen", "generate", "--spec", project_spec], cwd=inputs, check=True)
    project = inputs / ("KaterTestFlightLGPL.xcodeproj" if args.lgpl else "KaterTestFlight.xcodeproj")
    spec = (project / "project.pbxproj").read_text()
    check("XCRemoteSwiftPackageReference" not in spec, "Unexpected remote package")
    if args.lgpl:
        check("XCLocalSwiftPackageReference" in spec and "KATER_LGPL" in spec
              and "KATER_AV_ONLY" not in spec and "KaterKit" not in spec, "Unexpected native graph")
    else:
        check("XCLocalSwiftPackageReference" not in spec and "KATER_AV_ONLY" in spec
              and "MPVPlayback" not in spec, "Unexpected distribution graph")
    # A recipient can prepare the libraries from an extracted source tarball without Git.
    if args.prepare_only:
        native_credits.verify(inputs, lgpl.NATIVE_INPUTS)
        relink.verify_inventory(inputs)
        print(f"Private hybrid workspace prepared in {folder}. No app archived, signed or uploaded.")
        return
    revision = source_pack.revision()
    source_pack.prepare(folder, revision)
    if args.lgpl:
        check(not revision.endswith("-modified"), "Commit the hybrid source snapshot before archiving")
    flags = [f"DEVELOPMENT_TEAM={args.team}"] if args.team else ["CODE_SIGNING_ALLOWED=NO"]
    if args.build_number:
        flags.append(f"CURRENT_PROJECT_VERSION={args.build_number}")
    for scheme, (platform, _, _) in PLATFORMS.items():
        log = folder / f"{scheme}.log"
        print(f"Archiving {scheme} → {log}", flush=True)
        with tempfile.TemporaryDirectory(dir=folder) as temp, log.open("w") as stream:
            result = subprocess.run(["xcodebuild", "-project", project, "-scheme", scheme,
                                     "-destination", f"generic/platform={platform}", "-configuration", "Release",
                                     "-archivePath", folder / f"{scheme}.xcarchive", "-derivedDataPath",
                                     Path(temp) / "DerivedData", "SWIFT_EMIT_LOC_STRINGS=YES",
                                     "-jobs", str(args.jobs), f"KATER_REVISION={revision}", *flags, "archive"],
                                    cwd=inputs, stdout=stream, stderr=subprocess.STDOUT,
                                    umask=packaging_umask(scheme))
            check(result.returncode == 0, f"{scheme} failed. See {log}")
            if args.lgpl:
                native_symbols.attach(folder / f"{scheme}.xcarchive", source_build / "Final/Inputs",
                                      platform.lower(), lgpl.read(native_release.LOCK))
            subprocess.run([sys.executable, ROOT / "scripts/check-localizations.py",
                            Path(temp) / "DerivedData/Build/Intermediates.noindex"], check=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--jobs", type=int, default=3, help="Maximum concurrent Xcode build jobs")
    profiles(parser)
    parser.add_argument("--source-build", type=Path, help="Reviewed native build root (default .local/from-source)")
    parser.add_argument("--prepare-only", action="store_true",
                        help="With --lgpl, prepare a private Xcode project, references and relink inputs")
    parser.add_argument("--verify", type=Path, help="Only inspect the three archives in this directory")
    parser.add_argument("--team", help="Sign with an existing Apple team and profiles. Default is unsigned")
    parser.add_argument("--build-number", type=int, help="Override CURRENT_PROJECT_VERSION for all three builds")
    args = parser.parse_args()
    if args.source_build and (not args.lgpl or args.prepare_only or args.verify):
        parser.error("--source-build is only valid for a new hybrid archive")
    if args.jobs < 1:
        parser.error("Use a positive job count")
    os.umask(0o077)
    if args.prepare_only and (not args.lgpl or args.team or args.verify or args.build_number is not None):
        parser.error("--prepare-only requires --lgpl without signing, verification or build overrides")
    if args.team and not re.fullmatch(r"[A-Z0-9]{10}", args.team):
        parser.error("Expected a ten-character Apple team ID")
    if args.build_number is not None and (args.build_number < 1 or args.verify):
        parser.error("Use a positive build number when archiving")
    if not os.getenv("DEVELOPER_DIR") and output("xcode-select", "-p").endswith("/CommandLineTools"):
        os.environ["DEVELOPER_DIR"] = "/Applications/Xcode.app/Contents/Developer"
    folder = args.verify or OUT / datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    if not args.verify:
        archive_all(folder, args)
        if args.prepare_only:
            return
    if args.lgpl:
        native_credits.verify(folder / "Inputs", lgpl.NATIVE_INPUTS)
        native_release.verify(folder / "Inputs")
    report = []
    for scheme in PLATFORMS:
        item = inspect(folder / f"{scheme}.xcarchive", scheme, args.team, args.lgpl)
        print(f"OK {scheme} {item['version']} ({item['build']}) {item['arch']} signed={item['signed']}")
        report.append(item)
    check(len({(r["version"], r["build"], r["revision"], r["signed"], r.get("signingTeam"))
               for r in report}) == 1, "Mixed archives")
    if args.lgpl:
        check(len({r["nativeBuild"] for r in report}) == 1, "Mixed native builds")
    if not (report[0]["revision"] or "").endswith("-modified"):
        source_pack.verify(folder, report[0]["revision"])
    if args.build_number:
        check(report[0]["build"] == str(args.build_number), "Unexpected build number")
    if not args.verify:
        (folder / "report.json").write_text(json.dumps(report, indent=2) + "\n")
    print(f"Local checks passed in {folder}. No upload or Apple validation.")


if __name__ == "__main__":
    try:
        main()
    except (OSError, KeyError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(f"TestFlight check failed: {error}")
