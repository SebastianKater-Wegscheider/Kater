#!/usr/bin/env python3
"""Make synthetic Jellyfin and IPTV review media locally. No accounts or network."""
from datetime import datetime, timedelta, timezone
from pathlib import Path
import subprocess
import tempfile
from xml.etree import ElementTree as ET

ROOT = Path(__file__).resolve().parents[1] / ".local/testflight/review-media"
SHOW = ROOT / "Shows/Kater Lab/Season 01"
TV = ROOT / "TV"


def prepare(number, source, frequency):
    title = f"Kater Lab S01E0{number}"
    film = SHOW / f"{title}.mp4"
    channel = TV / f"channel{number}"
    channel.mkdir(exist_ok=True)
    # Both samples have a quiet tone, a four-second keyframe interval.
    if not film.exists():
        with tempfile.TemporaryDirectory(dir=ROOT) as temp:
            path = Path(temp) / "sample.mp4"
            subprocess.run([
                "ffmpeg", "-nostdin", "-v", "error", "-f", "lavfi", "-i", f"{source}=size=512x288:rate=15",
                "-f", "lavfi", "-i", f"sine=frequency={frequency}:sample_rate=48000", "-t", "150",
                "-filter:a", "volume=0.1", "-c:v", "libx264", "-threads", "1", "-preset", "veryfast",
                "-crf", "28", "-pix_fmt", "yuv420p", "-g", "60", "-sc_threshold", "0", "-c:a", "aac",
                "-b:a", "64k", "-movflags", "+faststart", path], check=True)
            path.replace(film)
    for lang, line in (("en", "Episode"), ("de", "Folge")):
        (SHOW / f"{title}.{lang}.srt").write_text(
            f"1\n00:00:00,000 --> 00:00:15,000\n{line} {number} · {frequency} Hz\n\n"
            f"2\n00:00:55,000 --> 00:01:15,000\n{line} {number} · 01:00\n", encoding="utf-8")
    subprocess.run(["ffmpeg", "-nostdin", "-v", "error", "-y", "-i", film, "-c", "copy", "-hls_time", "4",
                    "-hls_playlist_type", "vod", "-f", "hls", "sample.m3u8"], cwd=channel, check=True)


def main():
    SHOW.mkdir(parents=True, exist_ok=True)
    TV.mkdir(exist_ok=True)
    playlist = ['#EXTM3U x-tvg-url="guide.xml"']
    guide = ET.Element("tv")
    start = datetime.now(timezone.utc).replace(minute=0, second=0, microsecond=0) - timedelta(hours=2)
    for number, (source, frequency) in enumerate([("testsrc", 440), ("testsrc2", 880)], 1):
        prepare(number, source, frequency)
        name = f"Kater Lab {number}"
        playlist += [f'#EXTINF:-1 tvg-id="lab{number}" group-title="Demo",{name}', f"channel{number}/sample.m3u8"]
        ET.SubElement(ET.SubElement(guide, "channel", id=f"lab{number}"), "display-name").text = name
    for hour in range(24 * 14):
        begin = start + timedelta(hours=hour)
        for number in (1, 2):
            program = ET.SubElement(guide, "programme", channel=f"lab{number}", start=begin.strftime("%Y%m%d%H%M%S %z"),
                                    stop=(begin + timedelta(hours=1)).strftime("%Y%m%d%H%M%S %z"))
            ET.SubElement(program, "title").text = f"Demo {number} · {begin:%H:%M} UTC"
    ET.ElementTree(guide).write(TV / "guide.xml", encoding="utf-8", xml_declaration=True)
    (TV / "channels.m3u").write_text("\n".join(playlist) + "\n", encoding="utf-8")
    print(f"Prepared {ROOT}. Refresh the guide before each review. Nothing published.")


if __name__ == "__main__":
    main()
