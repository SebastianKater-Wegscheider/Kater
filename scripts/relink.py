#!/usr/bin/env python3
"""Offline Libmpv relinking for private builds. Never change the release verifier."""
import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

import lgpl
import native_symbols
import native_credits as credits
from rebuild_support import PINS, TARGETS

FFMPEG = "avcodec avdevice avfilter avformat avutil swresample swscale".split()
FRAMEWORKS = ("AVFoundation AudioToolbox CoreAudio CoreFoundation CoreGraphics CoreMedia "
              "CoreImage CoreText CoreVideo Foundation IOSurface Metal QuartzCore Security VideoToolbox").split()


def dependency_files(store, key, dep, expected):
    folder = store / "products/dependencies" / dep["id"] / key.replace("/", "-")
    hashes = {x["target"]: expected[x["target"]] for x in dep["runtime"]}
    for index in sorted(folder.glob("*/coverage.json")):
        report = lgpl.read(index)
        if (report["runtimeDigests"] != hashes or report["sdkDigest"] != dep["sha256"]
                or report["slice"] + "/" + report["architecture"] != key or report["component"] != dep["id"]):
            continue
        by_hash = {credits.digest(p): p for p in (index.parent / "lib").glob("*.a")}
        if all(d in by_hash for d in hashes.values()):
            return [(target, by_hash[hashes[target]]) for target in sorted(hashes)]
    raise ValueError(f"No matching {dep['id']} libraries for {key}")


def freeze(inputs, folder=None):
    """Match every supplied library, including the third-party archives, before linking."""
    evidence = inputs / "NativeEvidence"
    framework = inputs / "MPVUI/Libmpv.xcframework"
    lgpl.verify_inputs(framework, evidence)
    lock = lgpl.read(evidence / "Inputs.lock.json")
    rows = credits.inventory(lgpl.NATIVE_INPUTS, lock["apple"]["dependencies"])
    refs = {r["id"]: [s["id"] for s in rows if s["id"] == r["id"] or s["group"] == r["id"]]
            for r in rows if r["group"] == "apple"}
    products = {(r["slice"]["id"] + "/" + r["architecture"], r["component"]):
                lgpl.STORE / r["directory"] for r in lgpl.read(lgpl.STORE / "thin-products.json")}
    result = {}
    for key, expected in lgpl.read(framework / "build-record.json")["combinedInputs"].items():
        libs = [("mpv", "mpv", products[key, "mpv"] / "lib/libmpv.a")]
        libs.extend(("ffmpeg", lib, products[key, "ffmpeg"] / f"lib/lib{lib}.a") for lib in FFMPEG)
        for dep in sorted(lock["apple"]["dependencies"], key=lambda d: d["id"]):
            if key.split("/")[0] in dep["slices"]:
                libs.extend((dep["id"], target, path)
                            for target, path in dependency_files(lgpl.STORE, key, dep, expected))
        lgpl.require(len(libs) == len(expected) and {r[1] for r in libs} == set(expected), "Wrong input list")
        records = []
        for dep, target, path in libs:
            dest = path
            if folder:
                dest = folder / key / (target + ".a")
                dest.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(path, dest)
            lgpl.require(credits.digest(dest) == expected[target], f"Stale {key}/{target}")
            records.append(dict(component=dep, target=target, sha256=expected[target],
                                references=refs.get(dep, [])))
        result[key] = records
    report = {"nativeInput": lgpl.NATIVE_INPUTS, "slices": result,
              "references": {row["id"]: row["sha256"] for row in rows}}
    (evidence / "LinkInputs.json").write_text(json.dumps(report, indent=2) + "\n")
    return report


def verify_inventory(inputs):
    evidence = inputs / "NativeEvidence"
    sources = inputs.parent / "PlayerSources"
    lgpl.require(credits.digest(evidence / "LinkInputs.json") == credits.digest(sources / "LinkInputs.json"),
                 "Source and framework inventories differ")
    checked_inventory(inputs)


def checked_inventory(inputs):
    evidence = inputs / "NativeEvidence"
    index = lgpl.read(evidence / "LinkInputs.json")
    lock = lgpl.read(evidence / "Inputs.lock.json")
    deps = lock["apple"]["dependencies"]
    refs = credits.inventory(lgpl.NATIVE_INPUTS, deps)
    lgpl.require(index["nativeInput"] == lgpl.NATIVE_INPUTS and
                 index["references"] == {r["id"]: r["sha256"] for r in refs}, "Mismatched sources")
    combined = lgpl.read(inputs / "MPVUI/Libmpv.xcframework/build-record.json")["combinedInputs"]
    lgpl.require(set(index["slices"]) == set(combined), "Missing link inventory")
    for key, hashes in combined.items():
        expected = [("mpv", "mpv")] + [("ffmpeg", lib) for lib in FFMPEG]
        for dep in sorted(deps, key=lambda d: d["id"]):
            if key.split("/")[0] in dep["slices"]:
                expected.extend((dep["id"], target) for target in sorted(r["target"] for r in dep["runtime"]))
        rows = [{"component": dep, "target": name, "sha256": hashes[name],
                 "references": [r["id"] for r in refs if r["id"] == dep or r["group"] == dep]}
                for dep, name in expected]
        lgpl.require(index["slices"][key] == rows, "Wrong link inputs for " + key)
    return index


def select(records, key, kit, replacements, support):
    libs, used = [], {}
    for r in records:
        dep, name = r["component"], r["target"]
        lgpl.require(re.fullmatch("[A-Za-z0-9_]+", name), "Invalid target")
        original = kit / key / (name + ".a")
        lgpl.require(credits.digest(original) == r["sha256"], "Changed original " + name)
        selected = original
        if support and dep in PINS:
            sub = support / key / dep
            info = lgpl.read(sub / "source.json")
            selected = sub / (dep + ".a")
            lgpl.require(info["commit"] == PINS[dep] and info["id"] == dep
                         and info["recipeSHA256"] == credits.digest(Path(__file__).with_name("rebuild_support.py"))
                         and info["platform"] + "/" + info["arch"] == key
                         and info["sourceSHA256"] == next(x["sha256"] for x in lgpl.read(credits.INDEX)["archives"]
                                                          if x["id"] == dep)
                         and info["archiveSHA256"] == credits.digest(selected), "Invalid source rebuild")
            used[name] = info
        if replacements and (replacements / key / (name + ".a")).exists():
            lgpl.require(name not in used, "Ambiguous replacement " + name)
            selected = replacements / key / (name + ".a")
            used[name] = {"archiveSHA256": credits.digest(selected), "origin": "local override"}
        libs.append(selected)
    return libs, used


def check_objects(link_map, changed):
    """A static input can be ignored by the linker. Verify selected objects for our two builds."""
    objects = {"libluajit": "lj_vm.o", "libuavs3d": "uavs3d.c.o"}
    # Symbol names further down the map may contain non-UTF-8 bytes.
    with link_map.open("rb") as stream:
        entries = set()
        for line in stream:
            if line.startswith(b"# Sections:"):
                break
            if line.startswith(b"[") and b"merged.a(" in line:
                entries.add(line.rstrip().rsplit(b"merged.a(", 1)[-1])
    for info in changed.values():
        if info.get("id") in objects:
            name = objects[info["id"]]
            lgpl.require((name + ")").encode() in entries, "Missing linked object " + name)


def exported(path, arch):
    return sorted(set(lgpl.output("xcrun", "nm", "-arch", arch, "-gUj", path).splitlines()))


def link(key, original, libs, dest, *, separate_inputs=False, symbols_bundle=False):
    platform, arch = key.split("/")
    _, sdk, minimum = TARGETS[platform]
    sdk_root = Path(lgpl.output("xcrun", "--sdk", sdk, "--show-sdk-path"))
    symbols = exported(original, arch)
    lgpl.require("_mpv_create" in symbols and all(re.fullmatch("_mpv(ui)?_[a-zA-Z0-9_]+", s) for s in symbols),
                 "Unexpected native exports")
    dest.mkdir(parents=True)
    (dest / "exports.txt").write_text("\n".join(symbols) + "\n")
    system = FRAMEWORKS + (["AppKit", "OpenGL", "IOKit"] if platform == "macos" else ["UIKit", "OpenGLES"])
    args = ["-target", f"{arch}-apple-{platform}{minimum}", "-isysroot", sdk_root]
    for framework in system:
        args += ["-framework", framework]
    args += ["-lc++", "-lbz2", "-liconv", "-lexpat", "-lresolv", "-lxml2", "-lz"]
    if platform == "macos":
        swift = Path(lgpl.output("xcode-select", "-p")) / "Toolchains/XcodeDefault.xctoolchain/usr/lib/swift/macosx"
        args += ["-L", swift, "-L", sdk_root / "usr/lib/swift", "-Wl,-rpath,/usr/lib/swift"]
    # Reproduce MPVUI's static merge order, dead stripping and exact public interface.
    # Do not force-load mutually exclusive objects from the support archives.
    with tempfile.TemporaryDirectory() as work:
        merged = Path(work) / "merged.a"
        # A diagnostic replay can keep the library names in the object map.
        # Leave the actual replacement build on the original merged recipe.
        if not separate_inputs:
            lgpl.run("xcrun", "libtool", "-static", "-D", "-o", merged, *libs)
        lgpl.run("/usr/bin/clang", *args, "-dynamiclib", "-Wl,-u,_avcodec_license",
                 "-Wl,-u,_avcodec_configuration", "-Wl,-dead_strip", "-Wl,-dead_strip_dylibs",
                 "-Xlinker", "-oso_prefix", "-Xlinker", str(merged.parent) + "/",
                 "-Xlinker", "-install_name", "-Xlinker", lgpl.INSTALL_NAME,
                 "-Xlinker", "-exported_symbols_list", "-Xlinker", dest / "exports.txt",
                 "-Xlinker", "-map", "-Xlinker", dest / "link.map", "-o", dest / "Libmpv",
                 *(v for name in symbols for v in ("-Xlinker", "-u", "-Xlinker", name)),
                 *(libs if separate_inputs else [merged]))
        if symbols_bundle:
            native_symbols.generate(dest / "Libmpv", work)
    binary = dest / "Libmpv"
    lgpl.require(exported(binary, arch) == symbols, "The public interface changed")
    lgpl.check_binary(binary, [arch])
    lgpl.require(not re.search(r"^_f?stat(v?fs)(\$|$)", lgpl.output("xcrun", "nm", "-uj", binary), re.M),
                 "Review disk-space API usage")
    return binary


def rebuild(inputs, kit, out, platforms, replacements=None, support=None, *, symbols=False):
    baseline = inputs / "MPVUI/Libmpv.xcframework"
    lgpl.verify_inputs(baseline, inputs / "NativeEvidence")
    record = lgpl.read(baseline / "build-record.json")
    index = checked_inventory(inputs)
    rebuild_checked(inputs, kit, out, platforms, index, record, replacements, support, symbols=symbols)


def rebuild_checked(inputs, kit, out, platforms, index, record, replacements=None, support=None, *, symbols=False):
    """Use a verified inventory. A recipient bundle already contains the final selected inputs."""
    baseline = inputs / "MPVUI/Libmpv.xcframework"
    outputs = {}
    if replacements:
        supplied = {p.relative_to(replacements).as_posix() for p in replacements.rglob("*.a")}
        allowed = {key + "/" + lib + ".a" for key, libs in record["combinedInputs"].items()
                   if key.split("/")[0] in platforms for lib in libs}
        lgpl.require(supplied and supplied <= allowed, "No matching archives or unknown replacement")
    out.mkdir(parents=True)
    shutil.copytree(inputs / "MPVUI", out / "MPVUI", symlinks=True)
    new = out / "MPVUI/Libmpv.xcframework"
    for platform in platforms:
        original = lgpl.binary_for(baseline, platform)
        binaries = []
        for arch in lgpl.ARCHES[platform]:
            key = platform + "/" + arch
            rows = index["slices"][key]
            expected = record["combinedInputs"][key]
            lgpl.require(len(expected) == len(rows) and {r["target"]: r["sha256"] for r in rows} == expected,
                         "Input records differ from the original build")
            libs, changed = select(rows, key, kit, replacements, support)
            print("Linking", key, sorted(changed), flush=True)
            binary = link(key, original, libs, out / "Evidence" / key, symbols_bundle=symbols)
            check_objects(binary.parent / "link.map", changed)
            binaries.append(binary)
            outputs[key] = {"replacements": changed, "sha256": credits.digest(binary),
                            "mapSHA256": credits.digest(binary.parent / "link.map")}
            for name, info in changed.items():
                expected[name] = info["archiveSHA256"]
        result = lgpl.binary_for(new, platform).resolve()
        lgpl.require(new.resolve() in result.parents, "External framework path")
        if len(binaries) == 1:
            shutil.copyfile(binaries[0], result)
        else:
            lgpl.run("xcrun", "lipo", "-create", *binaries, "-output", result)
        lgpl.check_binary(result, lgpl.ARCHES[platform])
        if symbols:
            native_symbols.assemble(out, platform, result, binaries)
        identical = credits.digest(result) == credits.digest(original)
        print(platform, "byte-identical" if identical else "changed", flush=True)
        for arch in lgpl.ARCHES[platform]:
            outputs[platform + "/" + arch]["platformIdentical"] = identical
    record["nativeInputFingerprint"] = "private-relink"
    (new / "build-record.json").write_text(json.dumps(record, indent=2) + "\n")
    (out / "relink.json").write_text(json.dumps(outputs, indent=2) + "\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("inputs", type=Path, help="Frozen Inputs with MPVUI and NativeEvidence")
    parser.add_argument("kit", type=Path, help="Static link inputs, separate from the source distribution")
    parser.add_argument("--collect", action="store_true", help="Collect from local mpvbuild products")
    parser.add_argument("--out", type=Path, help="New private output directory")
    parser.add_argument("--platform", action="append", choices=TARGETS)
    parser.add_argument("--replace", type=Path, help="Local overrides in <platform>/<arch>/<target>.a")
    parser.add_argument("--support", type=Path, help="Output of rebuild_support.py")
    args = parser.parse_args()
    if not args.collect and not args.out:
        parser.error("Use --collect, --out, or both")
    if args.collect:
        args.kit.mkdir(parents=True)
        freeze(args.inputs, args.kit)
    if args.out:
        rebuild(args.inputs, args.kit, args.out, args.platform or TARGETS, args.replace, args.support)


if __name__ == "__main__":
    os.umask(0o077)
    try:
        main()
    except (OSError, KeyError, ValueError, subprocess.CalledProcessError) as error:
        raise SystemExit(f"Relink failed: {error}")
