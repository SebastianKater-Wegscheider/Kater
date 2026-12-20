#!/usr/bin/env python3
"""Replay the private hybrid link with named inputs and compare it to the shipped native code."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import tempfile

import lgpl
import native_credits as credits
import relink


def live_members(path):
    # Object lists can include dead code. Count only objects with a nonempty live symbol.
    files, live = {}, {}
    reading = False
    with path.open(encoding="utf-8", errors="replace") as data:
        for line in data:
            if line.startswith("# Dead Stripped Symbols:"):
                break
            if line.startswith("# Symbols:"):
                reading = True
            if not reading:
                match = re.match(r"^\[\s*(\d+)\] .*/([^/]+)\.a\((.+)\)$", line)
                if match:
                    files[match[1]] = (match[2], match[3])
            else:
                match = re.match(r"^0x\w+\s+(0x\w+)\s+\[\s*(\d+)\]", line)
                if match and int(match[1], 16) and match[2] in files:
                    lib, member = files[match[2]]
                    live.setdefault(lib, set()).add(member)
    lgpl.require("mpv" in live and "avcodec" in live, "Link map has no player code")
    return {lib: sorted(members) for lib, members in live.items()}


def sections(thin):
    desc = lgpl.output("xcrun", "otool", "-l", thin)
    parts = {}
    with thin.open("rb") as binary:
        for name, seg, addr, size, offset in re.findall(
                r"sectname (\S+)\s+segname (\S+)\s+addr (\S+)\s+size (\S+)\s+offset (\d+)", desc):
            if int(offset) and int(size, 16):
                binary.seek(int(offset))
                data = binary.read(int(size, 16))
                lgpl.require(len(data) == int(size, 16), "Short Mach-O section")
                parts[seg + "," + name] = [addr, size, hashlib.sha256(data).hexdigest()]
    lgpl.require("__TEXT,__text" in parts, "Missing code section")
    return parts


def replay(inputs, kit, out):
    framework = inputs / "MPVUI/Libmpv.xcframework"
    lgpl.verify_inputs(framework, inputs / "NativeEvidence")
    index = relink.checked_inventory(inputs)
    out.mkdir(parents=True)
    report = {}
    for key, records in index["slices"].items():
        platform, arch = key.split("/")
        original = lgpl.binary_for(framework, platform)
        libs, _ = relink.select(records, key, kit, None, None)
        with tempfile.TemporaryDirectory() as work:
            dest = Path(work) / "separate"
            rebuilt = relink.link(key, original, libs, dest, separate_inputs=True)
            thin = original
            if len(lgpl.ARCHES[platform]) > 1:
                thin = Path(work) / "baseline"
                lgpl.run("/usr/bin/lipo", original, "-thin", arch, "-output", thin)
            before, after = sections(thin), sections(rebuilt)
            diff = sorted(k for k in before.keys() | after.keys() if before.get(k) != after.get(k))
            live = live_members(dest / "link.map")
            targets = {record["target"] for record in records}
            lgpl.require(live.keys() <= targets, "Unexpected contributing archive")
            folder = out / key
            folder.mkdir(parents=True)
            (folder / "objects.json").write_text(json.dumps(live, indent=2, sort_keys=True) + "\n")
            (folder / "sections.json").write_text(json.dumps(dict(baseline=before, replay=after), indent=2) + "\n")
            report[key] = dict(framework=credits.digest(original), inputs=len(records),
                               liveObjects={k: len(v) for k, v in live.items()},
                               noLiveSymbols=sorted(targets - live.keys()), differentSections=diff,
                               codeMatch="__TEXT,__text" not in diff, sections=len(before))
            print(key, len(live), "contributors. Different sections:", diff, flush=True)
    (out / "comparison.json").write_text(json.dumps(report, indent=2, sort_keys=True) + "\n")
    lgpl.require(all(row["codeMatch"] for row in report.values()), "Replay differs in machine code")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("inputs", type=Path)
    parser.add_argument("kit", type=Path)
    parser.add_argument("out", type=Path)
    args = parser.parse_args()
    os.umask(0o077)
    replay(args.inputs.resolve(), args.kit.resolve(), args.out)
