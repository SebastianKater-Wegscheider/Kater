"""Check repository links and current version labels using only Git and Python."""
from functools import lru_cache
from pathlib import Path
import posixpath
import re
import subprocess
from urllib.parse import unquote, urlsplit

ROOT = Path(__file__).resolve().parents[1]
LINK = re.compile(r"""\]\(<?([^\s)>]+)>?(?:\s+"[^"]*")?\)|(?:href|src)=["']([^"']+)["']""")
FENCE = re.compile(r"^ *(`{3,}|~{3,})")
HEADING = re.compile(r"^#{1,6}\s+(.+)$")


def prose(path):
    fence = None
    for number, line in enumerate((ROOT / path).read_text(encoding="utf-8").splitlines(), 1):
        marker = FENCE.match(line)
        if marker:
            if not fence:
                fence = marker[1]
            elif marker[1].startswith(fence):
                fence = None
        elif not fence:
            yield number, line


@lru_cache(maxsize=None)
def anchors(path):
    result = set()
    for _, line in prose(path):
        match = HEADING.match(line)
        if match:
            title = re.sub(r"\[([^]]+)\]\([^)]+\)", r"\1", match[1])
            slug = re.sub(r"[^\w -]", "", title.strip().lower()).replace(" ", "-")
            anchor = slug
            index = 0
            while anchor in result:
                index += 1
                anchor = f"{slug}-{index}"
            result.add(anchor)
    return result


def main():
    tracked = subprocess.check_output(["git", "ls-files", "-z"], cwd=ROOT).decode().split("\0")
    files = {f for f in tracked if f and (ROOT / f).is_file()}
    directories = {str(p) for f in files for p in Path(f).parents}
    targets = files | directories
    errors = []
    count = 0
    for path in sorted(files):
        if not path.endswith(".md"):
            continue
        for line, body in prose(path):
            for target, attribute in LINK.findall(body):
                link = target or attribute
                parts = urlsplit(link)
                if parts.scheme in {"http", "https", "mailto"}:
                    continue
                count += 1
                dest = posixpath.normpath(posixpath.join(posixpath.dirname(path), unquote(parts.path))) if parts.path else path
                if parts.scheme or parts.netloc or dest not in targets:
                    errors.append(f"{path}:{line} missing repository target {link}")
                elif parts.fragment and dest.endswith(".md") and unquote(parts.fragment) not in anchors(dest):
                    errors.append(f"{path}:{line} missing heading {link}")
    project = (ROOT / "project.yml").read_text()
    version = re.search(r'(?m)^\s+MARKETING_VERSION: "?([\d.]+)', project)[1]
    build = re.search(r'(?m)^\s+CURRENT_PROJECT_VERSION: "?(\d+)', project)[1]
    label = f"{version} ({build})"
    for path in ("README.md", "ALPHA.md", "docs/GUIDE.md"):
        if label not in (ROOT / path).read_text():
            errors.append(f"{path} expected current build {label}")
    if errors:
        raise SystemExit("\n".join(errors))
    print(f"Checked {count} local references and the current build label {label}.")


if __name__ == "__main__":
    main()
