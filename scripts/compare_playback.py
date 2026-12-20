#!/usr/bin/env python3
"""Compare macOS Libmpv output with deterministic local, generated media."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile

import lgpl
from native_credits import digest

# Always use the same input bytes on both sides, across separate player processes.
CASES = {
    "h264": ["-c:v", "libx264", "-preset", "ultrafast"],
    "hevc10": ["-c:v", "libx265", "-pix_fmt", "yuv420p10le", "-preset", "ultrafast",
               "-x265-params", "pools=none:frame-threads=1:log-level=error"],
    "av1": ["-c:v", "libsvtav1", "-preset", "12", "-svtav1-params", "lp=2"],
    "vp9": ["-c:v", "libvpx-vp9", "-deadline", "realtime", "-cpu-used", "8"],
}
FRAME = 320 * 180 * 4
FPS = 24


def fixture(work, case):
    path = work / (case + ".mkv")
    if case == "uhd":
        lgpl.run("ffmpeg", "-nostdin", "-v", "error", "-f", "lavfi", "-i",
                 f"testsrc2=s=3840x2160:r={FPS}:d=1,format=yuv420p10le", *CASES["hevc10"],
                 "-threads", "2", path)
        return path
    if case == "surround":
        # Six independent tones. A repeated stereo pair or a silent channel must fail.
        tones = "|".join(f"0.08*sin(2*PI*{hz}*t)" for hz in (220, 330, 440, 60, 550, 660))
        lgpl.run("ffmpeg", "-nostdin", "-v", "error", "-f", "lavfi", "-i",
                 f"aevalsrc={tones}:s=48000:d=1:c=5.1", "-c:a", "truehd", "-strict", "-2", path)
        return path
    args = ["ffmpeg", "-nostdin", "-v", "error", "-f", "lavfi", "-i", f"testsrc2=s=320x180:r={FPS}:d=1"]
    if case == "h264":
        for hz in (440, 880):
            args += ["-f", "lavfi", "-i", f"sine=frequency={hz}:sample_rate=48000:duration=1"]
        args += ["-map", "0:v", "-map", "1:a", "-map", "2:a", "-ac", "2", "-c:a:0", "dca",
                 "-c:a:1", "truehd", "-strict", "-2"]
    lgpl.run(*args, *CASES[case], "-threads", "2", path)
    return path


def probe(root, dest):
    lib = lgpl.binary_for(root / "MPVUI/Libmpv.xcframework", "macos")
    folder = lib.parent.parent.resolve()
    lgpl.run("clang", "-F", folder, "-framework", "Libmpv", "-Xlinker", "-rpath", "-Xlinker", folder,
             lgpl.ROOT / "scripts/lgpl/Compare.c", "-o", dest)
    lgpl.run("codesign", "--force", "--sign", "-", dest)
    lgpl.run("codesign", "--verify", "--strict", dest)
    return digest(lib)


def decode(exe, movie, track, output):
    env = {k: v for k, v in os.environ.items() if not k.startswith(("DYLD_", "MPV_"))}
    # Each comparison owns a temporary directory. Never reuse an earlier
    # result if a later run exits without opening its output.
    output.unlink(missing_ok=True)
    subprocess.run([exe, movie, track, output], env=env, check=True, timeout=90)
    return measure(track, output.read_bytes())


def measure(track, data):
    if track == "uhd":
        frames = [data[i:i + 32] for i in range(0, len(data), 32)]
        lgpl.require(len(data) == 32 * FPS and len(set(frames)) == FPS, "Missing or repeated UHD frames")
        return {"decoder": "videotoolbox-copy", "output": "3840x2160 BGR0",
                "frameSHA256": [frame.hex() for frame in frames]}
    if track == "surround":
        lgpl.require(len(data) == 48000 * 6 * 2, "Unexpected 5.1 sample count")
        samples = memoryview(data).cast("h")
        channels = [bytes(samples[i::6]) for i in range(6)]
        lgpl.require(all(any(c) for c in channels) and len(set(channels)) == 6, "Missing or duplicated channel")
        return {"samplesPerChannel": 48000, "channelSHA256": [hashlib.sha256(c).hexdigest() for c in channels]}
    if track == "video":
        frames = {hashlib.sha256(data[i:i + FRAME]).digest() for i in range(0, len(data), FRAME)}
        lgpl.require(len(data) == FPS * FRAME and len(frames) == FPS, "Missing or repeated frames")
    else:
        lgpl.require(185000 <= len(data) <= 200000 and any(data), "Empty or incomplete stereo audio")
    return {"bytes": len(data), "sha256": hashlib.sha256(data).hexdigest()}


def compare(original, replacement, work, extended=False):
    labels = {"original": original, "replacement": replacement}
    libraries = {label: probe(root, work / label) for label, root in labels.items()}
    lgpl.require(len(set(libraries.values())) == 2, "Both frameworks are identical. Use a changed library.")
    results = {}
    for case in list(CASES) + (["uhd", "surround"] if extended else []):
        movie = fixture(work, case)
        tracks = {"video" if case in CASES else case: case}
        if case == "h264":
            tracks.update({"1": "dts", "2": "truehd"})
        for track, name in tracks.items():
            runs = {label: decode(work / label, movie, track, work / (label + ".raw")) for label in labels}
            lgpl.require(runs["original"] == runs["replacement"], f"Different {name} output: {runs}")
            print(name, "identical output", flush=True)
            results[name] = {"fixtureSHA256": digest(movie), **runs}
    lgpl.require(results["dts"]["original"] != results["truehd"]["original"], "Repeated test track")
    mode = "software, 320x180 BGR0, stereo PCM s16"
    if extended:
        mode += ", VideoToolbox HEVC Main 10 to UHD BGR0, TrueHD to 5.1 PCM s16"
    return {"mode": mode, "libraries": libraries,
            "framesPerCase": FPS, "comparisons": results}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("original", type=Path)
    parser.add_argument("replacement", type=Path)
    parser.add_argument("report", type=Path)
    parser.add_argument("--extended", action="store_true", help="Also require VideoToolbox UHD and discrete 5.1")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as temp:
        result = compare(args.original, args.replacement, Path(temp), args.extended)
        args.report.write_text(json.dumps(result, indent=2) + "\n")
