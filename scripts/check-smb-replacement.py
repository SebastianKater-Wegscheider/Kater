"""Mac only. Build two local copies of the frozen C client and run an unchanged consumer."""
import argparse
import hashlib
from pathlib import Path
import shutil
import subprocess
import tempfile

import smb

PROBE = r"""
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
struct smb2_context;
extern struct smb2_context *smb2_init_context(void);
extern void smb2_destroy_context(struct smb2_context *);
int main(int argc, char **argv) {
    if (argc != 2) return 1;
    struct smb2_context *ctx = smb2_init_context();
    if (!ctx) return 2;
    smb2_destroy_context(ctx);
    int (*probe)(void) = dlsym(RTLD_DEFAULT, "kater_smb_build_probe");
    int marker = probe ? probe() : 0;
    printf("SMB context created and destroyed, marker %d\n", marker);
    return marker != atoi(argv[1]);
}
"""


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def run(*args, **kwargs):
    subprocess.run(args, check=True, **kwargs)


def compare(inputs, root):
    source = root / "SwiftSMB"
    shutil.copytree(inputs / "SwiftSMB", source, ignore=shutil.ignore_patterns(".build", ".swiftpm"))
    if (source / "Package.swift").read_bytes() != (inputs.parent / "PlayerSources/SMB-Package.swift").read_bytes():
        raise ValueError("Unexpected SMB package manifest")
    client = source / smb.SUB / "lib/init.c"
    program = root / "probe.c"
    program.write_text(PROBE)
    probe = root / "probe"
    for marker in (0, 43):
        if marker:
            with client.open("a") as out:
                out.write('\n__attribute__((visibility("default"))) int kater_smb_build_probe(void) { return 43; }\n')
        run("swift", "build", "--jobs", "2", "--product", "libsmb2", cwd=source)
        library, = (source / ".build/debug").glob("*smb2.dylib")
        installed = root / library.name
        shutil.copy2(library, installed)
        run("codesign", "--force", "--sign", "-", installed)
        run("codesign", "--verify", "--strict", installed)
        if not marker:
            run("xcrun", "clang", program, installed, "-Wl,-rpath,@executable_path", "-o", probe)
            run("codesign", "--force", "--sign", "-", probe)
            original = digest(probe)
        if digest(probe) != original:
            raise ValueError("Consumer changed")
        run("codesign", "--verify", "--strict", probe)
        run(probe, str(marker))
        print(f"consumer {original} library {digest(installed)}", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("inputs", type=Path, help="Prepared hybrid Inputs folder")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as work:
        compare(args.inputs.resolve(), Path(work))
