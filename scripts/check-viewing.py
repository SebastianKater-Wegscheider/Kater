"""Exercise the actual Mac player and its countdown with a synthetic loopback library."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit


class Library(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def metadata(self, path, item):
        if path.endswith("/UserData"):
            return dict(PlaybackPositionTicks=0, PlayCount=0, Played=False)
        if path.endswith("/PlaybackInfo"):
            streams = [dict(Type="Video", Index=0, Codec="h264"), dict(Type="Audio", Index=1, Codec="aac")]
            if self.server.container == "mkv":
                streams.append(dict(Type="Subtitle", Index=2, Codec="subrip", Language="eng", IsTextSubtitleStream=True))
            source = dict(Id=item, Name=item, Container=self.server.container, RunTimeTicks=120_000_000,
                          SupportsDirectPlay=True, MediaStreams=streams)
            return dict(PlaySessionId="fixture", MediaSources=[source])
        if path.startswith("/MediaSegments/"):
            segments = {
                "first": [("Recap", 0.5, 4), ("Outro", 5, 12)],
                "queued": [("Intro", 0, 9), ("Outro", 9.2, 12)],
            }
            return dict(Items=[dict(Type=kind, StartTicks=int(start * 10_000_000), EndTicks=int(end * 10_000_000))
                               for kind, start, end in segments.get(item, [])])
        if path == "/Items/next":
            return dict(Chapters=[dict(Name="Opening Credits", StartPositionTicks=10_000_000),
                                  dict(Name="Scene", StartPositionTicks=75_000_000)])
        return {}

    def do_GET(self):
        url = urlsplit(self.path)
        path = url.path
        self.rfile.read(int(self.headers.get("Content-Length", 0)))
        if path.startswith("/MediaSegments/"):
            # Jellyfin 12 rejects a comma-separated list in a single enum value.
            if any("," in value for value in parse_qs(url.query).get("includeSegmentTypes", [])):
                self.send_error(400, "Invalid includeSegmentTypes")
                return
        if path.startswith("/Videos/"):
            media = self.server.media
            requested = self.headers.get("Range")
            start, end = requested.removeprefix("bytes=").split("-") if requested else ("0", "")
            first = int(start)
            last = min(len(media), int(end) + 1 if end else len(media))
            self.send_response(206 if requested else 200)
            self.send_header("Accept-Ranges", "bytes")
            if requested:
                self.send_header("Content-Range", f"bytes {first}-{last - 1}/{len(media)}")
            self.send_header("Content-Type", "video/mp4" if self.server.container == "mp4" else "video/x-matroska")
            data = media[first:last]
        else:
            data = json.dumps(self.metadata(path, path.split("/")[2])).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(data)

    do_HEAD = do_POST = do_GET


def stage_player(folder, archive=None):
    import lgpl
    import native_release

    if archive is None:
        lgpl.stage(folder)
        return
    inputs = archive / "Inputs"
    fingerprint = native_release.verify(inputs)
    # Use the pinned wrapper sources and replace only the checked framework.
    lgpl.stage(folder)
    framework = native_release.FRAMEWORK
    for platform in lgpl.ARCHES:
        shutil.copyfile(lgpl.binary_for(inputs / framework, platform), lgpl.binary_for(folder / framework, platform))
    shutil.copyfile(inputs / framework / "build-record.json", folder / framework / "build-record.json")
    for platform in lgpl.ARCHES:
        native_release.verify_framework(folder, platform)
    print("Verified source-built hybrid", fingerprint, flush=True)


def build(folder, native, *, probe=Path("scripts/check-viewing.swift"), prepare=None, network_shares=False,
          archive=None):
    player = [p for p in Path("Sources/MediaPlayer").glob("*.swift") if p.name != "PlayerApp.swift"]
    if not native:
        binary = folder / "CheckViewing"
        subprocess.run(["scripts/compile-check.sh", "debug", *player, probe, "-o", binary], check=True)
        return binary

    stage_player(folder, archive)
    for name in ("MediaCore", "MPVPlayback"):
        shutil.copytree(Path("Sources") / name, folder / "Sources" / name)
    if prepare:
        prepare(folder)
    else:
        shutil.copy2("scripts/fixture-subtitle.swift", folder / "Sources/MediaCore/FixtureSubtitle.swift")
        shutil.copy2("scripts/fixture-trakt.swift", folder / "Sources/MediaCore/FixtureTrakt.swift")
    sources = folder / "Sources/CheckViewing"
    sources.mkdir()
    if probe.name in ("check-nas.swift", "check-nextcloud.swift"):
        shutil.copy2("scripts/network-playback.swift", sources)
    for path in [*player, probe]:
        shutil.copy2(path, sources)
    (folder / "Package.swift").write_text("""// swift-tools-version: 6.3
import PackageDescription
let package = Package(name: "CheckViewing", platforms: [.macOS("26.0")],
    dependencies: [.package(path: "MPVUI")],
    targets: [
        .target(name: "MediaCore"),
        .target(name: "MPVPlayback", dependencies: ["MediaCore", .product(name: "MPVUI", package: "MPVUI")]),
        .executableTarget(name: "CheckViewing", dependencies: ["MediaCore", "MPVPlayback"])
    ])
""")
    if network_shares:
        import smb
        smb.stage(folder)
        spec = folder / "Package.swift"
        spec.write_text(spec.read_text().replace('dependencies: [.package(path: "MPVUI")]',
            'dependencies: [.package(path: "MPVUI"), .package(path: "SwiftSMB")]').replace(
            '.target(name: "MediaCore")', '.target(name: "MediaCore", dependencies: [.product(name: "libsmb2", package: "SwiftSMB")])'))
    subprocess.run(["swift", "build", "--jobs", "2"], cwd=folder, check=True)
    return folder / ".build/debug/CheckViewing"


def run(binary, video):
    with ThreadingHTTPServer(("127.0.0.1", 0), Library) as server:
        server.container = video.suffix[1:]
        server.media = video.read_bytes()
        print("Checking", server.container, flush=True)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            subprocess.run([binary, str(server.server_port), server.container,
                            "-playback.autoplay", "YES", "-playback.countdown", "5",
                            "-playback.limit", "0", "-playback.checkIn", "3",
                            "-playback.recapMode", "automatic", "-playback.introMode", "automatic",
                            "-playback.creditsMode", "automatic"], check=True, timeout=100)
        finally:
            server.shutdown()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    profile = parser.add_mutually_exclusive_group()
    profile.add_argument("--lgpl", action="store_true", help="Test MP4 and MKV with the local comparison build")
    profile.add_argument("--hybrid-archive", type=Path, help="Test MP4 and MKV with the locked release framework")
    args = parser.parse_args()
    archive = args.hybrid_archive.resolve() if args.hybrid_archive else None
    hybrid = args.lgpl or archive is not None
    os.chdir(Path(__file__).resolve().parents[1])
    Path(".local").mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=".local") as directory:
        root = Path(directory).resolve()
        executable = build(root, hybrid, archive=archive)
        ffmpeg = ["ffmpeg", "-nostdin", "-v", "error"]
        sample = root / "episode.mp4"
        subprocess.run([*ffmpeg, "-f", "lavfi", "-i", "testsrc2=size=320x180:rate=24", "-f", "lavfi", "-i",
                        "anullsrc=r=44100:cl=stereo", "-t", "12", "-c:v", "libx264", "-pix_fmt", "yuv420p",
                        "-c:a", "aac", "-movflags", "+faststart", sample], check=True)
        run(executable, sample)
        if hybrid:
            mkv = sample.with_suffix(".mkv")
            srt = root / "sample.srt"
            srt.write_text("1\n00:00:01,000 --> 00:00:07,000\nTiming check\n")
            subprocess.run([*ffmpeg, "-i", sample, "-i", srt, "-c", "copy", mkv], check=True)
            run(executable, mkv)
