#!/usr/bin/env python3
"""Build a local mpv/FFmpeg candidate and freeze it for the TestFlight project."""
import argparse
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

import native_credits

ROOT = Path(__file__).resolve().parents[1]
PATCH = ROOT / "scripts/lgpl/mpvui.patch"
LOCAL = ROOT / ".local/lgpl"
REPO = LOCAL / "MPVUI-symbols"
STORE = REPO / ".build/mpvbuild"
PIN = "07a68c789fc33c33f1a1d8e8d090467594b7e859"  # MPVUI 0.11.0
# Hash of Apple build inputs, recipe sources, support files and privacy manifest.
NATIVE_INPUTS = "a74ca8933627119c2e61833eafc67a0c1607315b4d6326800b318ae675817039"
ARCHES = {"macos": ["arm64", "x86_64"], "ios": ["arm64"], "tvos": ["arm64"]}
INSTALL_NAME = "@rpath/Libmpv.framework/Libmpv"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def read(path):
    return json.loads(path.read_text())


def run(*args, **kwargs):
    subprocess.run(args, check=True, **kwargs)


def output(*args):
    return subprocess.check_output(args, text=True).strip()


def checkout():
    # Keep SwiftPM's GPL development checkout, manifest and caches untouched.
    if not REPO.exists():
        REPO.mkdir(parents=True)
        run("git", "init", "-q", REPO)
        run("git", "-C", REPO, "fetch", "--depth=1", "--no-tags", "https://github.com/LePips/MPVUI.git", PIN)
        run("git", "-C", REPO, "checkout", "--detach", "FETCH_HEAD")
        run("git", "-C", REPO, "apply", PATCH)
    require(output("git", "-C", REPO, "rev-parse", "HEAD") == PIN, "Unexpected MPVUI commit")
    # Compare against a temporary Git index with only the recipe patch applied.
    with tempfile.TemporaryDirectory() as tmp:
        env = dict(os.environ, GIT_INDEX_FILE=str(Path(tmp) / "index"))
        run("git", "-C", REPO, "read-tree", PIN, env=env)
        run("git", "-C", REPO, "apply", "--cached", PATCH, env=env)
        run("git", "-C", REPO, "diff", "--exit-code", "--stat", env=env)
    require(not output("git", "-C", REPO, "ls-files", "--others", "--exclude-standard",
                       "Sources", "Build", "Tests"), "Unexpected files in MPVUI")
    lock = read(REPO / "Build/Inputs.lock.json")
    require(lock["apple"]["features"]["gpl"] is False, "GPL profile refused")
    return lock


def build(jobs, workers):
    checkout()
    env = os.environ.copy()
    # Optional local Homebrew bottles. mpvbuild verifies tool versions against the lock.
    tools = LOCAL / "tools"
    bins = [tools / "nasm/3.02/bin", tools / "shaderc/2026.5/bin"]
    if paths := [str(p) for p in bins if p.is_dir()]:
        env["KATER_HOST_TOOLS"] = os.pathsep.join(paths)
    run("Build/mpvbuild", "doctor", "--bootstrap", cwd=REPO, env=env)
    run("Build/mpvbuild", "build", "--slices", ",".join(ARCHES),
        "--jobs", str(jobs), "--workers", str(workers), cwd=REPO, env=env)


def defines(header, enabled, disabled):
    macros = dict(re.findall(r"^#define (\w+) ([01])$", header, re.M))
    for value, names in (("1", enabled), ("0", disabled)):
        for name in names.split():
            require(macros.get(name) == value, f"Expected {name}={value}")


def check_headers(folder):
    config = (folder / "config.h").read_text()
    require('#define FFMPEG_LICENSE "LGPL version 3 or later"' in config, "Unexpected FFmpeg license")
    defines(config, "CONFIG_VERSION3 CONFIG_LGPLV3 CONFIG_VIDEOTOOLBOX CONFIG_GNUTLS",
            "CONFIG_GPL CONFIG_GPLV3 CONFIG_NONFREE CONFIG_LIBSMBCLIENT CONFIG_LIBX264 CONFIG_LIBX265 CONFIG_LIBFDK_AAC")
    # Keep in sync with MPVFormats in Sources/MediaCore/NativeFormats.swift.
    codecs = ("H264 HEVC LIBDAV1D VP8 VP9 MPEG1VIDEO MPEG2VIDEO MPEG4 MJPEG VC1 PRORES AAC AC3 EAC3 ALAC FLAC DCA TRUEHD "
              "MP2 MP3 OPUS VORBIS PCM_S16LE PCM_S24LE PCM_S32LE PCM_F32LE PCM_BLURAY PCM_DVD PGSSUB ASS SUBRIP").split()
    defines((folder / "config_components.h").read_text(),
            "CONFIG_MATROSKA_DEMUXER CONFIG_MOV_DEMUXER CONFIG_AVI_DEMUXER "
            "CONFIG_MPEGTS_DEMUXER CONFIG_MPEGPS_DEMUXER CONFIG_HTTPS_PROTOCOL " +
            " ".join(f"CONFIG_{codec}_DECODER" for codec in codecs),
            "CONFIG_LIBSMBCLIENT_PROTOCOL CONFIG_DELOGO_FILTER")
    defines((folder / "configuration.h").read_text(), "HAVE_VO_AVFOUNDATION HAVE_VIDEOTOOLBOX_PL", "HAVE_GPL")
    members = (folder / "objects.txt").read_text()
    require(not re.search(r"ao_(jack|oss)|stream_(cdda|dvdnav|dvb)|vo_(caca|direct3d|vaapi|vdpau|x11|xv)|"
                          r"x11_common|video_vdpau", members), "Unexpected GPL-only mpv object")


def check_binary(path, archs):
    require(set(output("xcrun", "lipo", "-archs", path).split()) == set(archs), f"Wrong architectures in {path}")
    for arch in archs:
        with tempfile.TemporaryDirectory() as tmp:
            thin = path
            if len(archs) > 1:
                thin = Path(tmp) / "Libmpv"
                run("xcrun", "lipo", path, "-thin", arch, "-output", thin)
            data = thin.read_bytes()
        for flag in (b"-Dgpl=false", b"-Dvo-avfoundation=enabled", b"--disable-gpl", b"--disable-nonfree",
                     b"--enable-version3", b"libavcodec license: LGPL version 3 or later"):
            require(flag in data, f"{path.name} {arch} lacks {flag!r}")
        for flag in (b"-Dgpl=true", b"--enable-gpl", b"--enable-nonfree", b"libsmbclient", b"--enable-filter=delogo"):
            require(flag not in data, f"Unexpected {flag!r} in {path}")
    links = output("xcrun", "otool", "-arch", "all", "-L", path)
    for line in links.splitlines():
        if line.startswith("\t"):
            require(line.strip().startswith((INSTALL_NAME, "/usr/lib/", "/System/Library/")), line)
    return sha(path)


def verify_inputs(framework, evidence):
    return verify_reference(read(framework / "build-record.json"), evidence)


def verify_reference(record, evidence):
    lock = read(evidence / "Inputs.lock.json")
    index = read(evidence / "Artifacts.lock.json")
    require(lock["apple"]["features"]["gpl"] is False, "GPL candidate refused")
    require(index["nativeInputFingerprint"] == record["nativeInputFingerprint"] == NATIVE_INPUTS,
            "Unexpected native inputs. Review the build recipe before updating its fingerprint.")
    require(len(index["products"]) == 1 and index["products"][0]["target"] == "Libmpv-LGPL",
            "Wrong package product")
    slices = {f"{platform}/{arch}" for platform, arches in ARCHES.items() for arch in arches}
    require(set(record["combinedInputs"]) == slices, "Unexpected native platform inventory")
    for key, libs in record["combinedInputs"].items():
        platform, _ = key.split("/")
        expected = {r["target"] for dep in lock["apple"]["dependencies"]
                    if platform in dep["slices"] for r in dep["runtime"]}
        require(not any("smb" in lib.lower() for lib in libs), "Unexpected SMB dependency")
        require(set(libs) == expected | {"mpv", "avcodec", "avdevice", "avfilter", "avformat",
                                         "avutil", "swresample", "swscale"}, f"Wrong combined inputs for {key}")
        check_headers(evidence / key)
    return record["nativeInputFingerprint"]


def stage(inputs):
    """Only import locally validated products. The upstream remote target is GPL."""
    lock = checkout()
    candidate = (STORE / "candidates/latest").resolve(strict=True)
    evidence = inputs / "NativeEvidence"
    evidence.mkdir()
    for name in ("Inputs.lock.json", "Artifacts.lock.json"):
        shutil.copy2(candidate / name, evidence / name)
    # Swift may omit optional keys during Codable round trips. Compare actual Apple inputs.
    native = read(evidence / "Inputs.lock.json")
    for key in ("dependencies", "features", "toolchain"):
        require(native["apple"][key] == lock["apple"][key], f"Stale {key} in native candidate")
    require(native["sources"] == lock["sources"], "Stale source or patch list")
    index = read(evidence / "Artifacts.lock.json")
    archive = candidate / "Libmpv.xcframework.zip"
    require(sha(archive) == index["products"][0]["sha256"], "Unexpected Libmpv archive checksum")
    package = inputs / "MPVUI"
    for folder in ("Sources", "Tests"):
        shutil.copytree(REPO / folder, package / folder, symlinks=True)
    shutil.copy2(REPO / "LICENSE", package)
    run("/usr/bin/unzip", "-q", archive, "-d", package)
    framework = package / "Libmpv.xcframework"
    record = read(framework / "build-record.json")
    for thin in read(STORE / "thin-products.json"):
        part = thin["component"]
        key = thin["slice"]["id"] + "/" + thin["architecture"]
        require(record["componentDigests"][part + "/" + key] == thin["contentDigest"], "Stale native product")
        source = STORE / thin["directory"]
        dest = evidence / key
        dest.mkdir(parents=True, exist_ok=True)
        for file in (["configuration.h"] if part == "mpv" else ["config.h", "config_components.h"]):
            shutil.copy2(source / file, dest / file)
        if part == "mpv":
            members = output("ar", "-t", source / "lib/libmpv.a")
            (dest / "objects.txt").write_text(members)
        for lib, digest in record["combinedInputs"][key].items():
            if (lib == "mpv" and part == "mpv") or (lib.startswith(("av", "sw")) and part == "ffmpeg"):
                require(sha(source / "lib" / f"lib{lib}.a") == digest, f"Changed {lib} in {key}")
    fingerprint = verify_inputs(framework, evidence)
    for platform, archs in ARCHES.items():
        check_binary(binary_for(framework, platform), archs)
    # Use a relative local reference. No SwiftPM download, release URL or conditional fallback.
    manifest = (REPO / "Package.swift").read_text()
    start = manifest.index("// MPVBUILD_BINARY_TARGETS_BEGIN")
    end = manifest.index("let package = Package(", start)
    manifest = manifest[:start] + '''private let binaryTargets: [Target] = android ? [] : [
    .binaryTarget(name: "Libmpv-LGPL", path: "Libmpv.xcframework"),
]

''' + manifest[end:].replace("Libmpv-GPL", "Libmpv-LGPL")
    require("url:" not in manifest and "Libmpv-GPL" not in manifest, "Unexpected package download")
    (package / "Package.swift").write_text(manifest)
    notes = [
        "Kater uses mpv and FFmpeg under the GNU Lesser General Public License.\n"
        "This build uses a modified MPVUI recipe with GPL and nonfree features disabled.\n"
        "mpv and FFmpeg include the Apple playback patches listed below.\n"
        "You may modify the LGPL libraries and reverse engineer the combined work to debug those changes.\n"
        f"MPVUI revision {PIN}\nNative build {fingerprint}",
        "MPVUI\n" + (REPO / "LICENSE").read_text(),
        "Upstream attribution (the GPL statement refers to the original MPVUI distribution)\n"
        + (REPO / "Build/Patches/AVFOUNDATION_CREDITS.md").read_text(),
        "Apple patches\n" + "\n".join(p["path"] for s in lock["sources"] for p in s["patches"]
                                       if "apple" in p["platforms"]),
        "Native inputs\n" + "\n".join(f'{d["id"]}  {d["version"]}  {d["url"]}' for d in lock["apple"]["dependencies"]),
        "Unicode data · https://www.unicode.org/license.txt\n" + (PATCH.parent / "Unicode-LICENSE.txt").read_text(),
        (framework / "SOURCE_NOTICES.txt").read_text()
    ]
    (inputs / "PlayerNotices.txt").write_text("\n\n".join(notes))
    print(f"Checked native candidate {fingerprint}", flush=True)


def save_sources(inputs):
    """Keep upstream repositories and Kater changes alongside the frozen application code."""
    dest = inputs.parent / "PlayerSources"
    dest.mkdir()
    lock = read(inputs / "NativeEvidence/Inputs.lock.json")
    for source in lock["sources"]:
        repo = STORE / "git" / (hashlib.sha256(source["url"].encode()).hexdigest() + ".git")
        name = source["id"]
        run("git", "-C", repo, "archive", "--format=tar.gz", "--prefix=" + name + "/",
            "-o", (dest / f"{name}.tar.gz").resolve(), source["commit"])
    run("git", "-C", REPO, "archive", "--format=tar.gz", "--prefix=MPVUI/",
        "-o", (dest / "MPVUI.tar.gz").resolve(), PIN, "Build", "Sources", "Tests", "LICENSE", "Package.swift")
    for script in ("lgpl.py", "testflight.py", "native_credits.py", "source_pack.py",
                   "relink.py", "rebuild_support.py", "compare_playback.py",
                   "check-relink.py", "check-smb-replacement.py", "hybrid_evidence.py",
                   "hybrid_link_map.py", "internal_beta.py", "check-hybrid.py",
                   "native_build.py", "native_verify.py", "native_release.py", "native_rust.py",
                   "native_notices.py", "native_symbols.py", "check-native.py", "check-release.py",
                   "check-player-replacement.py", "relink_kit.py"):
        shutil.copy2(ROOT / "scripts" / script, dest / script)
    shutil.copy2(inputs / "NativeEvidence/LinkInputs.json", dest)
    shutil.copy2(ROOT / "docs/RELINKING.md", dest)
    shutil.copy2(ROOT / "docs/LGPL-BUILD.md", dest)
    shutil.copy2(ROOT / "docs/HYBRID-TESTFLIGHT.md", dest)
    shutil.copy2(ROOT / "docs/NATIVE-FROM-SOURCE.md", dest)
    shutil.copytree(PATCH.parent, dest / "lgpl")
    native_credits.stage(inputs, NATIVE_INPUTS, lock["apple"]["dependencies"])
    (dest / "SHA256SUMS").write_text("".join(
        f"{sha(p)}  {p.relative_to(dest)}\n" for p in sorted(dest.rglob("*")) if p.is_file()))


def binary_for(framework, platform):
    info = plistlib.loads((framework / "Info.plist").read_bytes())
    entries = [lib for lib in info["AvailableLibraries"] if lib["SupportedPlatform"] == platform
               and not lib.get("SupportedPlatformVariant")]
    require(len(entries) == 1, f"Missing or ambiguous library for {platform}")
    return framework / entries[0]["LibraryIdentifier"] / "Libmpv.framework/Libmpv"


def inspect_framework(inputs, native, resources, platform, archs):
    original = inputs / "MPVUI/Libmpv.xcframework"
    import native_release
    fingerprint = native_release.verify_framework(inputs, platform)
    shipped = native / "Libmpv"
    require(set(archs) == set(ARCHES[platform]), "Missing expected app architecture")
    # Signing can change the file hash. Compare all UUIDs and require exact
    # bytes in the unsigned device archives.
    def uuids(path):
        return set(re.findall(r"UUID: (\S+ \(\w+\))", output("xcrun", "dwarfdump", "--uuid", path)))
    reference = binary_for(original, platform)
    if not any((path / "_CodeSignature/CodeResources").exists() for path in (native, native / "Versions/A")):
        require(sha(shipped) == sha(reference), "Unsigned Libmpv differs from native candidate")
    expected = uuids(reference)
    require(len(expected) == len(archs) and expected == uuids(shipped), "Unexpected embedded Libmpv")
    manifest = native / ("Resources/PrivacyInfo.xcprivacy" if platform == "macos" else "PrivacyInfo.xcprivacy")
    require(plistlib.loads(manifest.read_bytes()) == plistlib.loads(
        (reference.parent / manifest.relative_to(native)).read_bytes()), "Native privacy mismatch")
    require(sha(resources / "PlayerNotices.txt") == sha(inputs / "PlayerNotices.txt"), "Stale native notices")
    return {"nativeBuild": fingerprint, "libmpvSHA256": check_binary(shipped, archs)}


def smoke_test(inputs):
    support = ROOT / "scripts/lgpl"
    shutil.copy2(support / "Package.swift", inputs)
    for folder in ("Sources/MediaCore", "Sources/MPVPlayback", "Tests/MediaCoreTests"):
        shutil.copytree(ROOT / folder, inputs / folder)
    (inputs / "Config").mkdir()
    shutil.copy2(ROOT / "Config/Kater.png", inputs / "Config")
    tests = inputs / "Tests/NativeTests"
    tests.mkdir()
    shutil.copy2(support / "DirectPlay.swift", tests)
    shutil.copy2(ROOT / "Tests/MPVTests/DisplayMatchingTests.swift", tests)
    run("/bin/bash", support / "smoke.sh", cwd=inputs)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--jobs", default=8, type=int)
    parser.add_argument("--workers", default=2, type=int)
    parser.add_argument("--check", action="store_true", help="Only check the last local candidate")
    parser.add_argument("--test", action="store_true", help="Run the Core tests and play a synthetic MKV on Mac")
    args = parser.parse_args()
    if not os.getenv("DEVELOPER_DIR") and output("xcode-select", "-p").endswith("/CommandLineTools"):
        os.environ["DEVELOPER_DIR"] = "/Applications/Xcode.app/Contents/Developer"
    if not args.check:
        build(args.jobs, args.workers)
    with tempfile.TemporaryDirectory() as tmp:
        stage(Path(tmp))
        if args.test:
            smoke_test(Path(tmp))


if __name__ == "__main__":
    try:
        main()
    except (OSError, KeyError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(f"Native build failed: {error}")
