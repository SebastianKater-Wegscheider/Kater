"""Private Libmpv debug symbols. Run dsymutil while the linker's merged.a still exists."""
from pathlib import Path
import re
import shutil

import lgpl
from native_credits import digest

BUNDLE = "Libmpv.framework.dSYM"
DWARF = Path("Contents/Resources/DWARF/Libmpv")


def uuids(binary):
    rows = re.findall(r"^UUID: ([0-9A-Fa-f-]+) \(([^)]+)\)", lgpl.output(
        "xcrun", "dwarfdump", "--uuid", binary), re.M)
    result = {arch: uuid for uuid, arch in rows}
    lgpl.require(result and len(result) == len(rows), f"Missing or ambiguous UUIDs in {binary}")
    return result


def verify(binary, bundle, arches):
    dwarf = bundle / DWARF
    lgpl.require(dwarf.is_file() and not dwarf.is_symlink(), f"Missing Libmpv symbols in {bundle}")
    actual = uuids(dwarf)
    lgpl.require(actual == uuids(binary) and set(actual) == set(arches), "Libmpv symbol UUID mismatch")
    # UUIDs alone do not rule out an empty dsymutil result. Check real line records in both projects.
    for arch in arches:
        listing = lgpl.output("xcrun", "nm", "-arch", arch, "-an", binary)
        for symbol in ("mpv_create", "avcodec_license"):
            address = re.search(r"^([0-9a-fA-F]+) [tT] _" + symbol + r"$", listing, re.M)
            lgpl.require(address, f"Missing {symbol} in {arch}")
            line = lgpl.output("xcrun", "dwarfdump", "--arch=" + arch, "--lookup=0x" + address[1], dwarf)
            lgpl.require(re.search(r"Line info: file .+, line [1-9][0-9]*", line),
                         f"Missing Libmpv source line for {symbol} in {arch}")
    return digest(dwarf)


def generate(binary, work):
    # The linker strips the absolute object prefix, so resolve merged.a in its working directory.
    binary = binary.resolve()
    lgpl.run("xcrun", "dsymutil", "--verify", "-j", "1", "-o", binary.parent / BUNDLE,
             binary, cwd=work)
    # Drop build-only OSO entries after harvesting the DWARF. Keep the executable UUID.
    lgpl.run("xcrun", "strip", "-S", binary)


def assemble(out, platform, binary, parts):
    dest = out / "Symbols" / platform / BUNDLE
    shutil.copytree(parts[0].parent / BUNDLE, dest)
    if len(parts) > 1:
        for part in parts[1:]:
            maps = part.parent / BUNDLE / "Contents/Resources/Relocations"
            if maps.is_dir():
                shutil.copytree(maps, dest / "Contents/Resources/Relocations", dirs_exist_ok=True)
        lgpl.run("xcrun", "lipo", "-create", *(p.parent / BUNDLE / DWARF for p in parts),
                 "-output", dest / DWARF)
    verify(binary, dest, lgpl.ARCHES[platform])


def check_archive(archive, reference, platform, lock):
    symbols = archive / "dSYMs" / BUNDLE
    sha = verify(reference, symbols, lgpl.ARCHES[platform])
    lgpl.require(sha == lock["symbols"][platform], "Changed Libmpv debug symbols")
    return sha


def attach(archive, inputs, platform, lock):
    source = inputs / "Symbols" / platform / BUNDLE
    dest = archive / "dSYMs" / BUNDLE
    lgpl.require(digest(source / DWARF) == lock["symbols"][platform], "Unreviewed Libmpv symbols")
    shutil.copytree(source, dest)
