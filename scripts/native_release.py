"""Bind a reviewed source build to the regular hybrid archive and its offline source pack."""
import argparse
import copy
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import tempfile
import tomllib

import compare_playback
import hybrid_link_map
import lgpl
from lgpl import read, require
from native_credits import INDEX, digest
import native_notices
import native_rust
import native_symbols
import native_verify
import rebuild_support
import relink

LOCK = Path(__file__).with_name("lgpl") / "source-build.json"
FRAMEWORK = Path("MPVUI/Libmpv.xcframework")
SLOTS = {p + "/" + a for p, arches in lgpl.ARCHES.items() for a in arches}


def write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, sort_keys=True, indent=2) + "\n")


def identity(value):
    return hashlib.sha256(json.dumps(value, sort_keys=True, separators=(",", ":")).encode()).hexdigest()


def default_build(root):
    """Keep earlier builds available for comparison when updating the release lock."""
    version = root / identity(read(LOCK))
    return version if version.is_dir() else root


def tree(path):
    files = sorted(path.rglob("*"))
    require(path.is_dir() and not any(p.is_symlink() for p in files), "Invalid release evidence directory")
    return identity({p.relative_to(path).as_posix(): digest(p) for p in files if p.is_file()})


def validate_quality(report, original, replacement):
    require(original != replacement and report["libraries"] == {"original": original, "replacement": replacement},
            "Playback comparison belongs to different frameworks")
    results = report["comparisons"]
    require(report["framesPerCase"] == compare_playback.FPS and
            set(results) == set(compare_playback.CASES) | {"dts", "truehd", "surround", "uhd"},
            "Incomplete playback comparison")
    for case, row in results.items():
        a = row["original"]
        require(a and a == row["replacement"], "Playback difference in " + case)
        if case in compare_playback.CASES:
            require(a["bytes"] == compare_playback.FPS * compare_playback.FRAME, "Invalid frame count")
        elif case == "uhd":
            require(a["decoder"] == "videotoolbox-copy" and a["output"] == "3840x2160 BGR0" and
                    len(a["frameSHA256"]) == len(set(a["frameSHA256"])) == compare_playback.FPS,
                    "Invalid UHD output")
        elif case == "surround":
            require(a["samplesPerChannel"] == 48000 and len(a["channelSHA256"]) == len(set(a["channelSHA256"])) == 6,
                    "Invalid surround output")
        else:
            require(185000 <= a["bytes"] <= 200000, "Invalid PCM output")
    require(results["dts"]["original"] != results["truehd"]["original"], "Repeated stereo output")


def selection(reference, verified):
    require(set(reference["slices"]) == set(verified) == SLOTS, "Missing Apple variant")
    selected = copy.deepcopy(reference)
    for key, rows in selected["slices"].items():
        proof = verified[key]
        libs = proof["libraries"]
        expected = {r["target"] for r in rows if r["component"] not in ("mpv", "ffmpeg")}
        require(not proof["pending"] and set(libs) == expected and
                len(libs) == (21 if key.startswith("macos/") else 20), "Incomplete support set " + key)
        require(set(proof["objects"]) == {r["target"] for r in rows} - {"Libssl", "Libcrypto"} and
                all(n > 0 for n in proof["objects"].values()), "Changed live library set " + key)
        for row in rows:
            if row["target"] in libs:
                lib = libs[row["target"]]
                require(lib["component"] == row["component"] and lib["originalSHA256"] == row["sha256"]
                        and not lib["sameAsOriginal"] and lib["sha256"] != row["sha256"],
                        "Unexpected original archive " + row["target"])
                row["sha256"] = lib["sha256"]
    return selected


def combined(index):
    return {key: {r["target"]: r["sha256"] for r in rows} for key, rows in index["slices"].items()}


def collect_sources(base, dest, proof):
    # Keep path-bearing compiler logs out of the source companion.
    for key, info in proof.items():
        for dep in sorted({v["component"] for v in info["libraries"].values()}):
            if dep in rebuild_support.PINS:
                receipt = read(base / "support" / key / dep / "source.json")
            else:
                receipt = read(base / "records" / key / (dep + ".json"))
                recipe = receipt["recipe"] + ".py"
                require(re.fullmatch(r"[a-f0-9]{64}\.py", recipe), "Invalid recipe name")
                (dest / "recipes").mkdir(parents=True, exist_ok=True)
                shutil.copyfile(base / "recipes" / recipe, dest / "recipes" / recipe)
                # Reproduce the commands using the linked recipe. Exclude host paths and PATH.
                for field in ("commands", "cross"):
                    receipt.pop(field, None)
            write(dest / "records" / key / (dep + ".json"), receipt)
    src, rust = base / "rust-evidence", dest / "Rust"
    rust.mkdir()
    for name in ("sources.json", "library.lock", "dolby_vision.lock"):
        shutil.copyfile(src / name, rust / name)
    for tag, row in read(src / "sources.json").items():
        require(re.fullmatch(r"[a-zA-Z0-9_.+-]+", tag) and tag == row["name"] + "-" + row["version"]
                and row["notices"] and set(row["targets"]) == {s.replace("/", "-") for s in SLOTS},
                "Incomplete compiled crate evidence")
        archive = native_rust.checked(src / tag / (tag + ".crate"), row["sha256"])
        shutil.copyfile(archive, rust / archive.name)
    manifest = native_rust.checked(base / "tools/rust.toml", native_rust.CHANNEL_HASH)
    asset = tomllib.loads(manifest.read_text())["pkg"]["rust-src"]["target"]["*"]
    shutil.copyfile(manifest, rust / "channel.toml")
    shutil.copyfile(native_rust.checked(base / "tools/rust-src.tar.xz", asset["xz_hash"]), rust / "rust-src.tar.xz")
    shutil.copyfile(native_rust.checked(base / "tools/rpu_parser.h", native_rust.HEADER), rust / "rpu_parser.h")
    native_notices.collect(base, rust)
    write(dest / "verified.json", proof)
    shutil.copyfile(base / "quality.json", dest / "quality.json")


def candidate(inputs, base, dest):
    """Review independent link and source evidence before copying any binary."""
    original = inputs / FRAMEWORK
    lgpl.verify_inputs(original, inputs / "NativeEvidence")
    reference = relink.checked_inventory(inputs)
    final = base / "Final/Inputs"
    proof = read(final / "verified.json")
    selected = selection(reference, proof)
    fresh = native_verify.inventory(inputs, base, sorted(SLOTS))
    record = read(original / "build-record.json")
    require(combined(reference) == record["combinedInputs"], "Unexpected reference inputs")
    private = dict(record, nativeInputFingerprint="private-relink", combinedInputs=combined(selected))
    require(read(final / FRAMEWORK / "build-record.json") == private, "Unexpected comparison build record")
    linked = read(final / "relink.json")
    require(set(linked) == SLOTS, "Missing link records")
    binaries, symbols = {}, {}
    for platform, arches in lgpl.ARCHES.items():
        source = lgpl.binary_for(final / FRAMEWORK, platform)
        binaries[platform] = lgpl.check_binary(source, arches)
        symbols[platform] = native_symbols.verify(
            source, final / "Symbols" / platform / native_symbols.BUNDLE, arches)
        for arch in arches:
            key = platform + "/" + arch
            require(fresh[key]["libraries"] == proof[key]["libraries"], "Mismatched build receipts " + key)
            native_verify.confirm_selected(fresh[key]["libraries"], linked[key]["replacements"])
            binary = final / "Evidence" / key / "Libmpv"
            require(digest(binary) == linked[key]["sha256"] and
                    digest(binary.parent / "link.map") == linked[key]["mapSHA256"], "Stale link evidence " + key)
            with tempfile.TemporaryDirectory() as temp:
                thin = source
                if len(arches) > 1:
                    thin = Path(temp) / "Libmpv"
                    lgpl.run("xcrun", "lipo", source, "-thin", arch, "-output", thin)
                require(digest(thin) == digest(binary), "Framework differs from linked output " + key)
            require(relink.exported(source, arch) == relink.exported(lgpl.binary_for(original, platform), arch),
                    "Changed mpv exports " + key)
            replay = final / "Replay" / key
            code = hybrid_link_map.sections(binary)["__TEXT,__text"]
            require(code == hybrid_link_map.sections(replay / "Libmpv")["__TEXT,__text"] and
                    code[2] == proof[key]["codeSHA256"], "Code replay differs " + key)
            names = {r["component"] if r["component"] in rebuild_support.PINS else r["target"]: r["target"]
                     for r in reference["slices"][key]}
            live = hybrid_link_map.live_members(replay / "link.map")
            require({names[k]: len(v) for k, v in live.items()} == proof[key]["objects"], "Changed link map " + key)
    baseline = digest(lgpl.binary_for(original, "macos"))
    validate_quality(read(base / "quality.json"), baseline, binaries["macos"])
    collect_sources(base, dest, proof)
    return dict(schema=2, symbols=symbols, reference=lgpl.NATIVE_INPUTS, referenceRecord=identity(record),
                referenceInventory=identity(reference), referenceMac=baseline, binaries=binaries,
                inputs=identity(combined(selected)), evidence=tree(dest),
                baseNotices=digest(inputs / "PlayerNotices.txt"))


def release_attribution(fingerprint):
    names = {row["id"]: row["name"] for row in read(INDEX)["archives"]}
    return (f"Native build {fingerprint}\nBase recipe {lgpl.NATIVE_INPUTS}\n"
            f"This build uses {names['gnutls']} and {names['libtasn1']} from source.\n"
            "The mpvkit download links below identify the original comparison build.")


def install(inputs, base):
    require((base / "Final/Inputs/verified.json").is_file(),
            "Missing verified source build. See docs/NATIVE-FROM-SOURCE.md or supply --source-build")
    expected = read(LOCK)
    sources = inputs.parent / "PlayerSources"
    dest = sources / "SourceBuild"
    require(candidate(inputs, base, dest) == expected, "Source build differs from the reviewed release lock")
    evidence = inputs / "NativeEvidence"
    framework = inputs / FRAMEWORK
    ref = read(evidence / "LinkInputs.json")
    index = selection(ref, read(dest / "verified.json"))
    record = read(framework / "build-record.json")
    write(evidence / "ReferenceBuild.json", record)
    write(evidence / "ReferenceLinkInputs.json", ref)
    fingerprint = identity(expected)
    index["nativeInput"] = fingerprint
    write(evidence / "LinkInputs.json", index)
    write(sources / "LinkInputs.json", index)
    for platform, sha in expected["binaries"].items():
        src = lgpl.binary_for(base / "Final/Inputs" / FRAMEWORK, platform)
        binary = lgpl.binary_for(framework, platform).resolve()
        require(framework.resolve() in binary.parents, "External framework path")
        shutil.copyfile(src, binary)
        require(digest(binary) == sha, "Changed framework during staging")
    write(framework / "build-record.json", dict(record, nativeInputFingerprint=fingerprint,
                                               combinedInputs=combined(index)))
    notes = inputs / "PlayerNotices.txt"
    text = notes.read_text().replace("Native build " + lgpl.NATIVE_INPUTS, release_attribution(fingerprint), 1)
    notes.write_text(text + "\n\n" + (dest / "Rust/AdditionalNotices.txt").read_text())
    sums = sources / "SHA256SUMS"
    sums.write_text("".join(f"{digest(p)}  {p.relative_to(sources)}\n" for p in sorted(sources.rglob("*"))
                            if p.is_file() and p != sums))
    verify(inputs)
    print("Verified source-built hybrid", fingerprint, flush=True)


def verify_framework(inputs, platform):
    lock = read(LOCK)
    fingerprint = identity(lock)
    framework = inputs / FRAMEWORK
    record = read(framework / "build-record.json")
    require(record["nativeInputFingerprint"] == fingerprint and
            identity(record["combinedInputs"]) == lock["inputs"], "Unreviewed native build")
    require(digest(lgpl.binary_for(framework, platform)) == lock["binaries"][platform],
            "Unreviewed framework for " + platform)
    return fingerprint


def verify(inputs):
    """Verify from frozen files alone, including after the compiler workspace is gone."""
    evidence = inputs / "NativeEvidence"
    sources = inputs.parent / "PlayerSources"
    dest = sources / "SourceBuild"
    lock = read(LOCK)
    fingerprint = identity(lock)
    require(lock["schema"] == 2 and set(lock["symbols"]) == set(lgpl.ARCHES) and
            lock["reference"] == lgpl.NATIVE_INPUTS and
            read(sources / "lgpl" / LOCK.name) == lock, "Unreviewed release lock")
    require(tree(dest) == lock["evidence"], "Changed source build evidence")
    record = read(evidence / "ReferenceBuild.json")
    reference = read(evidence / "ReferenceLinkInputs.json")
    require(identity(record) == lock["referenceRecord"] and identity(reference) == lock["referenceInventory"],
            "Unreviewed reference record")
    lgpl.verify_reference(record, evidence)
    selected = selection(reference, read(dest / "verified.json"))
    selected["nativeInput"] = fingerprint
    require(selected == read(evidence / "LinkInputs.json") == read(sources / "LinkInputs.json"),
            "Incorrect source-built inventory")
    require(read(inputs / FRAMEWORK / "build-record.json") ==
            dict(record, nativeInputFingerprint=fingerprint, combinedInputs=combined(selected)),
            "Incorrect native build record")
    validate_quality(read(dest / "quality.json"), lock["referenceMac"], lock["binaries"]["macos"])
    notes = (inputs / "PlayerNotices.txt").read_text()
    extra = "\n\n" + (dest / "Rust/AdditionalNotices.txt").read_text()
    require(notes.endswith(extra), "Missing source build notices")
    base = notes.removesuffix(extra).replace(release_attribution(fingerprint), "Native build " + lgpl.NATIVE_INPUTS, 1)
    require(hashlib.sha256(base.encode()).hexdigest() == lock["baseNotices"] and fingerprint in notes,
            "Incomplete source build attribution")
    for platform in lgpl.ARCHES:
        verify_framework(inputs, platform)
    return fingerprint


def main():
    parser = argparse.ArgumentParser(description="Review a new source build and print its proposed lock")
    parser.add_argument("inputs", type=Path, help="Reference Inputs produced with --prepare-only")
    parser.add_argument("base", type=Path, help="Source build with Final/Inputs and quality.json")
    parser.add_argument("proposal", type=Path, help="New file for review outside the release lock")
    args = parser.parse_args()
    require(args.proposal.resolve() != LOCK.resolve() and not args.proposal.exists(), "Use a fresh proposal path")
    with tempfile.TemporaryDirectory() as tmp:
        lock = candidate(args.inputs.resolve(), args.base.resolve(), Path(tmp) / "SourceBuild")
    write(args.proposal, lock)
    print("Proposed native build", identity(lock))


if __name__ == "__main__":
    os.umask(0o077)
    main()
