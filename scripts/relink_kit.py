#!/usr/bin/env python3
"""Make a private, version-matched relinking kit or use one offline. Never sign or upload."""
import argparse
from fnmatch import fnmatchcase
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import sys
import tarfile
import tempfile

sys.dont_write_bytecode = True
import lgpl
from lgpl import read, require
from native_credits import digest
import rebuild_support
import relink


def inventory(root):
    entries = {}
    for path in sorted(root.rglob("*")):
        name = path.relative_to(root).as_posix()
        if path.is_symlink():
            link = path.readlink()
            require(not link.is_absolute() and root.resolve() in path.resolve(strict=True).parents,
                    f"External symlink: {name}")
            entries[name] = {"link": str(link)}
        elif path.is_file() and name != "Manifest.json":
            entries[name] = digest(path)
    return entries


def verify(root):
    manifest = root / "Manifest.json"
    require(not manifest.is_symlink() and read(manifest) == inventory(root), "Kit contents changed")
    source = read(root / "KaterSource.json")
    index = read(root / "PlayerSources/LinkInputs.json")
    apps = read(root / "report.json")
    lock = read(root / "PlayerSources/lgpl/source-build.json")
    fingerprint = hashlib.sha256(json.dumps(lock, sort_keys=True, separators=(",", ":")).encode()).hexdigest()
    keys = {p + "/" + a for p, arches in lgpl.ARCHES.items() for a in arches}
    require(source["sha256"] == digest(root / "KaterSource.tar.gz")
            and len(apps) == len(lgpl.ARCHES)
            and len({(app["version"], app["build"], app["signed"]) for app in apps}) == 1
            and fingerprint == index["nativeInput"]
            and {app["revision"] for app in apps} == {source["commit"][:12]}
            and {app["nativeBuild"] for app in apps} == {index["nativeInput"]}
            and {app["platform"].lower() for app in apps} == set(lgpl.ARCHES)
            and set(index["slices"]) == keys, "Mixed kit versions")
    evidence = read(root / "LicenseEvidence.json")
    require(evidence["nativeBuild"] == fingerprint
            and evidence["commit"] == source["commit"]
            and evidence["noticesSHA256"] == digest(root / "PlayerNotices.txt")
            and evidence["linkInputsSHA256"] == digest(root / "PlayerSources/LinkInputs.json")
            and set(evidence["slices"]) == keys, "Mixed licence evidence")
    if not (root / "LinkKit").exists():
        require(not (root / "MPVUI/Libmpv.xcframework").exists(), "Incomplete relinking kit")
        print("Verified source-only kit", source["commit"][:12], flush=True)
        return index
    for app in apps:
        # The kit carries the reviewed, pre-signing input. Signing may change the embedded bytes.
        platform = app["platform"].lower()
        lib = lgpl.binary_for(root / "MPVUI/Libmpv.xcframework", platform)
        expected = lock["binaries"][platform]
        require(digest(lib) == expected and (app["signed"] or app["libmpvSHA256"] == expected),
                "Mismatched framework")
    print("Verified", source["commit"][:12], index["nativeInput"], flush=True)
    return index


def mpv_members(path, copyright_text):
    """Compare Meson's flattened object names with mpv's pinned source exclusions."""
    start = "The following files are still GPL only (-Dgpl=false disables them):"
    end = "None of the cases listed above"
    require(start in copyright_text and end in copyright_text, "Review mpv copyright format")
    exclusions = copyright_text.split(start, 1)[1].split(end, 1)[0].strip().splitlines()
    members = [s for s in path.read_text().splitlines() if not s.startswith("__.SYMDEF")]
    require(members and all(re.fullmatch(r"[a-zA-Z0-9._+-]+\.o", s) for s in members),
            "Review mpv archive member names")
    for row in exclusions:
        pattern = row.split()[0].replace("/", "_")
        require(not any(fnmatchcase(member[:-2], pattern) for member in members),
                "GPL-only mpv input: " + pattern)
    return members


def license_evidence(inputs, root):
    """Keep actual licence settings without shipping local paths in FFmpeg's configure command."""
    native = inputs / "NativeEvidence"
    sources = root / "PlayerSources"
    index = read(sources / "LinkInputs.json")
    verified = read(sources / "SourceBuild/verified.json")
    with tarfile.open(sources / "mpv.tar.gz") as archive:
        copyright_text = archive.extractfile("mpv/Copyright").read().decode()
    evidence = {
        "commit": read(root / "KaterSource.json")["commit"],
        "nativeBuild": index["nativeInput"],
        "noticesSHA256": digest(root / "PlayerNotices.txt"),
        "linkInputsSHA256": digest(sources / "LinkInputs.json"),
        "sources": {s["id"]: s["commit"] for s in read(native / "Inputs.lock.json")["sources"]},
        "slices": {},
    }
    for key, rows in index["slices"].items():
        path = native / key
        lgpl.check_headers(path)
        require(not verified[key]["pending"], "Incomplete support build " + key)
        headers = (path / "configuration.h").read_text() + "\n" + (path / "config.h").read_text()
        flags = dict(re.findall(r"^#define (HAVE_GPL|FFMPEG_LICENSE|CONFIG_(?:GPL|GPLV3|NONFREE|VERSION3|LGPLV3)) (.+)$",
                                headers, re.M))
        require(len(flags) == 7, "Missing licence flags " + key)
        evidence["slices"][key] = {
            "defines": flags, "linkInputs": len(rows), "supportReceipts": len(verified[key]["libraries"]),
            "mpvArchiveMembers": mpv_members(path / "objects.txt", copyright_text),
            "headersSHA256": {name: digest(path / name) for name in
                              ("configuration.h", "config.h", "config_components.h", "objects.txt")},
        }
    (root / "LicenseEvidence.json").write_text(json.dumps(evidence, sort_keys=True, indent=2) + "\n")


def collect(inputs, base, kit):
    """Select the libraries in the shipped framework, never the old vendor kit."""
    products = {(r["slice"]["id"] + "/" + r["architecture"], r["component"]):
                lgpl.STORE / r["directory"] for r in read(lgpl.STORE / "thin-products.json")}
    for key, rows in read(inputs / "NativeEvidence/LinkInputs.json")["slices"].items():
        (kit / key).mkdir(parents=True)
        for row in rows:
            name, dep = row["target"], row["component"]
            if dep in ("mpv", "ffmpeg"):
                path = products[key, dep] / "lib" / f"lib{name}.a"
            elif dep in rebuild_support.PINS:
                path = base / "support" / key / dep / (dep + ".a")
            else:
                path = base / "replace" / key / (name + ".a")
            dest = kit / key / (name + ".a")
            shutil.copyfile(path, dest)
            require(digest(dest) == row["sha256"], f"Wrong link input for {key}/{name}")


def packages(root, inputs):
    """Recreate local source packages from frozen sources, excluding any Xcode user state."""
    sources = root / "PlayerSources"
    with tarfile.open(sources / "MPVUI.tar.gz") as archive:
        selected = (m for m in archive if m.name.startswith(("MPVUI/Sources/", "MPVUI/Tests/"))
                    or m.name == "MPVUI/LICENSE")
        archive.extractall(root, members=selected, filter="data")
    shutil.copyfile(inputs / "MPVUI/Package.swift", root / "MPVUI/Package.swift")
    smb = root / "SwiftSMB"
    for package, target in (("SwiftSMB", smb), ("libsmb2", smb / "Vendored/libsmb2-SwiftSMB")):
        with tarfile.open(sources / (package + ".tar.gz")) as archive:
            archive.extractall(target, filter="data")
    shutil.copyfile(sources / "SMB-Package.swift", smb / "Package.swift")
    for dep in ("MPVUI", "SwiftSMB"):
        for path, entry in inventory(root / dep).items():
            original = inputs / dep / path
            actual = {"link": str(original.readlink())} if original.is_symlink() else digest(original)
            require(actual == entry, f"Source differs from frozen package: {dep}/{path}")


def create(archive, dest, base):
    import internal_beta
    import native_release
    internal_beta.check_build(archive, hybrid=True)
    inputs = archive / "Inputs"
    base = base or native_release.default_build(lgpl.ROOT / ".local/from-source")
    # Assemble in a fresh directory. Keep signing data, Xcode state, logs and symbols private.
    require(not dest.exists() and not dest.is_symlink(), "Choose a new kit path")
    with tempfile.TemporaryDirectory(dir=dest.parent) as temp:
        root = Path(temp) / "Kit"
        collect(inputs, base, root / "LinkKit")
        for name in ("KaterSource.json", "KaterSource.tar.gz", "report.json"):
            shutil.copyfile(archive / name, root / name)
        shutil.copytree(archive / "PlayerSources", root / "PlayerSources")
        shutil.copyfile(inputs / "PlayerNotices.txt", root / "PlayerNotices.txt")
        license_evidence(inputs, root)
        packages(root, inputs)
        framework = "MPVUI/Libmpv.xcframework"
        shutil.copytree(inputs / framework, root / framework, symlinks=True)
        copy_tools(root)
        (root / "Manifest.json").write_text(json.dumps(inventory(root), sort_keys=True, indent=2) + "\n")
        verify(root)
        root.rename(dest)
    print("Private kit manifest SHA-256", digest(dest / "Manifest.json"))


def sources(kit, dest):
    """Keep local paths in compiled objects, developer logs and private symbols out of the source delivery."""
    verify(kit)
    require(not dest.exists() and not dest.is_symlink() and kit not in dest.parents, "Choose a fresh archive")
    with tempfile.TemporaryDirectory(dir=dest.parent) as temp:
        root = Path(temp) / "KaterSources"
        root.mkdir()
        for name in ("KaterSource.json", "KaterSource.tar.gz", "report.json", "PlayerNotices.txt",
                     "LicenseEvidence.json"):
            shutil.copyfile(kit / name, root / name)
        shutil.copytree(kit / "PlayerSources", root / "PlayerSources")
        packages(root, kit)
        copy_tools(root)
        files = inventory(root)
        for name in files:
            require(not name.endswith((".a", ".dylib", ".p12", ".mobileprovision", ".provisionprofile"))
                    and not any(p.endswith((".dSYM", ".xcuserdata", ".xcframework")) for p in Path(name).parts)
                    and (not (root / name).is_file() or str(Path.home()).encode() not in (root / name).read_bytes()),
                    "Check source pack for private build material: " + name)
        (root / "Manifest.json").write_text(json.dumps(files, sort_keys=True, indent=2) + "\n")
        verify(root)
        path = Path(temp) / "sources.tar.gz"
        def clean(info):
            info.uname = info.gname = ""
            info.uid = info.gid = info.mtime = 0
            return info
        with tarfile.open(path, "w:gz", compresslevel=1) as archive:
            archive.add(root, arcname=root.name, filter=clean)
        path.rename(dest)
        print("Source manifest SHA-256", digest(root / "Manifest.json"))
    print("Source archive SHA-256", digest(dest))


def copy_tools(root):
    for tool in ("lgpl.py", "native_credits.py", "rebuild_support.py", "relink.py",
                 "native_symbols.py", "relink_kit.py"):
        shutil.copyfile(Path(__file__).with_name(tool), root / tool)
    shutil.copyfile(lgpl.ROOT / "docs/RELINKING.md", root / "README.md")


def rebuild(root, dest, replacements, platforms, framework=None):
    index = verify(root)
    require(not dest.exists() and not dest.is_symlink() and root not in dest.parents,
            "Choose a new directory outside the kit")
    with tempfile.TemporaryDirectory(dir=dest.parent) as temp:
        work = Path(temp)
        result = work / "Linked"
        if framework:
            require(not replacements and not platforms, "Use a whole framework or individual static archives")
            inventory(framework)
            for platform, arches in lgpl.ARCHES.items():
                binary = lgpl.binary_for(framework, platform)
                require(set(lgpl.output("xcrun", "lipo", "-archs", binary).split()) == set(arches),
                        "Wrong replacement architectures on " + platform)
            shutil.copytree(root / "MPVUI", result / "MPVUI", ignore=shutil.ignore_patterns("Libmpv.xcframework"))
            shutil.copytree(framework, result / "MPVUI/Libmpv.xcframework", symlinks=True)
        else:
            require((root / "LinkKit").is_dir(), "Use --framework with the source-only kit")
            record = read(root / "MPVUI/Libmpv.xcframework/build-record.json")
            require(record["nativeInputFingerprint"] == index["nativeInput"], "Wrong framework version")
            relink.rebuild_checked(root, root / "LinkKit", result, platforms or lgpl.ARCHES, index, record, replacements)
        # Extract the exact application snapshot without invoking Git or fetching packages.
        with tarfile.open(root / "KaterSource.tar.gz") as source:
            source.extractall(work, filter="data")
        app = work / "Kater"
        (result / "MPVUI").rename(app / "MPVUI")
        shutil.copytree(root / "SwiftSMB", app / "SwiftSMB")
        shutil.copyfile(root / "PlayerNotices.txt", app / "PlayerNotices.txt")
        lgpl.run("xcodegen", "generate", "--spec", "testflight-lgpl.yml", cwd=app)
        work.rename(dest)
    print("Private project", dest / "Kater/KaterTestFlightLGPL.xcodeproj")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--create", type=Path, help="Maintainer only: verified hybrid archive set")
    mode.add_argument("--sources", type=Path, help="Maintainer only: make a source-only tar.gz from a kit")
    mode.add_argument("--verify", action="store_true", help="Check this extracted kit")
    mode.add_argument("--relink", action="store_true", help="Create a private app project")
    parser.add_argument("--out", type=Path, help="Fresh output outside the kit")
    parser.add_argument("--source-build", type=Path, help="Maintainer only: native build root")
    parser.add_argument("--framework", type=Path, help="Compatible replacement Libmpv.xcframework")
    parser.add_argument("--replace", type=Path, help="Your <platform>/<arch>/<target>.a files")
    parser.add_argument("--platform", action="append", choices=lgpl.ARCHES)
    args = parser.parse_args()
    if not args.verify and not args.out:
        parser.error("Choose --out")
    if ((args.replace or args.platform or args.framework) and not args.relink) or (args.source_build and not args.create):
        parser.error("Check the options for this operation")
    root = Path(__file__).resolve().parent
    if args.create:
        create(args.create.resolve(), args.out.resolve(), args.source_build)
    elif args.sources:
        sources(args.sources.resolve(), args.out.resolve())
    elif args.relink:
        rebuild(root, args.out.resolve(), args.replace, args.platform, args.framework)
    else:
        verify(root)


if __name__ == "__main__":
    os.umask(0o077)
    main()
