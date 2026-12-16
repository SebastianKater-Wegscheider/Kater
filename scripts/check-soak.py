"""Exercise both decoders and large seeks on disposable local media. Requires fixtures.sh and hd-fixtures.sh."""
import argparse
import pathlib
import runpy
import shutil
import statistics
import subprocess
import tempfile
import time


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seconds", type=int, default=600, help="Continuous playback per engine, 15 to 1200 seconds")
    parser.add_argument("--probe", type=pathlib.Path, help="Reuse an existing local CheckSoak build")
    args = parser.parse_args()
    if not 15 <= args.seconds <= 1200:
        parser.error("--seconds must be between 15 and 1200")
    with tempfile.TemporaryDirectory(dir=".local") as temp:
        root = pathlib.Path(temp).resolve()
        if args.probe:
            binary = args.probe
        else:
            build = root / "build"
            build.mkdir()
            binary = runpy.run_path("scripts/check-viewing.py")["build"](
                build, True, probe=pathlib.Path("scripts/check-soak.swift"), prepare=lambda _: None)
        folder = root / "files"
        folder.mkdir()
        large = folder / "Large.mkv"
        subprocess.run(["ffmpeg", "-nostdin", "-v", "error", "-stream_loop", "94", "-i", ".local/media/hd-4.mp4",
                        "-c", "copy", large], check=True)
        if large.stat().st_size <= 2**31:
            raise RuntimeError("Large-file fixture too small")
        print("Large MKV bytes", large.stat().st_size, flush=True)
        shutil.copyfile(".local/media/movie.mp4", folder / "Movie.mp4")
        for stem in ("Movie", "Large"):
            (folder / (stem + ".en.srt")).write_text("1\n00:00:10,000 --> 00:00:14,000\nMarker\n\n")
        process = subprocess.Popen([binary, folder, str(args.seconds)])
        start = time.monotonic()
        samples = []
        try:
            while process.poll() is None:
                if time.monotonic() - start > args.seconds * 2 + 300:
                    raise TimeoutError("Playback deadline")
                sample = subprocess.run(["ps", "-o", "rss=", "-p", str(process.pid)],
                                        text=True, capture_output=True).stdout.strip()
                if sample.isdigit():
                    samples.append(int(sample) / 1024)
                    if len(samples) % 10 == 0:
                        print("Elapsed seconds", round(time.monotonic() - start), "RSS MiB", round(samples[-1], 1), flush=True)
                time.sleep(2)
            if process.returncode or not samples:
                raise RuntimeError("Playback check failed")
            print("Process RSS MiB, median", round(statistics.median(samples), 1), "peak", round(max(samples), 1))
        finally:
            if process.poll() is None:
                process.kill()
                process.wait()


if __name__ == "__main__":
    main()
