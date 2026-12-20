"""Small offline regression tests for hybrid source matching. No Apple SDK required."""
from pathlib import Path
import tempfile
import unittest

import compare_playback
import lgpl
import native_credits as credits
import rebuild_support
import relink


class RelinkTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.key = "macos/arm64"
        self.lib = self.root / "kit" / self.key / "Libuavs3d.a"
        self.lib.parent.mkdir(parents=True)
        self.lib.write_bytes(b"fixture")
        self.records = [dict(component="libuavs3d", target="Libuavs3d", sha256=credits.digest(self.lib))]

    def test_uhd_frame_order_and_completeness(self):
        frames = [bytes([i]) * 32 for i in range(24)]
        measure = compare_playback.measure
        self.assertNotEqual(measure("uhd", b"".join(frames)), measure("uhd", b"".join(reversed(frames))))
        for bad in (frames[:-1], [frames[1]] + frames[1:]):
            with self.assertRaisesRegex(ValueError, "Missing or repeated"):
                measure("uhd", b"".join(bad))

    def test_surround_channel_integrity(self):
        channels = [bytes([i, 0]) for i in range(1, 7)]
        def result(samples):
            return compare_playback.measure("surround", b"".join(samples) * 48000)

        self.assertNotEqual(result(channels), result(reversed(channels)))
        for bad in (channels[:2], channels[:2] * 3, [bytes(2)] + channels[1:]):
            with self.assertRaises(ValueError):
                result(bad)

    def test_pins(self):
        index = lgpl.read(credits.INDEX)
        refs = {r["id"]: r for r in index["archives"]}
        for dep, pin in rebuild_support.PINS.items():
            self.assertTrue(refs[dep]["url"].endswith("/tar.gz/" + pin))
        self.assertEqual(set(lgpl.ARCHES), set(rebuild_support.TARGETS))

    def test_replacement_does_not_change_original(self):
        user = self.root / "user"
        replacement = user / self.key / self.lib.name
        replacement.parent.mkdir(parents=True)
        replacement.write_bytes(b"alternative")
        libs, receipts = relink.select(self.records, self.key, self.root / "kit", user, None)
        self.assertEqual(libs, [replacement])
        self.assertEqual(receipts["Libuavs3d"]["archiveSHA256"], credits.digest(replacement))
        self.assertEqual(self.lib.read_bytes(), b"fixture")
        self.lib.write_bytes(b"wrong")
        with self.assertRaisesRegex(ValueError, "Changed original"):
            relink.select(self.records, self.key, self.root / "kit", user, None)

    def test_bad_reference_is_not_extracted(self):
        work = self.root / "work"
        work.mkdir()
        (self.root / "libuavs3d.tar.gz").write_bytes(b"wrong")
        with self.assertRaisesRegex(ValueError, "Source checksum mismatch"):
            rebuild_support.unpack("libuavs3d", work, self.root)
        self.assertFalse(list(work.iterdir()))

    def test_cross_slice_record_rejected(self):
        store = self.root / "products/dependencies/libuavs3d/macos-arm64/id"
        store.mkdir(parents=True)
        (store / "coverage.json").write_text('{"runtimeDigests":{"Libuavs3d":"digest"},'
                                             '"sdkDigest":"sdk","architecture":"arm64","slice":"ios"}')
        with self.assertRaisesRegex(ValueError, "No matching"):
            relink.dependency_files(self.root, self.key,
                                    dict(id="libuavs3d", sha256="sdk", runtime=[dict(target="Libuavs3d")]),
                                    {"Libuavs3d": "digest"})

    def test_missing_object_rejected(self):
        link_map = self.root / "link.map"
        changed = {"Libuavs3d": {"id": "libuavs3d"}, "Libluajit": {"id": "libluajit"}}
        link_map.write_text("[12] /tmp/merged.a(uavs3d.c.o)\n# Ignored lj_vm.o\n")
        with self.assertRaisesRegex(ValueError, "Missing linked object lj_vm"):
            relink.check_objects(link_map, changed)
        link_map.write_bytes(link_map.read_bytes() + b"[13] /tmp/merged.a(lj_vm.o)\n# Sections:\n\xff")
        relink.check_objects(link_map, changed)


if __name__ == "__main__":
    unittest.main()
