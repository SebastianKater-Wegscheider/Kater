"""Offline checks for the separate iOS 15 development build."""
from contextlib import redirect_stdout
import io
import json
import plistlib
from pathlib import Path
import runpy
import shutil
import sys
import tempfile
import unittest
from unittest.mock import patch

import lgpl
import mobile
import native_build
import native_rust
import rebuild_support
import touch_hybrid
import touch_native
import touch_player


class TouchBuildTests(unittest.TestCase):
    def test_only_modern_runtime_embeds_shortcuts(self):
        shortcut = {"path": "Config/AppShortcuts.xcstrings", "buildPhase": "resources"}
        common = [{"path": "Config/PrivacyInfo.xcprivacy"}, "Config/Kater.icon"]
        for value in (shortcut, shortcut["path"]):
            with self.subTest(value=value):
                launcher, modern = mobile.runtime_resources([common[0], value, common[1]])
                self.assertEqual(launcher, common)
                self.assertEqual(modern, [value])
        self.assertEqual(mobile.runtime_resources(common), (common, []))

    def test_mobile_loader_isolation(self):
        inspect = runpy.run_path(str(Path(__file__).with_name("check-touch-binaries.py")))["inspect"]
        with tempfile.TemporaryDirectory() as tmp, redirect_stdout(io.StringIO()):
            app = Path(tmp) / "Kater.app"
            app.mkdir()
            (app / "Info.plist").write_bytes(plistlib.dumps(dict(
                CFBundleExecutable="Kater", MinimumOSVersion="15.0", UIDeviceFamily=[1, 2])))
            versions = {"Kater": "15.0", "KaterCompact": "15.0", "KaterModern": "26.0"}
            for name in ("KaterCompact", "KaterModern"):
                folder = app / "Frameworks" / (name + ".framework")
                folder.mkdir(parents=True)
                (folder / "Info.plist").write_bytes(plistlib.dumps(dict(
                    CFBundleExecutable=name, MinimumOSVersion=versions[name])))

            dependencies = {}

            def read(tool, *args):
                if tool == "lipo":
                    return "arm64"
                name = args[-1].name
                return ("cmd LC_BUILD_VERSION\n cmdsize 32\n platform 2\n minos " + versions[name]
                        + dependencies.get(name, ""))

            with patch.dict(inspect.__globals__, output=read):
                inspect(app, "av", mobile=True)
                with self.assertRaises(SystemExit):
                    inspect(app, "av")
                for name in ("Kater", "KaterCompact"):
                    dependencies[name] = "\ncmd LC_LOAD_DYLIB\n cmdsize 64\n name @rpath/KaterModern.framework/KaterModern"
                    with self.assertRaisesRegex(SystemExit, "before OS selection"):
                        inspect(app, "av", mobile=True)
                    dependencies.clear()
                versions["KaterCompact"] = "16.0"
                with self.assertRaisesRegex(SystemExit, "deployment target"):
                    inspect(app, "av", mobile=True)

    def test_remapped_dovi_still_requires_pinned_output_and_receipt(self):
        with tempfile.TemporaryDirectory() as work:
            base = Path(work)
            archive = base / "replace/ios/arm64/Libdovi.a"
            archive.parent.mkdir(parents=True)
            archive.write_bytes(b"fixture")
            digest = lgpl.sha(archive)
            metadata = base / "records/ios/arm64/libdovi.json"
            metadata.parent.mkdir(parents=True)
            record = dict(recipe=native_build.RECIPE_HASH, nativeRustSHA256=lgpl.sha(Path(native_rust.__file__)),
                          sources={"libdovi": native_build.SOURCES["libdovi"]["sha256"]},
                          archives={"Libdovi": digest}, cargoLock="wrong")
            metadata.write_text(json.dumps(record))
            with self.assertRaisesRegex(ValueError, "Unexpected digest"):
                touch_hybrid.checked_dovi(base)
            with patch.object(touch_hybrid, "DOVI", digest):
                self.assertEqual(touch_hybrid.checked_dovi(base), archive)
            with patch.object(touch_hybrid, "REMAPPED_DOVI", digest):
                with self.assertRaisesRegex(ValueError, "Unexpected Rust build inputs"):
                    touch_hybrid.checked_dovi(base)
                for key in ("recipe", "nativeRustSHA256", "sources", "archives"):
                    metadata.write_text(json.dumps({**record, key: "changed"}))
                    with self.subTest(key=key), self.assertRaisesRegex(ValueError, "Unexpected libdovi build record"):
                        touch_hybrid.checked_dovi(base)
                metadata.write_text(json.dumps(record))
                with patch.object(native_rust, "check_record") as check:
                    self.assertEqual(touch_hybrid.checked_dovi(base), archive)
                    check.assert_called_once_with(record, base)

    def test_picture_in_picture_shutdown_uses_the_compact_clock(self):
        source = Path(__file__).resolve().parents[1] / "Sources/MPVPlayback"
        with tempfile.TemporaryDirectory() as work:
            player = Path(work) / "Sources/MPVPlayback"
            shutil.copytree(source, player)
            touch_player.apply_patch(Path(work), "touch-session.patch")
            session = (player / "MPVSession.swift").read_text()
        shutdown = session.split("func waitForClose()", 1)[1].split("func stop()", 1)[0]
        self.assertIn("MediaCore.ContinuousClock.now + .seconds(3)", shutdown)
        self.assertIn("MediaCore.ContinuousClock.now < deadline", shutdown)
        self.assertIn("Task.sleep(for: MediaCore.Duration.milliseconds(50))", shutdown)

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

    def test_live_session_patch_applies_to_current_player(self):
        source = Path(__file__).resolve().parents[1] / "Sources/MPVPlayback"
        with tempfile.TemporaryDirectory() as work:
            player = Path(work) / "Sources/MPVPlayback"
            shutil.copytree(source, player)
            touch_player.apply_patch(Path(work), "touch-session.patch")
            live = (player / "LiveInput.swift").read_text()
            session = (player / "MPVSession.swift").read_text()
        self.assertNotIn("import Synchronization", live)
        self.assertNotIn("Mutex", live)
        self.assertIn("StreamLock(TransportStart())", live)
        self.assertIn("MediaCore.ContinuousClock.now + .seconds(12)", session)
        self.assertIn("input.independentStart", session)


if __name__ == "__main__":
    unittest.main()
