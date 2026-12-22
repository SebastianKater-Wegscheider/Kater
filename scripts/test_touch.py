"""Offline checks for the separate iOS 15 development build."""
from contextlib import redirect_stdout
import io
from pathlib import Path
import runpy
import sys
import tempfile
import unittest
from unittest.mock import patch

import lgpl
import native_build
import rebuild_support
import touch_hybrid
import touch_native


class TouchBuildTests(unittest.TestCase):
    def test_group_failure_preserves_current_device_targets(self):
        before = native_build.TARGETS, rebuild_support.TARGETS
        with tempfile.TemporaryDirectory() as work:
            args = ["touch_native", "media", str(Path(work) / "out"), work]
            with patch.object(sys, "argv", args), \
                 patch.object(touch_native, "build_component", side_effect=ValueError("test failure")), \
                 patch.object(touch_native.os, "umask"):
                with self.assertRaisesRegex(ValueError, "test failure"):
                    touch_native.main()
                with self.assertRaises(FileExistsError):
                    touch_native.main()
        self.assertIs(native_build.TARGETS, before[0])
        self.assertIs(rebuild_support.TARGETS, before[1])
        self.assertEqual(native_build.TARGETS["ios"][2], "16.0")

    def test_require_exact_recipe_inputs_and_outputs(self):
        sources = {key: native_build.SOURCES[key]["sha256"] for key in ("gnutls", "libtasn1")}
        record = dict(target="arm64-apple-ios15.0", recipe=native_build.RECIPE_HASH, sources=sources,
                      touchRecipe=lgpl.sha(Path(touch_native.__file__)),
                      supportRecipe=lgpl.sha(Path(rebuild_support.__file__)), archives={"gnutls": "digest"})
        touch_hybrid.check_record("gnutls", record)
        for changes in (dict(target="arm64-apple-ios16.0"), dict(recipe="old"), dict(touchRecipe="old"),
                        dict(supportRecipe="old"), dict(sources={"gnutls": sources["gnutls"]}),
                        dict(sources={**sources, "libtasn1": "changed"}), dict(archives={}),
                        dict(archives={"../gnutls": "digest"})):
            with self.subTest(fields=changes), self.assertRaises(ValueError):
                touch_hybrid.check_record("gnutls", {**record, **changes})

    def test_every_archive_member_must_support_ios15_devices(self):
        inspect = runpy.run_path(str(Path(__file__).with_name("check-touch-binaries.py")))["inspect_inputs"]
        modern = "cmd LC_BUILD_VERSION\n cmdsize 24\n platform 2\n minos 15.0\n"
        legacy = "cmd LC_VERSION_MIN_IPHONEOS\n cmdsize 16\n version 10.0\n"
        with tempfile.TemporaryDirectory() as work, redirect_stdout(io.StringIO()):
            archive = Path(work) / "test.a"
            archive.touch()

            def check(commands, arch="arm64"):
                def read(tool, *_):
                    return {"ar": "one.o\ntwo.o", "lipo": arch, "otool": commands}[tool]
                with patch.dict(inspect.__globals__, output=read):
                    inspect(archive.parent)

            check(legacy + modern)
            for invalid in (modern, modern + modern.replace("15.0", "16.0"),
                            legacy + modern.replace("platform 2", "platform 7")):
                with self.assertRaises(SystemExit):
                    check(invalid)
            with self.assertRaises(SystemExit):
                check(legacy + modern, "x86_64")


if __name__ == "__main__":
    unittest.main()
