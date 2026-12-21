#!/usr/bin/env python3
"""Exercise all four private relinks and load a changed mpv from an unchanged macOS client."""
import argparse
from pathlib import Path
import shutil
import sys
import tarfile
import tempfile

import lgpl
from native_credits import digest
from rebuild_support import TARGETS

MARKER = "Kater-relink-check"
PROBE = r"""
#include <stdio.h>
#include <string.h>
typedef struct mpv_handle mpv_handle;
extern mpv_handle *mpv_create(void);
extern int mpv_initialize(mpv_handle *);
extern int mpv_set_option_string(mpv_handle *, const char *, const char *);
extern char *mpv_get_property_string(mpv_handle *, const char *);
extern void mpv_free(void *);
extern void mpv_terminate_destroy(mpv_handle *);
int main(int argc, char **argv) {
    mpv_handle *mpv = mpv_create();
    if (argc != 2 || !mpv || mpv_set_option_string(mpv, "config", "no") < 0 ||
        mpv_set_option_string(mpv, "load-scripts", "no") < 0 || mpv_initialize(mpv) < 0)
        return 2;
    char *version = mpv_get_property_string(mpv, "mpv-version");
    if (!version) return 3;
    printf("mpv-version = %s\n", version);
    int ok = (strstr(version, "Kater-relink-check") != NULL) == (argv[1][0] == '1');
    mpv_free(version);
    mpv_terminate_destroy(mpv);
    return ok ? 0 : 4;
}
"""


def compare(kit, work):
    def command(*args):
        lgpl.run(sys.executable, "-E", "-s", "-B", "relink_kit.py", *args, cwd=kit)
    command("--verify")
    # Keep the upstream copyright and code. Supply just the version macros needed by this unit.
    with tarfile.open(kit / "PlayerSources/mpv.tar.gz") as source:
        version = source.extractfile("mpv/common/version.c").read().decode()
    version = version.replace('#include "common.h"', '').replace('#include "version.h"', '')
    version = ('#define VERSION "v0.41.0-' + MARKER + '"\n#define BUILDDATE "UNKNOWN"\n'
               '#define MPVCOPYRIGHT "Copyright © 2000-2025 mpv/MPlayer/mplayer2 projects"\n' + version)
    src = work / "version.c"
    src.write_text(version)
    for platform, arches in lgpl.ARCHES.items():
        _, sdk, minimum = TARGETS[platform]
        for arch in arches:
            key = platform + "/" + arch
            dest = work / "Changes" / key
            dest.mkdir(parents=True)
            lib = dest / "mpv.a"
            shutil.copyfile(kit / "LinkKit" / key / lib.name, lib)
            obj = work / "common_version.c.o"
            lgpl.run("xcrun", "--sdk", sdk, "clang", "-target", f"{arch}-apple-{platform}{minimum}",
                     "-O2", "-c", src, "-o", obj)
            lgpl.run("xcrun", "ar", "-r", lib, obj)
    result = work / "Changed"
    command("--relink", "--replace", work / "Changes", "--out", result)
    project = result / "Kater"
    lgpl.require((project / "KaterTestFlightLGPL.xcodeproj/project.pbxproj").is_file(), "No Xcode project")
    record = lgpl.read(result / "Linked/relink.json")
    for key, row in record.items():
        binary = result / "Linked/Evidence" / key / "Libmpv"
        lgpl.require(MARKER.encode() in binary.read_bytes() and not row["platformIdentical"]
                     and set(row["replacements"]) == {"mpv"}, "Missing new version in " + key)
        print("Verified changed version", key, flush=True)
    # Keep the actual client executable identical. Local ad hoc signatures, no device access.
    program = work / "consumer.c"
    program.write_text(PROBE)
    probe = work / "consumer"
    lib = work / "Libmpv.framework/Libmpv"
    lib.parent.mkdir()
    for i, folder in enumerate((kit, project)):
        path = lgpl.binary_for(folder / "MPVUI/Libmpv.xcframework", "macos")
        shutil.copyfile(path, lib)
        lgpl.run("codesign", "--force", "--sign", "-", lib)
        if i == 0:
            lgpl.run("xcrun", "clang", program, lib, "-Wl,-rpath,@executable_path", "-o", probe)
            lgpl.run("codesign", "--force", "--sign", "-", probe)
            original = digest(probe)
        lgpl.require(digest(probe) == original, "Consumer changed")
        for path in (probe, lib):
            lgpl.run("codesign", "--verify", "--strict", path)
        lgpl.run(probe, str(i))
        print("Client", original, "library", digest(lib), flush=True)
    command("--verify")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("kit", type=Path)
    parser.add_argument("--out", type=Path, help="Keep a private working copy in a new directory")
    args = parser.parse_args()
    if args.out:
        args.out.mkdir(mode=0o700)
        compare(args.kit.resolve(), args.out.resolve())
    else:
        with tempfile.TemporaryDirectory() as work:
            compare(args.kit.resolve(), Path(work))
