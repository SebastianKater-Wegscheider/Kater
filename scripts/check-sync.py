"""Decode timed flashes and beeps on either side of the Swift segmenter. No system audio."""
import os
import pathlib
import platform
import re
import subprocess
import tempfile


def markers(path):
    log = subprocess.run([
        "ffmpeg", "-nostdin", "-v", "info", "-nostats", "-i", path, "-map", "0:v:0",
        "-vf", "blackdetect=d=0.1:pic_th=0.98:pix_th=0.08", "-map", "0:a:0",
        "-af", "silencedetect=noise=-40dB:d=0.4", "-f", "null", "-",
    ], check=True, stderr=subprocess.PIPE, text=True).stderr
    video = [float(t) for t in re.findall(r"black_end:([0-9.]+)", log)]
    sound = [float(t) for t in re.findall(r"silence_end: ([0-9.]+)", log)]
    # Both filters emit one final open interval at end-of-file.
    def relevant(times):
        return [t for t in times if abs((t % 60) - 2) < 0.5]
    video, sound = relevant(video), relevant(sound)
    if len(video) != 30 or len(sound) != 30:
        raise ValueError(f"Expected 30 flashes and tones, received {len(video)} and {len(sound)}")
    if any(abs(t - (60 * i + 2)) > 0.10 for timestamps in (video, sound)
           for i, t in enumerate(timestamps)):
        raise ValueError("A marker was missing or outside its expected minute")
    return [v - a for v, a in zip(video, sound)]


def main():
    os.chdir(pathlib.Path(__file__).resolve().parents[1])
    pathlib.Path(".local").mkdir(exist_ok=True)
    subprocess.run(["swift", "build", "--target", "MediaCore"], check=True)
    root = pathlib.Path(subprocess.check_output(["swift", "build", "--show-bin-path"], text=True).strip())
    with tempfile.TemporaryDirectory(dir=".local") as tmp:
        folder = pathlib.Path(tmp)
        app, original, sliced = folder / "CheckSync", folder / "source.ts", folder / "relayed.ts"
        subprocess.run(["swiftc", "-parse-as-library", "-swift-version", "6",
                        "-target", f"{platform.machine()}-apple-macos26.0", "-I", root / "Modules",
                        *(root / "MediaCore.build").glob("*.swift.o"),
                        "scripts/check-sync.swift", "-o", app], check=True)
        subprocess.run([
            "ffmpeg", "-v", "error", "-f", "lavfi", "-i", "color=black:s=160x90:r=25:d=1800",
            "-f", "lavfi", "-i", "aevalsrc='if(between(mod(t,60),2,2.2),0.2*sin(2*PI*880*t),0)':s=48000:d=1800",
            "-vf", "drawbox=x=0:y=0:w=iw:h=ih:c=white:t=fill:enable='between(mod(t,60),2,2.2)'",
            "-c:v", "libx264", "-threads", "2", "-preset", "veryfast", "-g", "100", "-keyint_min", "100",
            "-sc_threshold", "0", "-c:a", "aac", "-b:a", "64k", "-mpegts_flags", "+omit_rai", original,
        ], check=True)
        subprocess.run([app, original, sliced], check=True)
        before, after = markers(original), markers(sliced)
        worst = max(abs(t) for t in after)
        delta = max(abs(t - u) for t, u in zip(before, after))
        change = after[-1] - after[0]
        print(f"30 marker pairs. Peak offset {worst*1000:.2f} ms. "
              f"Maximum change from input {delta*1000:.2f} ms. First to last change {change*1000:.2f} ms.")
        if worst > 0.040 or delta > 0.005 or abs(change) > 0.005:
            raise ValueError("Unexpected timing drift")


if __name__ == "__main__":
    main()
