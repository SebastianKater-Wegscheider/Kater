#!/usr/bin/env python3
"""Offline regression checks for the reviewed files. No downloads or private kit required."""
from pathlib import Path
import subprocess
import sys

import lgpl
import native_credits

ROOT = Path(__file__).resolve().parents[1]
PINS = {
    "scripts/lgpl/source-build.json": "f7bf60ba6f1da49126335d9660e208c5f86dcdbb123c614c410c75cdac8f615c",
    "LICENSE": "fab3dd6bdab226f1c08630b1dd917e11fcb4ec5e1e020e2c16f83a0a13863e85",
    "Config/Brand.xcassets/TMDB.imageset/TMDB.svg": "8e7b30f73a4020692ccca9c88bafe5dcb6f8a62a4c6bc55cd9ba82bb2cd95f6c",
    "Config/DevelopmentNotices.txt": "9391db26c51f421eefbbb34e2563c77caaac9a039aba84cb146b342d97a398b8",
    "scripts/lgpl/sources.json": "a8c23944ba99251f1d3b55be042dcdd1004c6253ecbae5108f9469739f8bd1ed",
    "scripts/lgpl/recipes.json": "e398ee799dff17322857689031af6776ed39170112e6377ad9e7ecb59b758f3c",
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
