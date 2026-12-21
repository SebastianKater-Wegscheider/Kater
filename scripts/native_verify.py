"""Audit source-built link inputs and relink a new private hybrid framework."""
import argparse
import json
import os
from pathlib import Path
import re
import tempfile
import tomllib

import hybrid_link_map
import lgpl
import native_credits as credits
import native_rust
import rebuild_support
import relink

EXTRA_SOURCES = {
    "gnutls": {"libtasn1"},
    "libshaderc": {"glslang", "spirv-headers", "spirv-tools"},
    "libplacebo": {"pl-vulkan-headers", "pl-fast_float", "pl-glad", "pl-jinja", "pl-markupsafe"},
    "vulkan": {"mvk-spirv-cross", "mvk-spirv-tools", "mvk-spirv-headers", "mvk-vulkan-headers", "mvk-cereal"},
}


def check_load_commands(metadata, key, members):
    platform = key.split("/")[0]
    expected = {"macos": "1", "ios": "2", "tvos": "3"}[platform]
    # Rust may encode an older, compatible minimum with LC_VERSION_MIN_*.
    # Accept only the requested OS and verify the minimum of every object.
    legacy = {"MACOSX": "1", "IPHONEOS": "2", "TVOS": "3"}
    entries = re.findall(r"cmd LC_BUILD_VERSION\s+cmdsize \d+\s+platform (\d+)\s+minos ([\d.]+)", metadata)
    for kind, version in re.findall(r"cmd LC_VERSION_MIN_(\w+)\s+cmdsize \d+\s+version ([\d.]+)", metadata):
        entries.append((legacy.get(kind), version))
    lgpl.require(len(entries) == members > 0, "Missing or ambiguous target metadata for " + key)
    lgpl.require({p for p, _ in entries} == {expected}, "Incorrect target for " + key)

    def numeric(v):
        return tuple(map(int, v.split("."))) + (0,) * (2 - v.count("."))

    minimum = rebuild_support.TARGETS[platform][2]
    lgpl.require(all(numeric(v) <= numeric(minimum) for _, v in entries), "Minimum OS too high for " + key)
    return sorted({v for _, v in entries})


def target_check(path, key):
    _, arch = key.split("/")
    lgpl.require(lgpl.output("xcrun", "lipo", "-archs", path) == arch, f"CPU mismatch in {path}")
    metadata = lgpl.output("xcrun", "otool", "-l", path)
    members = [s for s in lgpl.output("xcrun", "ar", "-t", path).splitlines() if not s.startswith("__.SYMDEF")]
    try:
        return len(members), check_load_commands(metadata, key, len(members))
    except ValueError as exc:
        raise ValueError(f"{path.name}: {exc}") from exc


def check_receipt(base, key, dep, info, source_hash, *, partial=False):
    recipe = info["recipe"]
    lgpl.require(re.fullmatch(r"[a-f0-9]{64}", recipe) and
                 credits.digest(base / "recipes" / (recipe + ".py")) == recipe,
                 "Missing build recipe for " + dep)
    if "nativeRustSHA256" in info:
        lgpl.require(info["nativeRustSHA256"] == credits.digest(Path(native_rust.__file__)),
                     "Rust helper has changed")
    if dep == "libbluray":
        patches = lgpl.read(credits.INDEX.with_name("recipes.json"))["repositories"]["libbluray-build"]
        lgpl.require(info["patches"] == patches["sha256"], "Unverified libbluray patches")
    if dep == "libdovi" and not partial:
        evidence = base / "rust-evidence"
        pins = {}
        for file, sha in (("dolby_vision.lock", native_rust.DOVI_LOCK), ("library.lock", native_rust.STD_LOCK)):
            lock = native_rust.checked(evidence / file, sha)
            for entry in tomllib.loads(lock.read_text())["package"]:
                if "checksum" in entry:
                    pins[entry["name"] + "-" + entry["version"] + ".crate"] = entry["checksum"]
        lgpl.require(all(pins.get(name) == sha for name, sha in info["registry"].items()),
                     "Unexpected registry archive")
        native_rust.check_record(info, base)
        compiled = lgpl.read(evidence / "sources.json")
        selected = {tag + ".crate": row["sha256"] for tag, row in compiled.items()
                    if key.replace("/", "-") in row["targets"]}
        lgpl.require(selected and selected.items() <= info["registry"].items(), "Missing compiled Cargo sources")
        for name, sha in selected.items():
            native_rust.checked(evidence / name.removesuffix(".crate") / name, sha)
        native_rust.checked(base / "prefix" / key / "include/libdovi/rpu_parser.h", native_rust.HEADER)
    platform, arch = key.split("/")
    lgpl.require(info["target"] == arch + "-apple-" + platform + rebuild_support.TARGETS[platform][2],
                 "Wrong deployment target")
    required = {dep} | EXTRA_SOURCES.get(dep, set())
    lgpl.require(info["sources"] == {k: source_hash[k] for k in required}, "Unverified sources for " + dep)
    lgpl.require(info["commands"] and info["sdk"] and info["xcode"], "Missing build details for " + dep)


def inventory(inputs, base, slots, *, partial=False):
    index = relink.checked_inventory(inputs)
    source_hash = {row["id"]: row["sha256"] for row in lgpl.read(credits.INDEX)["archives"]}
    results = {}
    for key in slots:
        rows = index["slices"][key]
        report = {"libraries": {}, "pending": []}
        for row in rows:
            dep, name = row["component"], row["target"]
            if dep in ("mpv", "ffmpeg"):
                continue
            if dep in rebuild_support.PINS:
                folder = base / "support" / key / dep
                path = folder / (dep + ".a")
                info = lgpl.read(folder / "source.json")
                lgpl.require(info["commit"] == rebuild_support.PINS[dep] and info["id"] == dep
                             and info["sourceSHA256"] == source_hash[dep]
                             and info["platform"] + "/" + info["arch"] == key
                             and info["recipeSHA256"] == credits.digest(Path(rebuild_support.__file__)),
                             "Unverified source input for " + dep)
                expected = info["archiveSHA256"]
            else:
                path = base / "replace" / key / (name + ".a")
                record = base / "records" / key / (dep + ".json")
                if not record.is_file() and partial:
                    report["pending"].append(name)
                    continue
                info = lgpl.read(record)
                check_receipt(base, key, dep, info, source_hash, partial=partial)
                expected = info["archives"][name]
            lgpl.require(credits.digest(path) == expected, "Library digest mismatch for " + name)
            count, versions = target_check(path, key)
            report["libraries"][name] = dict(
                component=dep, sha256=expected, objectPlatformRecords=count, minimumVersions=versions,
                originalSHA256=row["sha256"], recipeSHA256=info.get("recipeSHA256") or info["recipe"],
                sameAsOriginal=expected == row["sha256"])
        results[key] = report
        print(key, len(report["libraries"]), "checked,", len(report["pending"]), "pending", flush=True)
    return results


def confirm_selected(libraries, replacements):
    expected = {name: row["sha256"] for name, row in libraries.items()}
    used = {name: row["archiveSHA256"] for name, row in replacements.items()}
    lgpl.require(used == expected and used, "Incomplete replacement")


def prove(inputs, kit, base, out):
    platforms = list(rebuild_support.TARGETS)
    slots = [platform + "/" + arch for platform in platforms for arch in lgpl.ARCHES[platform]]
    report = inventory(inputs, base, slots)
    # Resolve exclusively from the checked local set. The original kit still
    # supplies the locally compiled mpv and FFmpeg and verifies the baseline.
    with tempfile.TemporaryDirectory(dir=base) as temp:
        replacements = Path(temp)
        for key in slots:
            (replacements / key).mkdir(parents=True)
            for name, row in report[key]["libraries"].items():
                if row["component"] not in rebuild_support.PINS:
                    os.link(base / "replace" / key / (name + ".a"), replacements / key / (name + ".a"))
        relink.rebuild(inputs, kit, out, platforms, replacements, base / "support", symbols=True)
        actual = lgpl.read(out / "relink.json")
        for key in slots:
            confirm_selected(report[key]["libraries"], actual[key]["replacements"])
            platform, arch = key.split("/")
            original = lgpl.binary_for(inputs / "MPVUI/Libmpv.xcframework", platform)
            rows = relink.checked_inventory(inputs)["slices"][key]
            libs, _ = relink.select(rows, key, kit, replacements, base / "support")
            replay = relink.link(key, original, libs, out / "Replay" / key, separate_inputs=True)
            members = hybrid_link_map.live_members(replay.parent / "link.map")
            before = hybrid_link_map.sections(out / "Evidence" / key / "Libmpv")
            after = hybrid_link_map.sections(replay)
            lgpl.require(before["__TEXT,__text"] == after["__TEXT,__text"], "Link replay differs " + key)
            report[key]["codeSHA256"] = before["__TEXT,__text"][2]
            report[key]["differentSections"] = sorted(k for k in before.keys() | after.keys()
                                                       if before.get(k) != after.get(k))
            (replay.parent / "sections.json").write_text(json.dumps(dict(merged=before, replay=after), indent=2))
            # The two original source recipes use the upstream lowercase .a names.
            by_archive = {path.stem: row["target"] for path, row in zip(libs, rows)}
            lgpl.require(len(by_archive) == len(rows), "Ambiguous archive filename")
            members = {by_archive[name]: obj for name, obj in members.items()}
            (replay.parent / "objects.json").write_text(json.dumps(members, indent=2, sort_keys=True))
            inactive = {row["target"] for row in rows} - members.keys()
            lgpl.require(inactive == {"Libcrypto", "Libssl"}, f"Active library set changed on {key}: {inactive}")
            report[key]["objects"] = {name: len(live) for name, live in members.items()}
    (out / "verified.json").write_text(json.dumps(report, indent=2, sort_keys=True) + "\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("inputs", type=Path)
    parser.add_argument("base", type=Path)
    parser.add_argument("--kit", type=Path)
    parser.add_argument("--out", type=Path)
    parser.add_argument("--platform", action="append", choices=rebuild_support.TARGETS, help="Limit inspection only")
    parser.add_argument("--inventory", action="store_true", help="Inspect intermediate results only")
    args = parser.parse_args()
    if args.inventory:
        if args.kit or args.out:
            parser.error("--inventory does not create a framework")
        platforms = args.platform or list(rebuild_support.TARGETS)
        keys = [platform + "/" + arch for platform in platforms for arch in lgpl.ARCHES[platform]]
        result = inventory(args.inputs, args.base, keys, partial=True)
        (args.base / "inventory.json").write_text(json.dumps(result, indent=2) + "\n")
    elif args.kit and args.out:
        if args.platform:
            parser.error("A replacement framework requires all Apple platforms")
        prove(args.inputs.resolve(), args.kit.resolve(), args.base.resolve(), args.out.resolve())
    else:
        parser.error("Provide --kit and --out or use --inventory")


if __name__ == "__main__":
    os.umask(0o077)
    main()
