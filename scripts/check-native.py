#!/usr/bin/env python3
"""Offline failure controls for the private Apple support-library rebuild."""
import hashlib
from pathlib import Path
import tempfile
import unittest

import native_build
import native_rust
import native_verify as verify


MODERN = """      cmd LC_BUILD_VERSION
  cmdsize 24
 platform 2
    minos 16.0
      sdk n/a
   ntools 0
"""
LEGACY = """      cmd LC_VERSION_MIN_IPHONEOS
  cmdsize 16
  version 10.0
      sdk n/a
"""


class NativeTests(unittest.TestCase):
    def test_mobile_cpu_does_not_imply_platform(self):
        for other in ("macos/arm64", "tvos/arm64"):
            with self.assertRaises(ValueError):
                verify.check_load_commands(MODERN, other, 1)
        with self.assertRaises(ValueError):
            verify.check_load_commands(MODERN.replace("platform 2", "platform 7"), "ios/arm64", 1)

    def test_older_rust_load_command(self):
        self.assertEqual(verify.check_load_commands(LEGACY + MODERN, "ios/arm64", 2), ["10.0", "16.0"])

    def test_missing_or_mixed_objects(self):
        for text in (MODERN, LEGACY + MODERN.replace("platform 2", "platform 3"), ""):
            with self.assertRaises(ValueError):
                verify.check_load_commands(text, "ios/arm64", 2)

    def test_newer_minimum_os(self):
        with self.assertRaises(ValueError):
            verify.check_load_commands(MODERN.replace("16.0", "16.0.1"), "ios/arm64", 1)

    def test_unverified_archive(self):
        with tempfile.TemporaryDirectory() as tmp:
            src = Path(tmp) / "libass.tar.gz"
            src.write_bytes(b"unexpected archive")
            job = object.__new__(native_build.Build)
            job.sources = Path(tmp)
            with self.assertRaisesRegex(ValueError, "Unverified source"):
                job.source("libass")

    def test_indirect_source_and_recipe_required(self):
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            (base / "recipes").mkdir()
            script = b"example"
            sha = hashlib.sha256(script).hexdigest()
            file = base / "recipes" / (sha + ".py")
            file.write_bytes(script)
            pins = {k: v["sha256"] for k, v in native_build.SOURCES.items()}
            selected = {"libshaderc", "glslang", "spirv-headers", "spirv-tools"}
            row = dict(target="arm64-apple-ios16.0", recipe=sha, sdk="sdk", xcode="xcode",
                       commands=["build"], sources={k: pins[k] for k in selected})
            verify.check_receipt(base, "ios/arm64", "libshaderc", row, pins)
            row["sources"].pop("glslang")
            with self.assertRaisesRegex(ValueError, "Unverified sources"):
                verify.check_receipt(base, "ios/arm64", "libshaderc", row, pins)
            file.write_bytes(b"changed")
            with self.assertRaisesRegex(ValueError, "recipe"):
                verify.check_receipt(base, "ios/arm64", "libshaderc", row, pins)

    def test_cargo_lock_change(self):
        with self.assertRaisesRegex(ValueError, "Rust build"):
            native_rust.check_record(dict(cargoLock="changed"), Path("."))

    def test_tls_receipt_requires_both_pinned_sources(self):
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            (base / "recipes").mkdir()
            recipe = native_build.RECIPE_HASH
            (base / "recipes" / (recipe + ".py")).write_bytes(native_build.RECIPE)
            pins = {k: native_build.SOURCES[k]["sha256"] for k in ("gnutls", "libtasn1")}
            row = dict(target="arm64-apple-tvos16.0", recipe=recipe, sdk="sdk", xcode="xcode",
                       commands=["build"], sources=pins.copy())
            verify.check_receipt(base, "tvos/arm64", "gnutls", row, pins)
            for name in pins:
                row["sources"] = pins.copy()
                del row["sources"][name]
                with self.assertRaisesRegex(ValueError, "Unverified sources"):
                    verify.check_receipt(base, "tvos/arm64", "gnutls", row, pins)
                row["sources"][name] = "changed"
                with self.assertRaisesRegex(ValueError, "Unverified sources"):
                    verify.check_receipt(base, "tvos/arm64", "gnutls", row, pins)

    def test_no_partial_or_vendor_fallback(self):
        expected = {"Libdovi": {"sha256": "rebuilt"}}
        good = {"Libdovi": {"archiveSHA256": "rebuilt"}}
        verify.confirm_selected(expected, good)
        for actual in ({}, {"Libdovi": {"archiveSHA256": "original"}}, {**good, "X": good["Libdovi"]}):
            with self.assertRaises(ValueError):
                verify.confirm_selected(expected, actual)

    def test_all_seventeen_recipes(self):
        self.assertEqual(len(set(native_build.COMPONENTS)), 17)
        for dep in native_build.COMPONENTS:
            self.assertIn(dep, native_build.SOURCES)
            self.assertTrue(callable(getattr(native_build.Build, dep)))
            self.assertTrue(verify.EXTRA_SOURCES.get(dep, set()) <= native_build.SOURCES.keys())


if __name__ == "__main__":
    unittest.main()
