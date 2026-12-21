#!/usr/bin/env python3
"""Offline regression checks for the reviewed files. No downloads or private kit required."""
from pathlib import Path
import subprocess
import sys

import lgpl
import native_credits

ROOT = Path(__file__).resolve().parents[1]
PINS = {
    "scripts/lgpl/source-build.json": "9f7e45d5c57b825649421a5ff67d2a38a86e2c33840cda92598e25783f38b1df",
    "LICENSE": "fab3dd6bdab226f1c08630b1dd917e11fcb4ec5e1e020e2c16f83a0a13863e85",
    "Config/Brand.xcassets/TMDB.imageset/TMDB.svg": "8e7b30f73a4020692ccca9c88bafe5dcb6f8a62a4c6bc55cd9ba82bb2cd95f6c",
    "Config/DevelopmentNotices.txt": "9391db26c51f421eefbbb34e2563c77caaac9a039aba84cb146b342d97a398b8",
    "scripts/lgpl/sources.json": "0186df8500279ddffc2f0f54619afecffb19915f0871bd214e04b524b2fe54ef",
    "scripts/lgpl/recipes.json": "ac291dd613960b8ff3c3508ae08923620efd776ca84eaa47ed36b1e3025cb15f",
    "scripts/lgpl/Unicode-LICENSE.txt": "e7a93b009565cfce55919a381437ac4db883e9da2126fa28b91d12732bc53d96",
}


def main():
    for path, digest in PINS.items():
        if native_credits.digest(ROOT / path) != digest:
            sys.exit("Review changed attribution, licence or provenance in " + path)
    names = subprocess.check_output(["git", "ls-files", "-z"], cwd=ROOT, text=True)
    for name in names.split("\0"):
        if name.lower().endswith((".fig", ".figcraft", ".sketch", ".otf", ".ttf", ".ttc", ".woff", ".woff2")):
            sys.exit("Review tracked design source or font before sharing it")
    swift = (ROOT / "Sources/MediaPlayer/SourcesView.swift").read_text()
    for phrase in ("Kater uses Trakt but is not endorsed or certified by Trakt.",
                   "This product uses TMDB and the TMDB APIs but is not endorsed, certified, or otherwise approved by TMDB."):
        if phrase not in swift:
            sys.exit("Review missing service attribution")
    files = (ROOT / "Sources/MediaPlayer/FilesBrowser.swift").read_text()
    if "This product uses TMDB and the TMDB APIs but is not endorsed, certified, or otherwise approved by TMDB." not in files:
        sys.exit("Review missing file identification attribution")
    inventory = lgpl.read(native_credits.INDEX)["archives"]
    primary = [row for row in inventory if row["group"] == "apple"]
    rows = native_credits.inventory(lgpl.NATIVE_INPUTS, primary)
    print(f"Checked {len(rows)} reference records, service credits, licences and tracked file extensions.")


if __name__ == "__main__":
    main()
