"""Stage the private hybrid iOS 15 development app. No distribution or signing."""
import argparse
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

import lgpl
import touch_smb

SUPPORT = Path(__file__).resolve().with_name("lgpl")
NATIVE = "ios/arm64"


def apply_patch(folder, name):
    # Apply within a fresh scratch directory, independently of any parent checkout.
    with tempfile.TemporaryDirectory() as work:
        sources = Path(work) / "Sources"
        shutil.copytree(folder / "Sources", sources)
        lgpl.run("git", "apply", "--no-index", "--whitespace=error", SUPPORT / name, cwd=work)
        shutil.copytree(sources, folder / "Sources", dirs_exist_ok=True)


def verify(store, root, framework, evidence):
    record = lgpl.read(framework / "build-record.json")
    lgpl.require(set(record["combinedInputs"]) == {NATIVE}, "Unexpected device inventory")
    inputs = record["combinedInputs"][NATIVE]
    library = evidence / "Libraries"
    library.mkdir(parents=True)
    for path in (root / "TouchInputs").glob("*.a"):
        shutil.copyfile(path, library / path.name)
    for thin in lgpl.read(store / "thin-products.json"):
        part = thin["component"]
        lgpl.require(thin["slice"]["id"] == "ios" and thin["architecture"] == "arm64", "Unexpected target")
        lgpl.require(record["componentDigests"][part + "/" + NATIVE] == thin["contentDigest"], "Stale build")
        product = store / thin["directory"]
        for file in (["configuration.h"] if part == "mpv" else ["config.h", "config_components.h"]):
            shutil.copyfile(product / file, evidence / file)
        if part == "mpv":
            (evidence / "objects.txt").write_text(lgpl.output("ar", "-t", product / "lib/libmpv.a"))
        for archive in (product / "lib").glob("lib*.a"):
            shutil.copyfile(archive, library / archive.name[3:])
    lgpl.require(len(inputs) == 28 and set(inputs) == {p.stem for p in library.glob("*.a")}, "Incomplete inputs")
    for name, digest in inputs.items():
        lgpl.require(lgpl.sha(library / (name + ".a")) == digest, "Changed input " + name)
    lgpl.check_headers(evidence)
    lgpl.check_binary(framework / "ios-arm64/Libmpv.framework/Libmpv", ["arm64"])
    subprocess.run([sys.executable, SUPPORT.parent / "check-touch-binaries.py", "--static", library], check=True)


def stage(root, target, source):
    touch_smb.stage(source, target)
    inputs = target / "Inputs"
    package = inputs / "MPVUI"
    store = root / ".build/mpvbuild"
    candidate, = (store / "candidates/dev").glob("*/Libmpv.xcframework.zip")
    product, = lgpl.read(candidate.parent / "Artifacts.lock.json")["products"]
    lgpl.require(lgpl.sha(candidate) == product["sha256"], "Unexpected archive checksum")
    for folder in ("Sources", "Tests"):
        shutil.copytree(root / folder, package / folder)
    shutil.copyfile(root / "LICENSE", package / "LICENSE")
    lgpl.run("/usr/bin/unzip", "-q", candidate, "-d", package)
    framework = package / "Libmpv.xcframework"
    verify(store, root, framework, target / "Evidence")
    apply_patch(package, "touch-mpvui.patch")
    apply_patch(inputs, "touch-session.patch")
    manifest = (root / "Package.swift").read_text()
    start = manifest.index("// MPVBUILD_BINARY_TARGETS_BEGIN")
    end = manifest.index("let package = Package(", start)
    manifest = manifest[:start] + '''private let binaryTargets: [Target] = android ? [] : [
    .binaryTarget(name: "Libmpv-LGPL", path: "Libmpv.xcframework"),
]

''' + manifest[end:].replace("Libmpv-GPL", "Libmpv-LGPL")
    # Kater draws captions in TouchMovie. The optional layout helper needs iOS 16.
    manifest = manifest.replace(".iOS(.v18)", ".iOS(.v15)").replace(
        'exclude: ["MPVCore",', 'exclude: ["Views/MPVTextSubtitleOverlay.swift", "MPVCore",')
    lgpl.require("url:" not in manifest and "Libmpv-GPL" not in manifest, "Unexpected package download")
    (package / "Package.swift").write_text(manifest)
    with (inputs / "PlayerNotices.txt").open("a") as notes:
        notes.write("\n\nPrivate iOS 15 development build with modified MPVUI, mpv and FFmpeg.\n")
        notes.write((package / "LICENSE").read_text() + "\n")
        notes.write((framework / "SOURCE_NOTICES.txt").read_text() + "\n")
    spec = inputs / "ipod.yml"
    text = spec.read_text()
    lgpl.require(text.count("KATER_AV_ONLY") == 2, "Check playback flags")
    spec.write_text(text.replace("KATER_AV_ONLY", "KATER_LGPL"))
    (inputs / "ipod-hybrid.yml").write_text("""include:
  - ipod-smb.yml
name: KaterTouch
packages:
  MPVUI:
    path: MPVUI
targets:
  KaterTouch:
    dependencies:
      - package: MPVUI
        product: MPVUI
    sources:
      - Sources/MPVPlayback
""")
    lgpl.run("xcodegen", "generate", "--spec", "ipod-hybrid.yml", cwd=inputs)
    print("Private device project", inputs / "KaterTouch.xcodeproj")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path, help="Checkout prepared by touch_hybrid.py")
    parser.add_argument("destination", type=Path)
    parser.add_argument("--source", type=Path, default=lgpl.ROOT)
    args = parser.parse_args()
    stage(args.root.resolve(), args.destination.resolve(), args.source.resolve())
