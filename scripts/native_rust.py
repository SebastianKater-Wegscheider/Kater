"""Prepare the private pinned Rust toolchain, generate the C API and audit Cargo sources."""
import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tarfile
import tempfile
import tomllib

from native_credits import INDEX, digest

CHANNEL = "https://static.rust-lang.org/dist/2025-12-22/channel-rust-nightly.toml"
CHANNEL_HASH = "6d7cf58a6af0173e19e6f9595788df4595b0b1199ae9293de483ae4cc4051555"
COMPILER = "a6525d5264da34f51ad48c178281d3c6323dbfcf"
STD_LOCK = "96de0d012091048122a831aabf368c0002e8463cbc79515e7f0a7c52743e7aad"
DOVI_LOCK = "7400fd25549d53398e383c0fc0a83ea922b58ef948bf20a7c39745fc9c33e2bc"
HEADER = "6cc3f77466917881f6f4e2d3e8561b0c42da7e3e48aa289ad5f55278fd2ee09d"


def checked(path, expected):
    if digest(path) != expected:
        raise ValueError(f"Unexpected digest of {path.name}")
    return path


def download(url, path, sha):
    subprocess.run(["curl", "-qfsSL", "--proto", "=https", "--retry", "3", "-o", path, url], check=True)
    return checked(path, sha)


def install(tools):
    prefix = tools / "rust"
    if prefix.exists():
        raise FileExistsError(prefix)
    manifest = download(CHANNEL, tools / "rust.toml", CHANNEL_HASH)
    packages = tomllib.loads(manifest.read_text())["pkg"]
    for name in ("rustc", "cargo", "rust-std", "rust-src"):
        row = packages[name]["target"]["*" if name == "rust-src" else "aarch64-apple-darwin"]
        with tempfile.TemporaryDirectory(dir=tools) as tmp:
            archive = download(row["xz_url"], Path(tmp) / "tool.tar.xz", row["xz_hash"])
            root = Path(tmp) / "unpack"
            with tarfile.open(archive) as tar:
                tar.extractall(root, filter="data")
            folder, = root.iterdir()
            subprocess.run(["sh", "install.sh", "--disable-ldconfig", "--prefix=" + str(prefix)],
                           cwd=folder, check=True)


def generate(base, source, cbindgen):
    tools = base / "tools"
    with tempfile.TemporaryDirectory(dir=base) as tmp:
        header = Path(tmp) / "rpu_parser.h"
        env = dict(os.environ, PATH=str(tools / "rust/bin") + ":" + os.environ["PATH"],
                   CARGO_HOME=str(base / "cargo"))
        if subprocess.check_output([cbindgen, "--version"], text=True).strip() != "cbindgen 0.29.4":
            raise ValueError("Expected cbindgen 0.29.4")
        subprocess.run([cbindgen, "--config", "cbindgen.toml", "--output", header, "."],
                       cwd=source, env=env, check=True)
        version = tomllib.loads((source / "Cargo.toml").read_text())["package"]["version"]
        defines = ["#define RPU_PARSER_" + key + " " + n for key, n in
                   zip(("MAJOR", "MINOR", "PATCH"), version.split("."), strict=True)]
        # Include the same version macros as cargo-c.
        block = "\n\n\n" + "\n".join(defines) + "\n"
        header.write_text(header.read_text().replace("#define DOVI_H", "#define DOVI_H" + block))
        checked(header, HEADER).replace(tools / header.name)


def pins(base, source):
    std = base / "tools/rust/lib/rustlib/src/rust/library/Cargo.lock"
    hashes = {}
    for lock in (checked(std, STD_LOCK), checked(source / "Cargo.lock", DOVI_LOCK)):
        for dep in tomllib.loads(lock.read_text())["package"]:
            if "checksum" in dep:
                name = dep["name"] + "-" + dep["version"] + ".crate"
                if hashes.setdefault(name, dep["checksum"]) != dep["checksum"]:
                    raise ValueError("Conflicting pinned hashes for " + name)
    return hashes


def check_record(info, base):
    if (info["cargoLock"] != DOVI_LOCK or info["referenceHeader"] != HEADER or
            "commit-hash: " + COMPILER not in info["compiler"] or not info["registry"]):
        raise ValueError("Unexpected Rust build inputs")
    registry = json.loads((base / "rust-evidence/registry.json").read_text())
    for name, sha in info["registry"].items():
        if registry.get(name) != sha or Path(name).name != name:
            raise ValueError("Unverified Cargo dependency " + name)
        archive, = (base / "cargo/registry/cache").glob("*/" + name)
        checked(archive, sha)


def evidence(base, source):
    out = base / "rust-evidence"
    out.mkdir(exist_ok=True)
    locks = pins(base, source)
    registry = {}
    for archive in (base / "cargo/registry/cache").glob("*/*.crate"):
        registry[archive.name] = digest(checked(archive, locks[archive.name]))
    if not registry:
        raise ValueError("Empty crate cache")
    # Keep the whole checked cache distinct from crates mentioned by a completed build.
    (out / "registry.json").write_text(json.dumps(registry, indent=2, sort_keys=True) + "\n")
    for path in (source / "Cargo.lock", base / "tools/rust/lib/rustlib/src/rust/library/Cargo.lock"):
        shutil.copyfile(path, out / (path.parent.name + ".lock"))
    meta = {}
    for log in sorted(base.glob("libdovi-*.log")):
        data = log.read_text()
        if "Finished `release`" not in data:
            raise ValueError(f"Unfinished build log {log}")
        for name, version in re.findall(r"^\s*Compiling (\S+) v(\S+)$", data, re.M):
            tag = name + "-" + version
            filename = tag + ".crate"
            if tag not in meta:
                archive, = (base / "cargo/registry/cache").glob("*/" + filename)
                root = out / tag
                root.mkdir(exist_ok=True)
                shutil.copyfile(archive, root / filename)
                notices = []
                with tarfile.open(archive) as tar:
                    package = tomllib.loads(tar.extractfile(tag + "/Cargo.toml").read().decode())["package"]
                    for item in tar:
                        path = Path(item.name)
                        top = path.parent == Path(tag) and re.match("COPYING|LICENSE|NOTICE|AUTHORS", path.name, re.I)
                        if item.isfile() and (top or path.parent == Path(tag) / "LICENSES"):
                            notices.append(path.name)
                            (root / path.name).write_bytes(tar.extractfile(item).read())
                meta[tag] = dict(name=name, version=version, sha256=registry[filename],
                                 license=package.get("license"), notices=notices, targets=[],
                                 url=f"https://static.crates.io/crates/{name}/{filename}")
            meta[tag]["targets"].append(log.stem.removeprefix("libdovi-"))
    if not meta:
        raise ValueError("No complete libdovi build logs")
    (out / "sources.json").write_text(json.dumps(meta, indent=2, sort_keys=True) + "\n")
    print(len(registry), "locked archives,", len(meta), "compiled registry crates")
    print("Review notice files for", [k for k, row in meta.items() if not row["notices"]])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("dest", type=Path)
    parser.add_argument("sources", type=Path)
    parser.add_argument("--install", action="store_true", help="Download and install into dest/tools/rust")
    parser.add_argument("--cbindgen", type=Path, help="Local cbindgen executable for header generation")
    parser.add_argument("--evidence", action="store_true", help="Check the crates after compilation")
    args = parser.parse_args()
    base = args.dest.resolve()
    tools = base / "tools"
    tools.mkdir(parents=True, exist_ok=True)
    if args.install:
        install(tools)
    checked(tools / "rust.toml", CHANNEL_HASH)
    record, = (item for item in json.loads(INDEX.read_text())["archives"] if item["id"] == "libdovi")
    archive, = args.sources.glob("libdovi.tar.*")
    with tempfile.TemporaryDirectory(dir=base) as tmp:
        with tarfile.open(checked(archive, record["sha256"])) as tar:
            tar.extractall(tmp, filter="data")
        root, = Path(tmp).iterdir()
        source = root / "dolby_vision"
        pins(base, source)
        if args.cbindgen:
            generate(base, source, args.cbindgen.resolve())
        checked(tools / "rpu_parser.h", HEADER)
        if args.evidence:
            evidence(base, source)


if __name__ == "__main__":
    os.umask(0o077)
    main()
