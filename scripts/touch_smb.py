"""Generate an unsigned iPod development project with the pinned, replaceable SMB client."""
import argparse
from pathlib import Path
import shutil
import subprocess

import smb

OVERLAY = """include:
  - ipod.yml
name: KaterTouch
packages:
  SwiftSMB:
    path: SwiftSMB
targets:
  MediaCore:
    settings:
      base:
        SWIFT_ACTIVE_COMPILATION_CONDITIONS: "$(inherited) KATER_SMB"
        SWIFT_INCLUDE_PATHS: '$(inherited) "$(SRCROOT)/SwiftSMB/Sources/libsmb2/include"'
    dependencies:
      - package: SwiftSMB
        product: libsmb2
  KaterTouch:
    dependencies:
      - package: SwiftSMB
        product: libsmb2
        embed: true
    sources:
      - path: PlayerNotices.txt
        buildPhase: resources
"""


def stage(source, destination):
    if not (source / "ipod.yml").is_file():
        raise ValueError("Choose a Kater checkout with ipod.yml")
    # smb.stage writes its source archives alongside Inputs. Never reuse an
    # archive directory or mix development manifests with release evidence.
    destination.mkdir(parents=True, exist_ok=False)
    inputs = destination / "Inputs"
    inputs.mkdir()
    for name in ("Sources", "Config"):
        shutil.copytree(source / name, inputs / name)
    for name in ("ipod.yml", "LICENSE"):
        shutil.copy2(source / name, inputs / name)
    smb.stage(inputs)
    (inputs / "ipod-smb.yml").write_text(OVERLAY)
    subprocess.run(["xcodegen", "generate", "--spec", "ipod-smb.yml"], cwd=inputs, check=True)
    print(inputs / "KaterTouch.xcodeproj")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path)
    parser.add_argument("--source", type=Path, default=smb.ROOT)
    args = parser.parse_args()
    stage(args.source.resolve(), args.destination.resolve())
