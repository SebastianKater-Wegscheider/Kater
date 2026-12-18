"""Compare the roadmap A1 core to the working tree with identical generated media."""
import argparse
import json
from pathlib import Path
import platform
import statistics
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def build(folder, revision=None):
    files = sorted((ROOT / "Sources/MediaCore").glob("*.swift"))
    name = revision or "working"
    if revision:
        sources = subprocess.check_output(
            ["git", "ls-tree", "-r", "--name-only", revision, "Sources/MediaCore"], text=True, cwd=ROOT)
        files = []
        for source in sources.splitlines():
            if source.endswith(".swift"):
                target = folder / Path(source).name
                target.write_bytes(subprocess.check_output(["git", "show", f"{revision}:{source}"], cwd=ROOT))
                files.append(target)
    binary = folder / name
    subprocess.run(["xcrun", "swiftc", "-module-name", "MediaCore", "-O", "-whole-module-optimization", "-parse-as-library",
                    "-target", f"{platform.machine()}-apple-macos26.0", "-swift-version", "6",
                    *([] if revision else ["-D", "UNIFIED"]), *files, ROOT / "scripts/benchmark-library.swift",
                    "-o", binary], check=True)
    return binary


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--count", type=int, default=30000)
    parser.add_argument("--runs", type=int, default=3)
    args = parser.parse_args()
    if args.count < 1000 or args.runs < 1:
        parser.error("Use at least 1000 items and one run")
    with tempfile.TemporaryDirectory() as work:
        # Use the A1 tree so the same files are available after author metadata changes.
        baseline = "2d59b32c75fcba7b81ae0c5c0f03c64a0735e5b0"
        binaries = [build(Path(work), baseline), build(Path(work))]
        results = {path.name: [] for path in binaries}
        for _ in range(args.runs):
            for binary in binaries:
                row = json.loads(subprocess.check_output([binary, str(args.count)]))
                print(binary.name, row, flush=True)
                results[binary.name].append(row)
            binaries.reverse()
        for name, rows in results.items():
            print(name, "median", {key: round(statistics.median(r[key] for r in rows), 2) for key in rows[0]})


if __name__ == "__main__":
    main()
