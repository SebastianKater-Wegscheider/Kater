"""Check German UI copy, including dynamic keys and optional Xcode extraction output."""
import argparse
from collections import Counter
import json
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / "Sources/MediaPlayer"
CORE = ROOT / "Sources/MediaCore"
FORMAT = re.compile(r"%(?:\d+\$)?(lld|ld|d|@|%|f)")


def required_keys():
    # The compiler cannot see enum-backed picker values or errors from MediaCore.
    for source, enum in [(CORE / "LibraryDiscovery.swift", "SearchScope"),
                         (CORE / "LibraryDiscovery.swift", "WatchedFilter"),
                         (CORE / "Viewing.swift", "SoundPreset"),
                         (CORE / "Trakt.swift", "TraktList"),
                         (APP / "Navigation.swift", "Destination"),
                         (APP / "Personalization.swift", "ShelfRow"),
                         (APP / "Watching.swift", "MacAction")]:
        body = source.read_text().split(f"enum {enum}:", 1)[1].split("\n}", 1)[0]
        for line in body.splitlines():
            if line.strip().startswith("case "):
                yield from re.findall(r'=\s*"([^"]+)"', line)
    for name in ["Downloads", "Media", "QuickConnect", "OpenSubtitles", "Trakt", "Vault"]:
        body = (CORE / f"{name}.swift").read_text().split("var errorDescription:", 1)[1].split("\n    }", 1)[0]
        yield from (key for key in re.findall(r'"([^"\n]+)"', body) if "\\(" not in key)
    for name in ["TraktSession", "SubtitleSession"]:
        for line in (CORE / f"{name}.swift").read_text().splitlines():
            if "message = " in line:
                yield from re.findall(r'"([^"\\\n]+)"', line)
    for path in APP.glob("*.swift"):
        yield from re.findall(r'(?:ConnectionField|destination)\("([^"\\\n]+)"', path.read_text())
        yield from re.findall(r'(?:locale\.label|notificationText)\("([^"\\\n]+)"\)', path.read_text())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("build", type=Path, nargs="*",
                        help="Xcode intermediates built with SWIFT_EMIT_LOC_STRINGS=YES")
    args = parser.parse_args()
    entries = json.loads((APP / "Localizable.xcstrings").read_text())["strings"]
    issues = []
    required = set(required_keys())
    extracted = set()
    for folder in args.build:
        count = 0
        for path in folder.rglob("*.stringsdata"):
            record = json.loads(path.read_text())
            if Path(record["source"]).parent.name not in {"MediaPlayer", "Touch"}:
                continue
            keys = record["tables"].get("Localizable", [])
            extracted.update(item["key"] for item in keys)
            count += len(keys)
        if not count:
            issues.append(f"No MediaPlayer strings extracted in {folder}")
    for key in sorted((required | extracted) - entries.keys()):
        issues.append(f"Missing German entry for {key!r}")
    for key, entry in entries.items():
        unit = entry.get("localizations", {}).get("de", {}).get("stringUnit", {})
        if unit.get("state") != "translated" or not unit.get("value", "").strip():
            issues.append(f"Untranslated entry for {key!r}")
        elif Counter(FORMAT.findall(key)) != Counter(FORMAT.findall(unit["value"])):
            issues.append(f"Placeholders differ for {key!r}")
    print(f"{len(entries)} entries, {len(required)} dynamic keys, {len(extracted)} compiler keys")
    if issues:
        sys.exit("\n".join(issues))


if __name__ == "__main__":
    main()
