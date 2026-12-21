#!/usr/bin/env python3
"""Offline regression controls for the default source-built archive profile."""
import argparse
import copy
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import lgpl
import native_release as release
import testflight
import native_symbols as symbols
import relink_kit


class Checks(unittest.TestCase):
    def test_device_apps_and_top_shelf_require_arm64(self):
        testflight.check_arm64_capability(testflight.plist(testflight.ROOT / "Config/TopShelf.plist"),
                                          "KaterTopShelf")
        testflight.check_arm64_capability({"UIRequiredDeviceCapabilities": {"arm64": True}}, "App")
        for value in (None, [], ["armv7"], {"arm64": False}, "arm64"):
            with self.subTest(value=value), self.assertRaisesRegex(ValueError, "arm64"):
                testflight.check_arm64_capability({"UIRequiredDeviceCapabilities": value}, "App")

    def test_mac_package_is_readable_without_changing_other_platforms(self):
        self.assertEqual(0o666 & ~testflight.packaging_umask("KaterMac"), 0o644)
        for scheme in ("KaterMobile", "KaterTV"):
            self.assertEqual(testflight.packaging_umask(scheme), -1)

    def test_signed_mac_without_team_entitlement_checks_the_certificate(self):
        app = Path("Kater.app")
        key = "com.apple.developer.team-identifier"
        with patch.object(testflight.subprocess, "check_output", return_value="TeamIdentifier=AB12345678\n"), \
                patch.object(testflight.subprocess, "run") as verify:
            self.assertEqual(testflight.signing_team(app, {}, macos=True), "AB12345678")
            verify.assert_called_once_with([
                "codesign", "--verify", "--strict", "--deep",
                '-R=anchor apple generic and certificate leaf[subject.OU] = "AB12345678"', app
            ], check=True)
            for macos, entitlements in ((True, {key: "ZZ12345678"}), (False, {}), (False, {key: "ZZ12345678"})):
                with self.assertRaisesRegex(ValueError, "differs from certificate"):
                    testflight.signing_team(app, entitlements, macos=macos)
            self.assertEqual(testflight.signing_team(app, {key: "AB12345678"}), "AB12345678")
        with patch.object(testflight.subprocess, "check_output", return_value="TeamIdentifier=not set\n"):
            with self.assertRaisesRegex(ValueError, "Missing signing team"):
                testflight.signing_team(app, {key: "AB12345678"}, macos=True)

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
        self.assertEqual(data["schema"], 2)
        self.assertEqual(set(data["symbols"]), set(lgpl.ARCHES))
        for value in data["symbols"].values():
            self.assertRegex(value, r"^[a-f0-9]{64}$")
        modified = copy.deepcopy(data)
        modified["binaries"]["ios"] = "0" * 64
        self.assertNotEqual(release.identity(modified), release.identity(data))

    def test_symbol_bundle_requires_real_lines_for_both_libraries(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            bundle = root / symbols.BUNDLE
            dwarf = bundle / symbols.DWARF
            with self.assertRaisesRegex(ValueError, "Missing Libmpv"):
                symbols.verify(root / "Libmpv", bundle, ["arm64"])
            dwarf.parent.mkdir(parents=True)
            dwarf.write_bytes(b"fixture")
            uid = "UUID: 42EF (arm64)"
            nm = "0000000000001111 T _mpv_create\n0000000000001122 t _avcodec_license"
            line = "Line info: file 'version.c', line 1, column 2, start line 1"
            for responses, arches, error in (
                ([uid, "UUID: 1234 (arm64)"], ["arm64"], "UUID"),
                ([uid, uid], ["arm64", "x86_64"], "UUID"),
                ([uid, uid, nm, ""], ["arm64"], "mpv_create"),
                ([uid, uid, nm, line, "Line info: file 'x', line 0"], ["arm64"], "avcodec_license"),
            ):
                with patch.object(lgpl, "output", side_effect=responses), self.assertRaisesRegex(ValueError, error):
                    symbols.verify(root / "Libmpv", bundle, arches)
            with patch.object(lgpl, "output", side_effect=[uid, uid, nm, line, line]):
                self.assertEqual(symbols.verify(root / "Libmpv", bundle, ["arm64"]), lgpl.sha(dwarf))

    def test_reject_modified_symbol_before_copying(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            dwarf = root / "Symbols/ios" / symbols.BUNDLE / symbols.DWARF
            dwarf.parent.mkdir(parents=True)
            dwarf.write_bytes(b"test")
            with self.assertRaisesRegex(ValueError, "Unreviewed"):
                symbols.attach(root / "App.xcarchive", root, "ios", {"symbols": {"ios": "wrong"}})
            self.assertFalse((root / "App.xcarchive").exists())

    def test_relink_manifest_covers_links_and_contents(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d) / "kit"
            root.mkdir()
            lib = root / "mpv.a"
            lib.write_bytes(b"before")
            link = root / "Current"
            link.symlink_to(lib.name)
            original = relink_kit.inventory(root)
            self.assertEqual(original["Current"], {"link": "mpv.a"})
            lib.write_bytes(b"after")
            self.assertNotEqual(relink_kit.inventory(root), original)
            link.unlink()
            link.symlink_to("..")
            with self.assertRaisesRegex(ValueError, "External symlink"):
                relink_kit.inventory(root)

    def test_mpv_exclusions_apply_to_object_names(self):
        notice = ("The following files are still GPL only (-Dgpl=false disables them):\n\n"
                  "    stream/dvb*    GPL\n    video/vdpau.c    GPL\n\nNone of the cases listed above")
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / "objects.txt"
            path.write_text("__.SYMDEF SORTED\nplayer_client.c.o\n")
            self.assertEqual(relink_kit.mpv_members(path, notice), ["player_client.c.o"])
            with self.assertRaisesRegex(ValueError, "copyright format"):
                relink_kit.mpv_members(path, "New format")
            for entry in ("stream_dvb_tune.c.o", "video_vdpau.c.o"):
                path.write_text(entry + "\n")
                with self.assertRaisesRegex(ValueError, "GPL-only"):
                    relink_kit.mpv_members(path, notice)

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
