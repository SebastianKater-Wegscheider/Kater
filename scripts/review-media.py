#!/usr/bin/env python3
"""Make synthetic Jellyfin and IPTV review media locally. No accounts or network."""
from datetime import datetime, timedelta, timezone
import argparse
import json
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


def verify():
    expected = {TV / "channels.m3u", TV / "guide.xml"}
    lines = (TV / "channels.m3u").read_text().splitlines()
    guide = ET.parse(TV / "guide.xml")
    if len(lines) != 5 or lines[0] != '#EXTM3U x-tvg-url="guide.xml"':
        raise ValueError("Invalid demo guide reference")
    if [c.get("id") for c in guide.findall("channel")] != ["lab1", "lab2"] or len(guide.findall("programme")) != 672:
        raise ValueError("Unexpected XMLTV channels or programme count")
    for number in (1, 2):
        film = SHOW / f"Kater Lab S01E0{number}.mp4"
        stream = TV / f"channel{number}/sample.m3u8"
        expected.update((film, stream))
        if (lines[2 * number] != stream.relative_to(TV).as_posix()
                or f'tvg-id="lab{number}"' not in lines[2 * number - 1]):
            raise ValueError("Invalid M3U channel link")
        for language, word in (("en", "Episode"), ("de", "Folge")):
            subtitle = film.with_suffix(f".{language}.srt")
            expected.add(subtitle)
            if f"{word} {number} · 01:00" not in subtitle.read_text(encoding="utf-8"):
                raise ValueError("Missing resume subtitle")
        rows = stream.read_text().splitlines()
        segments = [s for s in rows if s and not s.startswith("#")]
        if (rows[-1] != "#EXT-X-ENDLIST" or segments != [f"sample{i}.ts" for i in range(38)]
                or any("URI=" in row for row in rows)):
            raise ValueError("Incomplete or external HLS sample")
        expected.update(stream.parent / segment for segment in segments)
        for path in (film, stream):
            probe = json.loads(subprocess.check_output([
                "ffprobe", "-v", "error", "-protocol_whitelist", "file", "-show_entries",
                "stream=codec_name:format=duration", "-of", "json", path]))
            if ({s["codec_name"] for s in probe["streams"]} != {"h264", "aac"}
                    or abs(float(probe["format"]["duration"]) - 150) > 0.1):
                raise ValueError("Unexpected demo codecs or duration")
        entries = guide.findall(f"programme[@channel='lab{number}']")
        now = datetime.now(timezone.utc)
        end = None
        if len(entries) != 336:
            raise ValueError("Incomplete programme schedule")
        for item in entries:
            begin, stop = (datetime.strptime(item.attrib[key], "%Y%m%d%H%M%S %z") for key in ("start", "stop"))
            if (end is not None and end != begin) or stop - begin != timedelta(hours=1) or (not end and begin > now):
                raise ValueError("Discontinuous programme schedule")
            end = stop
        if end < now + timedelta(days=13):
            raise ValueError("Refresh the demo guide before review")
    files = {path for path in ROOT.rglob("*") if path.is_file() or path.is_symlink()}
    if files != expected or any(path.is_symlink() or path.stat().st_size == 0 for path in files):
        raise ValueError("Unexpected, missing or empty files in the private demo directory")
    print("Verified 2 MP4s, 4 subtitles, 76 HLS segments and 672 programme entries.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--verify", action="store_true", help="Only check the existing local demo")
    if parser.parse_args().verify:
        return verify()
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
    verify()
    print(f"Prepared {ROOT}. Refresh the guide before each review. Nothing published.")


if __name__ == "__main__":
    main()
