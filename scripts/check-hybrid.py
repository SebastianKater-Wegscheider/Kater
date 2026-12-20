#!/usr/bin/env python3
"""Offline negative controls for vendor evidence, attribution and hybrid beta checks."""
import hashlib
import io
import plistlib
from pathlib import Path
import tarfile
import tempfile
import unittest
from unittest.mock import patch
import zipfile

import hybrid_evidence
import hybrid_link_map
import internal_beta
import native_credits


class HybridChecks(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)

    def test_notice_requires_exact_content_and_unique_path(self):
        path = self.root / "sample.tar.gz"
        item = dict(id="sample", name="Sample", url="https://example.org/sample", notices=["src/LICENSE"])
        for copies in (1, 2):
            with tarfile.open(path, "w:gz") as t:
                for _ in range(copies):
                    m = tarfile.TarInfo("src/LICENSE")
                    m.size = 7
                    t.addfile(m, io.BytesIO(b"notice!"))
            item["sha256"] = native_credits.digest(path)
            if copies == 1:
                self.assertIn("src/LICENSE\nnotice!", native_credits.notice_block([item], self.root))
                item["sha256"] = "0" * 64
                with self.assertRaisesRegex(ValueError, "checksum"):
                    native_credits.notice_block([item], self.root)
            else:
                with self.assertRaisesRegex(ValueError, "Invalid notice"):
                    native_credits.notice_block([item], self.root)

    def test_vendor_tls_archive_is_separate_from_release_sources(self):
        source = self.root / "vendor"
        source.write_bytes(b"earlier archive")
        ref = dict(id="gnutls", url="https://example.org/older.tar.xz", sha256=native_credits.digest(source))
        with patch.object(native_credits, "fetch", return_value=source):
            spec = dict(referenceArchive=ref)
            self.assertEqual(hybrid_evidence.reference_sources(self.root, "gnutls", spec), (source, [ref["url"]]))
            source.write_bytes(b"other version")
            with self.assertRaisesRegex(ValueError, "vendor reference"):
                hybrid_evidence.reference_sources(self.root, "gnutls", spec)

    def test_release_metadata_and_download_are_independent(self):
        data = b"fixture"
        sha = hashlib.sha256(data).hexdigest()
        f = self.root / sha / sha / "archive.zip"
        f.parent.mkdir(parents=True)
        f.write_bytes(data)
        lock = dict(url="https://example.org/sdk.zip", sha256=sha)
        asset = dict(browser_download_url=lock["url"], name="sdk.zip", id=3, size=len(data), digest="sha256:" + sha)
        spec = dict(assets={"sdk.zip": 3})
        self.assertEqual(hybrid_evidence.published_asset(dict(assets=[asset]), spec, lock, self.root), f)
        for entries in ([], [asset, asset], [dict(asset, digest="missing")], [dict(asset, id=4)]):
            with self.assertRaises(ValueError):
                hybrid_evidence.published_asset(dict(assets=entries), spec, lock, self.root)
        f.write_bytes(b"changed")
        with self.assertRaisesRegex(ValueError, "Unexpected vendor ZIP"):
            hybrid_evidence.published_asset(dict(assets=[asset]), spec, lock, self.root)

    def test_matching_cpu_does_not_select_simulator(self):
        src = self.root / "sdk.zip"
        entry = dict(SupportedPlatform="tvos", SupportedArchitectures=["arm64"], BinaryPath="lib.a")
        with zipfile.ZipFile(src, "w") as z:
            z.writestr("SDK.xcframework/Info.plist", plistlib.dumps(dict(AvailableLibraries=[
                dict(entry, LibraryIdentifier="sim", SupportedPlatformVariant="simulator"),
                dict(entry, LibraryIdentifier="device")])))
            for key in ("sim", "device"):
                z.writestr(f"SDK.xcframework/{key}/lib.a", key)
        with patch.object(hybrid_evidence.lgpl, "output", return_value="arm64"):
            record, = hybrid_evidence.sliced(src, "test", ["tvos/arm64"])
            self.assertEqual(record[2], hashlib.sha256(b"device").hexdigest())

    def test_dead_code_does_not_count_as_live(self):
        m = self.root / "link.map"
        m.write_text("# Object files:\n[ 1] /kit/mpv.a(m.o)\n[ 2] /kit/avcodec.a(c.o)\n"
                     "[ 3] /kit/ssl.a(s.o)\n# Symbols:\n0x10 0x10 [  1] _mpv\n0x20 0x20 [ 2] _av\n"
                     "0x30 0x00 [ 3] _ssl\n# Dead Stripped Symbols:\n0x40 0x10 [ 3] _dead\n")
        self.assertEqual(hybrid_link_map.live_members(m), {"mpv": ["m.o"], "avcodec": ["c.o"]})

    def test_no_implicit_profile_change(self):
        with self.assertRaisesRegex(ValueError, "--lgpl"):
            internal_beta.check_build(self.root, hybrid=True)
        (self.root / "Inputs/NativeEvidence").mkdir(parents=True)
        with self.assertRaisesRegex(ValueError, "--lgpl"):
            internal_beta.check_build(self.root)

    def test_mismatched_symbols_rejected(self):
        with patch.object(internal_beta, "uuid_set", side_effect=[{("aaa", "arm64")}, {("bbb", "arm64")}]):
            with self.assertRaisesRegex(ValueError, "debug symbols"):
                internal_beta.check_symbols(self.root / "Kater", self.root / "Kater.dSYM")

    def test_partial_sources_rejected(self):
        sources = self.root / "PlayerSources"
        sources.mkdir()
        (sources / "SHA256SUMS").write_text("")
        (sources / "unexpected").write_text("extra")
        with self.assertRaisesRegex(ValueError, "Incomplete"):
            internal_beta.check_native_sources(self.root)


if __name__ == "__main__":
    unittest.main()
