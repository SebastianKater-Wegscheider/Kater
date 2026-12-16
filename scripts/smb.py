"""Freeze the dynamic SMB client for hybrid archives without remote Xcode dependencies."""
from pathlib import Path
import hashlib
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]
PACKAGE = "cd53c88bafca769a9eb13f33d1a5015bfdf58c0d"
CLIENT = "61c0ba211cdc8e13056e1b1d9f4fa28b180f1984"
SUB = Path("Vendored/libsmb2-SwiftSMB")


def stage(inputs):
    checkout = ROOT / ".build/checkouts/SwiftSMB"
    if not (checkout / SUB / "COPYING").is_file():
        subprocess.run(["swift", "package", "resolve", "--force-resolved-versions"], cwd=ROOT, check=True)
    package = inputs / "SwiftSMB"
    sources = inputs.parent / "PlayerSources"
    sources.mkdir(exist_ok=True)
    for repo, pin, name, dest in [(checkout, PACKAGE, "SwiftSMB", package),
                                  (checkout / SUB, CLIENT, "libsmb2", package / SUB)]:
        archive = sources / (name + ".tar.gz")
        subprocess.run(["git", "-C", repo, "archive", "--format=tar.gz", "-o", archive.resolve(), pin], check=True)
        dest.mkdir(exist_ok=True, parents=True)
        subprocess.run(["tar", "-xzf", archive.resolve(), "-C", dest], check=True)

    # Keep the original C build settings, with no EXIF, Swift wrappers or test dependencies.
    manifest = package / "Package.swift"
    text = manifest.read_text()
    start = text.index('        .target(\n            name: "libsmb2",')
    end = text.index('        .target(\n            name: "SwiftSMB",', start)
    manifest.write_text('// swift-tools-version: 6.4\nimport PackageDescription\n'
                        'let package = Package(name: "SwiftSMB", products: ['
                        '.library(name: "libsmb2", type: .dynamic, targets: ["libsmb2"])], targets: [\n'
                        + text[start:end] + '])\n')
    shutil.copy2(manifest, sources / "SMB-Package.swift")
    shutil.copy2(__file__, sources)
    with (inputs / "PlayerNotices.txt").open("a") as notes:
        notes.write(f"\n\nSwiftSMB {PACKAGE} · dynamic libsmb2 {CLIENT}\n"
                    "https://github.com/RuiNelson/SwiftSMB\nhttps://github.com/RuiNelson/libsmb2-SwiftSMB\n")
        for path in [package / "LICENSE", *(package / SUB / p for p in
                    ["COPYING", "LICENCE-LGPL-2.1.txt", "libdcerpc/COPYING", "lib/bearssl/upstream/LICENSE.txt"])]:
            notes.write("\n\n" + path.read_text())
    sums = sources / "SHA256SUMS"
    sums.write_text("".join(f"{hashlib.sha256(p.read_bytes()).hexdigest()}  {p.relative_to(sources)}\n"
                            for p in sorted(sources.rglob("*")) if p.is_file() and p != sums))
