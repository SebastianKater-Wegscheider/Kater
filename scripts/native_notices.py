"""Write additional Rust notices for a private rebuild without modifying the frozen baseline."""
import argparse
from html.parser import HTMLParser
import json
from pathlib import Path
import shutil
import tarfile
import tomllib

from native_credits import INDEX
from native_rust import checked, DOVI_LOCK, STD_LOCK

RUST_DOCS = {
    "share/doc/rust/COPYRIGHT-library.html": "c12ee4583aa62ffc19e779d994d5cda9a9400d86701ecd88c43e59bb2084cb43",
    "share/doc/rust/licenses/Apache-2.0.txt": "074e6e32c86a4c0ef8b3ed25b721ca23aca83df277cd88106ef7177c354615ff",
    "share/doc/rust/licenses/MIT.txt": "b85dcd3e453d05982552c52b5fc9e0bdd6d23c6f8e844b984a88af32570b0cc0",
    "lib/rustlib/src/rust/library/compiler-builtins/LICENSE.txt":
        "ab6eec6caf0fa5775e411c7a8bc6a45c4ef2956b0980b157ab74fc5cd62a928b",
    "lib/rustlib/src/rust/library/compiler-builtins/libm/LICENSE.txt":
        "3823dda7cf046602f4b4e77ec8e227863dc4736037cc85bb33d9f19febe16bb7",
}


class Text(HTMLParser):
    def __init__(self):
        super().__init__()
        self.parts = []

    def handle_data(self, data):
        self.parts.append(data)

    def handle_endtag(self, name):
        if name in {"p", "li", "tr", "h1", "h2", "h3", "pre", "summary"}:
            self.parts.append("\n")
        elif name in {"td", "th"}:
            self.parts.append(" ")


def collect(base, destination=None):
    evidence = base / "rust-evidence"
    destination = destination or evidence
    found = json.loads((evidence / "sources.json").read_text())
    known = {r["sha256"] for r in json.loads(INDEX.read_text())["archives"] if r["group"] == "libdovi"}
    locks = {}
    for file, sha in (("dolby_vision.lock", DOVI_LOCK), ("library.lock", STD_LOCK)):
        parsed = tomllib.loads(checked(evidence / file, sha).read_text())
        for row in parsed["package"]:
            if "checksum" in row:
                locks[row["name"] + "-" + row["version"]] = row["checksum"]
    chunks = ["Additional sources for libdovi and the Rust standard library"]
    for tag, row in sorted(found.items()):
        if tag not in locks or locks[tag] != row["sha256"]:
            raise ValueError("Check crate " + tag)
        if locks[tag] in known:
            continue
        chunks.append(tag + "\n" + row["url"])
        if not row["notices"]:
            raise ValueError("No notices for " + tag)
        with tarfile.open(checked(evidence / tag / (tag + ".crate"), locks[tag])) as archive:
            for name in sorted(row["notices"]):
                item, = (m for m in archive if m.isfile() and Path(m.name).name == name and
                         Path(m.name).parent in (Path(tag), Path(tag) / "LICENSES"))
                chunks.append(item.name + "\n" + archive.extractfile(item).read().decode())
    for name, sha in RUST_DOCS.items():
        path = checked(base / "tools/rust" / name, sha)
        if path.suffix == ".html":
            shutil.copyfile(path, destination / path.name)
            doc = Text()
            doc.feed(path.read_text())
            doc.close()
            chunks.append("".join(doc.parts))
        else:
            chunks.append(name + "\n" + path.read_text())
    (destination / "AdditionalNotices.txt").write_text("\n\n".join(chunks) + "\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("dest", type=Path)
    collect(parser.parse_args().dest)
