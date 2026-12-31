#!/usr/bin/env python3
# SPDX-License-Identifier: MPL-2.0
"""Create the silent, two-disc collection used by VersionedMusicTests."""
import argparse
from pathlib import Path
import subprocess


def generate(directory):
    directory.mkdir(mode=0o700, parents=True, exist_ok=False)
    for position, title in enumerate(("Die Fähre", "Night Windows", "Die Fähre (Reprise)"), 1):
        tags = {
            "title": title, "album": "Über den Fluss", "artist": "Mara Vé", "album_artist": "Mara Vé",
            "date": "2024", "track": str(position if position <= 2 else 1), "disc": "2" if position == 3 else "1",
            "musicbrainz_albumid": "00000000-0000-4000-8000-000400000003",
            "musicbrainz_releasegroupid": "00000000-0000-4000-8000-000100000003",
            "musicbrainz_trackid": f"00000000-0000-4000-8000-00020000030{position}",
            "musicbrainz_artistid": "00000000-0000-4000-8000-000300000009",
        }
        command = ["ffmpeg", "-v", "error", "-nostdin", "-n", "-f", "lavfi",
                   "-i", "anullsrc=r=44100:cl=stereo", "-t", "5"]
        for key, value in tags.items():
            command.extend(["-metadata", f"{key}={value}"])
        subprocess.run([*command, str(directory / f"window-{position}.flac")], check=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path, help="New directory for fictional media")
    generate(parser.parse_args().directory)
