#!/usr/bin/env python3
"""Offline regression controls for the default source-built archive profile."""
import argparse
import copy
from pathlib import Path
import tempfile
import unittest

import lgpl
import native_release as release
import testflight


class Checks(unittest.TestCase):
    def test_otool_headers_do_not_count_as_dependencies(self):
        executable = Path("/builds/gnutls-alpha (QA)/Kater")
        system = "\t/usr/lib/libSystem.B.dylib (compatibility version 1.0.0)"
        for suffix in (":", " (architecture x86_64):", " (architecture arm64):"):
            listing = f"{executable}{suffix}\n{system}"
            self.assertEqual(testflight.checked_links(executable, listing, False), system)
            for name in ("libgnutls.dylib", "libcrypto.dylib", "CarPlay.framework/CarPlay"):
                with self.assertRaisesRegex(ValueError, "Unexpected player"):
                    testflight.checked_links(executable, listing + f"\n\t@rpath/{name} (version 1)", True)
        hybrid = f"\t{lgpl.INSTALL_NAME} (version 1)\n\t@rpath/libsmb2.framework/Versions/A/libsmb2 (version 1)"
        self.assertEqual(testflight.checked_links(executable, hybrid, True), hybrid)
        with self.assertRaisesRegex(ValueError, "Unexpected player"):
            testflight.checked_links(executable, hybrid, False)

    def test_only_the_locked_version_overrides_the_original_build(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            (root / "other").mkdir()
            self.assertEqual(release.default_build(root), root)
            selected = root / release.identity(lgpl.read(release.LOCK))
            selected.mkdir()
            self.assertEqual(release.default_build(root), selected)

    def test_release_credits_identify_selected_tls_libraries(self):
        text = release.release_attribution("tested-build")
        self.assertIn("Native build tested-build", text)
        for row in lgpl.read(release.INDEX)["archives"]:
            if row["id"] in {"gnutls", "libtasn1"}:
                self.assertIn(row["name"], text)

    def test_explicit_smaller_profile_only(self):
        parser = argparse.ArgumentParser()
        testflight.profiles(parser)
        self.assertTrue(parser.parse_args([]).lgpl)
        self.assertTrue(parser.parse_args(["--lgpl"]).lgpl)
        self.assertFalse(parser.parse_args(["--av-only"]).lgpl)

    def test_no_reference_fallback(self):
        with tempfile.TemporaryDirectory() as d:
            with self.assertRaisesRegex(ValueError, "Missing verified"):
                release.install(Path(d), Path(d))

    def test_lock_covers_all_platforms(self):
        data = lgpl.read(release.LOCK)
        self.assertEqual(data["reference"], lgpl.NATIVE_INPUTS)
        self.assertEqual(set(data["binaries"]), set(lgpl.ARCHES))
        modified = copy.deepcopy(data)
        modified["binaries"]["ios"] = "0" * 64
        self.assertNotEqual(release.identity(modified), release.identity(data))

    def test_selection_and_tampering(self):
        reference, verified = {"slices": {}}, {}
        for key in release.SLOTS:
            names = ["Libssl", "Libcrypto"] + ["lib" + str(i) for i in range(19 if key.startswith("macos/") else 18)]
            rows = [dict(component=n, target=n, sha256="reference") for n in names + ["mpv"]]
            reference["slices"][key] = rows
            libraries = {n: dict(component=n, sha256="new", originalSHA256="reference", sameAsOriginal=False)
                         for n in names}
            verified[key] = dict(libraries=libraries, pending=[], objects={n: 1 for n in names[2:] + ["mpv"]})
        result = release.selection(reference, verified)
        self.assertEqual(sum(r["sha256"] == "new" for rows in result["slices"].values() for r in rows), 82)
        self.assertEqual(result["slices"]["macos/arm64"][-1]["sha256"], "reference")
        for field in ("objects", "libraries"):
            altered = copy.deepcopy(verified)
            del altered["ios/arm64"][field]["lib0"]
            with self.assertRaises(ValueError):
                release.selection(reference, altered)
        verified["tvos/arm64"]["libraries"]["lib1"]["sha256"] = "reference"
        with self.assertRaises(ValueError):
            release.selection(reference, verified)

    def test_uhd_and_audio_are_mandatory(self):
        results = {name: dict(bytes=24 * 320 * 180 * 4) for name in release.compare_playback.CASES}
        results.update(dts=dict(bytes=192512), truehd=dict(bytes=192000),
                       surround=dict(channelSHA256=list(range(6)), samplesPerChannel=48000),
                       uhd=dict(decoder="videotoolbox-copy", output="3840x2160 BGR0", frameSHA256=list(range(24))))
        data = dict(framesPerCase=24, libraries=dict(original="base", replacement="new"),
                    comparisons={k: dict(original=v, replacement=v) for k, v in results.items()})
        release.validate_quality(data, "base", "new")
        with self.assertRaises(ValueError):
            release.validate_quality(data, "base", "different")
        results["uhd"]["frameSHA256"][0] = 1
        with self.assertRaises(ValueError):
            release.validate_quality(data, "base", "new")
        del data["comparisons"]["surround"]
        with self.assertRaises(ValueError):
            release.validate_quality(data, "base", "new")

    def test_modified_source_and_external_alias(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            f = root / "sources.json"
            f.write_text("original")
            before = release.tree(root)
            f.write_text("changed")
            self.assertNotEqual(before, release.tree(root))
            (root / "alias").symlink_to(f)
            with self.assertRaises(ValueError):
                release.tree(root)


if __name__ == "__main__":
    unittest.main()
