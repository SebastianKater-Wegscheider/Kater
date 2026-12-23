"""Private iOS 15 candidate from pinned MPVUI sources and local static libraries."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

import lgpl
import native_build
import native_rust
import native_verify
import rebuild_support
import touch_native

HERE = Path(__file__).parent
DOVI = "435fb02081fa37183197f9fdc5541e45e3d547823886dda49a3fad39eb58937f"
REMAPPED_DOVI = "851b3420a487504ecb02d6a51103138d4b0bcb2f6771b18503b3e6ee4836c389"


def prepare(baseline, root):
    root.mkdir(parents=True, exist_ok=False)
    lgpl.run("git", "clone", "--no-checkout", "--no-hardlinks", "--quiet", baseline, root)
    lgpl.run("git", "-C", root, "checkout", "--detach", "--quiet", lgpl.PIN)
    lgpl.run("git", "-C", root, "apply", lgpl.PATCH)
    manifest = root / "Build/Inputs.lock.json"
    lock = lgpl.read(manifest)
    ios, = [s for s in lock["apple"]["slices"] if s["id"] == "ios"]
    lgpl.require(ios["minimumOS"] == "16.0" and not lock["apple"]["features"]["gpl"], "Check baseline")
    ios["minimumOS"] = "15.0"
    manifest.write_text(json.dumps(lock, indent=2) + "\n")

    builder = root / "Build/Sources/MPVBuildCore/Dependencies.swift"
    old = builder.read_text()
    start = "    func materialize("
    lgpl.require(old.count(start) == 1, "Check DependencyBuilder")
    builder.write_text(old.replace(start, (HERE / "touch_dependency.swift").read_text()
                                    + "\n    func materializeReference("))
    # Copy only the cached upstream inputs. Never share the release build store.
    store = Path(".build/mpvbuild")
    (root / store).mkdir(parents=True, exist_ok=False)
    shutil.copyfile(baseline / store / ".mpvbuild-owner", root / store / ".mpvbuild-owner")
    for folder in ("downloads", "git", "toolchains"):
        path = Path(".build/mpvbuild") / folder
        shutil.copytree(baseline / path, root / path, symlinks=True)
    (root / "TouchInputs").mkdir()


def check_record(name, record):
    lgpl.require(record["target"] == "arm64-apple-ios15.0", "Unexpected target")
    lgpl.require(record["recipe"] == native_build.RECIPE_HASH, "Unexpected native recipe")
    lgpl.require(record["touchRecipe"] == lgpl.sha(Path(touch_native.__file__)), "Unexpected touch recipe")
    lgpl.require(record["supportRecipe"] == lgpl.sha(Path(rebuild_support.__file__)), "Unexpected support recipe")
    expected = {name} | native_verify.EXTRA_SOURCES.get(name, set())
    lgpl.require(set(record["sources"]) == expected, "Unexpected sources for " + name)
    for source, digest in record["sources"].items():
        lgpl.require(native_build.SOURCES[source]["sha256"] == digest, "Unexpected source " + source)
    targets = {"nettle": {"nettle", "hogweed"}, "openssl": {"Libssl", "Libcrypto"},
               "libshaderc": {"Libshaderc_combined"}, "vulkan": {"MoltenVK"}}
    standard = name.replace("lib", "Lib", 1) if name.startswith("lib") else name
    lgpl.require(set(record["archives"]) == targets.get(name, {standard}), "Unexpected outputs for " + name)


def checked_dovi(base):
    archive = base / "replace/ios/arm64/Libdovi.a"
    if lgpl.sha(archive) == DOVI:
        return archive

    # The reproducible build uses a stable source prefix for Rust diagnostics.
    # Require the fixed output as well as the recipe and locked crate evidence.
    native_rust.checked(archive, REMAPPED_DOVI)
    record = lgpl.read(base / "records/ios/arm64/libdovi.json")
    lgpl.require(record["recipe"] == native_build.RECIPE_HASH and
                 record["nativeRustSHA256"] == lgpl.sha(Path(native_rust.__file__)) and
                 record["sources"] == {"libdovi": native_build.SOURCES["libdovi"]["sha256"]} and
                 record["archives"] == {"Libdovi": REMAPPED_DOVI}, "Unexpected libdovi build record")
    native_rust.check_record(record, base)
    return archive


def collect(root, groups, dovi):
    libraries = root / "TouchInputs"
    for group, base in groups.items():
        for name in touch_native.GROUPS[group]:
            record = lgpl.read(base / "records" / (name + ".json"))
            check_record(name, record)
            for target, digest in record["archives"].items():
                archive = base / "replace" / touch_native.KEY / (target + ".a")
                lgpl.require(lgpl.sha(archive) == digest, "Changed archive " + target)
                shutil.copyfile(archive, libraries / archive.name)
    # The source-built Rust archive already supports iOS 10. Its C header
    # and compiled bytes are verified separately before using either.
    lib = checked_dovi(dovi)
    header = native_rust.checked(dovi / "tools/rpu_parser.h", native_rust.HEADER)
    shutil.copyfile(lib, libraries / lib.name)
    return header


def placebo(root, sources, media, render, header, jobs):
    # Reuse the reviewed Little CMS build. Rewrite its local pkg-config
    # prefix to point at this isolated build tree.
    base = root / ".build/placebo"
    base.mkdir(exist_ok=True)
    shutil.copytree(root / "TouchInputs", base / "replace" / touch_native.KEY, dirs_exist_ok=True)
    prefix = base / "prefix" / touch_native.KEY
    (prefix / "include/libdovi").mkdir(parents=True, exist_ok=True)
    shutil.copyfile(header, prefix / "include/libdovi/rpu_parser.h")
    shutil.copytree(render / "prefix" / touch_native.KEY / "include/shaderc",
                    prefix / "include/shaderc", dirs_exist_ok=True)
    origin = media / "prefix" / touch_native.KEY
    for name in ("lcms2.h", "lcms2_plugin.h"):
        shutil.copyfile(origin / "include" / name, prefix / "include" / name)
    (prefix / "lib/pkgconfig").mkdir(parents=True, exist_ok=True)
    shutil.copyfile(root / "TouchInputs/lcms2.a", prefix / "lib/liblcms2.a")
    (prefix / "lib/pkgconfig/lcms2.pc").write_text(
        (origin / "lib/pkgconfig/lcms2.pc").read_text().replace(str(origin), str(prefix)))
    (prefix / "lib/pkgconfig/dovi.pc").write_text(
        f"Name: dovi\nDescription: libdovi\nVersion: 3.3.2\nLibs: -L{prefix}/lib -ldovi\nCflags: -I{prefix}/include\n")
    (base / "records").mkdir(exist_ok=True)
    original = native_build.TARGETS
    try:
        native_build.TARGETS = {"ios": ("iOS", "iphoneos", "15.0")}
        touch_native.build_component(base, sources, "libplacebo", jobs)
    finally:
        native_build.TARGETS = original
    record = lgpl.read(base / "records/libplacebo.json")
    check_record("libplacebo", record)
    lib = base / "replace/ios/arm64/Libplacebo.a"
    lgpl.require(lgpl.sha(lib) == record["archives"]["Libplacebo"], "Changed libplacebo")
    shutil.copyfile(lib, root / "TouchInputs/Libplacebo.a")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    actions = parser.add_subparsers(dest="action", required=True)
    stage = actions.add_parser("prepare")
    stage.add_argument("baseline", type=Path)
    stage = actions.add_parser("build")
    for arg in ("media", "tls", "render", "dovi", "references"):
        stage.add_argument(arg, type=Path)
    stage.add_argument("--jobs", type=int, default=2)
    args = parser.parse_args()
    root = args.root.resolve()
    if args.action == "prepare":
        prepare(args.baseline.resolve(), root)
        return
    if args.jobs < 1:
        parser.error("--jobs must be positive")
    lgpl.require((root / "TouchInputs").is_dir(), "Prepare a private iOS 15 checkout first")
    groups = {g: getattr(args, g).resolve() for g in touch_native.GROUPS}
    header = collect(root, groups, args.dovi.resolve())
    placebo(root, args.references.resolve(), groups["media"], groups["render"], header, args.jobs)
    lock = lgpl.read(root / "Build/Inputs.lock.json")
    expected = {r["target"] for dep in lock["apple"]["dependencies"] if "ios" in dep["slices"]
                for r in dep["runtime"]}
    lgpl.require({p.stem for p in (root / "TouchInputs").glob("*.a")} == expected, "Review support inputs")
    subprocess.run([sys.executable, HERE / "check-touch-binaries.py", "--static", root / "TouchInputs"], check=True)
    lgpl.run("Build/mpvbuild", "build", "--offline", "--slices", "ios", "--arch", "arm64",
             "--jobs", str(args.jobs), "--workers", "1", cwd=root)


if __name__ == "__main__":
    os.umask(0o077)
    main()
