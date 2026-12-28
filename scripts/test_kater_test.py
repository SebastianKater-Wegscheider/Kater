"""Offline regression checks for personal device installs."""
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import kater_test as kt


class KaterTestChecks(unittest.TestCase):
    def setUp(self):
        self.info = {
            "CFBundleIdentifier": kt.TEST, "CFBundleDisplayName": kt.NAME,
            "CFBundleURLTypes": [{"CFBundleURLSchemes": ["kater-test"]}],
            "CFBundleIcons": {"CFBundlePrimaryIcon": {"CFBundleIconName": "KaterTest"}},
        }
        self.team = "EXAMPLETEAM"
        self.rights = {
            "application-identifier": self.team + "." + kt.TEST,
            "com.apple.developer.team-identifier": self.team,
            "com.apple.developer.icloud-container-environment": "Development",
            "com.apple.developer.icloud-container-identifiers": ["iCloud.cloud.kater.player"],
            "com.apple.developer.icloud-services": ["CloudKit"],
        }

    def test_only_mobile_can_reuse_a_legacy_id(self):
        for platform in kt.TARGETS:
            self.assertEqual(kt.identity(platform, False), kt.TEST)
            expected = kt.LEGACY if platform in ("iphone", "ipad") else kt.TEST
            self.assertEqual(kt.identity(platform, True), expected)
        for bundle in ("cloud.kater.player", "cloud.kater.player.mac", kt.LEGACY):
            with self.assertRaises(ValueError):
                kt.check_identity(self.info, self.rights, "tv", bundle, self.team)

    def test_rejects_mixed_signatures_links_and_entitlements(self):
        kt.check_identity(self.info, self.rights, "iphone", kt.TEST, self.team)
        for change in ({"CFBundleIdentifier": "cloud.kater.player"}, {"CFBundleDisplayName": "Kater"},
                       {"CFBundleURLTypes": [{"CFBundleURLSchemes": ["kater-test", "kater"]}]}):
            with self.assertRaises(ValueError):
                kt.check_identity({**self.info, **change}, self.rights, "iphone", kt.TEST, self.team)
        for change in ({"com.apple.developer.icloud-container-environment": "Production"},
                       {"application-identifier": self.team + ".cloud.kater.player"},
                       {"com.apple.security.application-groups": ["group.cloud.kater.player.topshelf"]}):
            with self.assertRaises(ValueError):
                kt.check_identity(self.info, {**self.rights, **change}, "iphone", kt.TEST, self.team)

    def test_extension_shares_only_the_test_group(self):
        group = "group." + kt.SHELF
        info = dict(self.info, CFBundleIdentifier=kt.SHELF, KaterShelfGroup=group)
        rights = {"application-identifier": self.team + "." + kt.SHELF,
                  "com.apple.developer.team-identifier": self.team,
                  "com.apple.security.application-groups": [group]}
        kt.check_identity(info, rights, "tv", kt.TEST, self.team, extension=True)
        info["KaterShelfGroup"] = "group.cloud.kater.player.topshelf"
        with self.assertRaises(ValueError):
            kt.check_identity(info, rights, "tv", kt.TEST, self.team, extension=True)

    @patch.object(kt, "device")
    def test_ambiguity_stops_before_install(self, device):
        device.return_value = {"devices": [
            {"hardwareProperties": {"deviceType": "iPhone"}, "identifier": value,
             "connectionProperties": {"pairingState": "paired", "transportType": "wired"}}
            for value in ("one", "two")]}
        with self.assertRaises(ValueError):
            kt.select_device("iphone", None)
        self.assertEqual(kt.select_device("iphone", "two"), "two")
        with self.assertRaises(ValueError):
            kt.select_device("ipad", "two")

    @patch.object(kt, "device")
    @patch.object(kt, "applications")
    def test_unknown_installations_are_never_replaced(self, apps, device):
        apps.return_value = {kt.TEST: {"name": kt.NAME, "builtByDeveloper": False}}
        for bundle in ("cloud.kater.player", kt.TEST):
            with self.assertRaises(ValueError):
                kt.install_device("local.app", "phone", bundle, ("1", "2"))
        device.assert_not_called()

    @patch.object(kt, "device")
    @patch.object(kt, "applications")
    def test_system_can_move_test_data_on_upgrade(self, apps, device):
        app = {"name": kt.NAME, "builtByDeveloper": True, "version": "1", "bundleVersion": "1"}
        store = {"cloud.kater.player": {"name": "Kater", "bundleVersion": "1", "url": "original"}}
        updated = dict(app, bundleVersion="2", dataContainerPath="new")
        apps.side_effect = [{**store, kt.TEST: dict(app, dataContainerPath="old")}, {**store, kt.TEST: updated}]
        kt.install_device("local.app", "phone", kt.TEST, ("1", "2"))
        self.assertEqual(device.call_args.args[-1], kt.TEST)

    @patch.object(kt.subprocess, "run")
    def test_staged_settings_are_isolated(self, run):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp)
            for name in ("MPVUI", "SwiftSMB"):
                (path / name).mkdir()
            (path / "PlayerNotices.txt").touch()
            stage = path / "build"
            stage.mkdir()
            kt.prepare(stage, path)
            for name in ("Distribution.plist", "DistributionMobile.plist"):
                self.assertEqual(kt.read(stage / "Config" / name)["CFBundleDisplayName"], kt.NAME)
                self.assertEqual(kt.read(kt.ROOT / "Config" / name)["CFBundleDisplayName"], "Kater")
            self.assertTrue(kt.read(stage / "Config/TestMac.entitlements")["com.apple.security.app-sandbox"])
            self.assertTrue((stage / "Config/TVTest.xcassets").is_dir())
            self.assertTrue((kt.ROOT / "Config/TV.xcassets").is_dir())


if __name__ == "__main__":
    unittest.main()
