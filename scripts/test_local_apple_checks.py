"""Offline tests for the host launcher. No GitHub writes, VM or keys needed."""
from pathlib import Path
import subprocess
import tarfile
import tempfile
import unittest
from unittest.mock import call, patch

import kater_check_app as app
import local_apple_checks as checks
import source_pack

SHA = "a" * 40
BASE = "b" * 40


def pull():
    return dict(state="open", head=dict(repo=dict(full_name=checks.REPO), ref="codex/1-example", sha=SHA),
                base=dict(repo=dict(full_name=checks.REPO), ref="main", sha=BASE))


class DocumentationTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.git("init", "-q", "--template=")
        self.git("config", "user.name", "Example")
        self.git("config", "user.email", "example@example.org")
        self.write("README.md")
        self.write("Sources/Player.swift")
        self.base = self.commit()

    def git(self, *args):
        return checks.git(self.root, *args)

    def write(self, name):
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("Example\n")
        return path

    def commit(self):
        self.git("add", "-A")
        self.git("commit", "-qm", "Example")
        return self.git("rev-parse", "HEAD")

    def test_docs_and_previews_across_commits(self):
        self.assertFalse(checks.documentation_only(self.root, self.base, self.base))
        self.write("docs/images/example.jpg")
        self.write("design/review/TV preview.png")
        self.write("CONTRIBUTING.md")
        self.commit()
        (self.root / "README.md").rename(self.root / "docs/Guide.md")
        self.assertTrue(checks.documentation_only(self.root, self.base, self.commit()))

    def test_rename_from_source_and_mixed_history(self):
        self.write("docs/Guide.md")
        (self.root / "Sources/Player.swift").rename(self.root / "docs/Notes.md")
        self.assertFalse(checks.documentation_only(self.root, self.base, self.commit()))
        self.write("design/README.md")
        self.assertFalse(checks.documentation_only(self.root, self.base, self.commit()))

    def test_non_documentation_changes_require_the_build(self):
        packaged = [name for name in source_pack.PATHS if name.endswith(".md")]
        for name in [*packaged, ".github/workflows/checks.yml", "project.yml", "Package.resolved",
                     "scripts/README.md", "Sources/Icon.png", "Tests/Guide.md", "docs/run.sh",
                     "design/Asset.swift", "docs/.gitattributes", "docs/line\nbreak.md", "Other.md"]:
            with self.subTest(name=name):
                self.write(name)
                sha = self.commit()
                self.assertFalse(checks.documentation_only(self.root, sha + "^", sha))

    def test_executable_and_symlink_are_not_docs(self):
        self.write("docs/Executable.md").chmod(0o755)
        sha = self.commit()
        self.assertFalse(checks.documentation_only(self.root, self.base, sha))
        (self.root / "docs/link.md").symlink_to("../README.md")
        self.assertFalse(checks.documentation_only(self.root, sha, self.commit()))

    def test_gitlink_named_like_a_preview_requires_the_build(self):
        self.git("update-index", "--add", "--cacheinfo", "160000", self.base, "design/preview.png")
        self.git("commit", "-qm", "Gitlink")
        self.assertFalse(checks.documentation_only(self.root, self.base, "HEAD"))

    def test_incomplete_diff_is_rejected(self):
        with patch.object(checks, "git", return_value=b":100644 100644 a b M\0README.md"):
            with self.assertRaisesRegex(RuntimeError, "Incomplete"):
                checks.documentation_only(self.root, BASE, SHA)


class HostTests(unittest.TestCase):
    def test_only_the_expected_reviewed_pr(self):
        checks.validate_pr(pull(), SHA, BASE)
        for key, field, value in [("head", "repo", None), ("head", "repo", {"full_name": "fork/Kater"}),
                                  ("head", "ref", "main"), ("base", "ref", "other"),
                                  ("head", "sha", BASE), ("base", "sha", SHA)]:
            data = pull()
            data[key][field] = value
            with self.subTest(field=field), self.assertRaises(RuntimeError):
                checks.validate_pr(data, SHA, BASE)
        with self.assertRaises(RuntimeError):
            checks.validate_pr(dict(pull(), state="closed"), SHA, BASE)

    def setUp(self):
        def mock(module, name, **kwargs):
            target = patch.object(module, name, **kwargs)
            self.addCleanup(target.stop)
            return target.start()
        self.reporter = mock(app, "Reporter").return_value
        self.reporter.start.side_effect = [10, 11]
        mock(checks, "ROOT", new=Path(checks.__file__).resolve().parent)
        mock(checks, "snapshot", return_value=BASE)
        self.docs = mock(checks, "documentation_only", return_value=False)
        self.lock = mock(checks, "vm_lock")
        self.current = mock(checks, "check_current")
        self.job = mock(checks, "run_job")

    def test_docs_skip_both_jobs_without_reserving_a_vm(self):
        self.docs.return_value = True
        checks.check(Path("input"), 1, SHA, True)
        self.docs.assert_called_once_with(Path("input/source"), BASE, SHA)
        self.lock.assert_not_called()
        self.job.assert_not_called()
        self.assertEqual(self.current.call_count, 4)
        self.assertEqual(self.reporter.finish.call_args_list,
                         [call("swift", 10, "skipped"), call("archives", 11, "skipped")])

    def test_failed_comparison_never_reports_a_skip(self):
        self.docs.side_effect = subprocess.CalledProcessError(1, "git")
        with self.assertRaises(subprocess.CalledProcessError):
            checks.check(Path("input"), 1, SHA, True)
        self.reporter.start.assert_not_called()
        self.reporter.finish.assert_not_called()

    def test_stale_docs_cancel_instead_of_skipping(self):
        self.docs.return_value = True
        self.current.side_effect = [None, RuntimeError("stale")]
        with self.assertRaisesRegex(RuntimeError, "stale"):
            checks.check(Path("input"), 1, SHA, True)
        self.reporter.finish.assert_called_once_with("swift", 10, "cancelled")

    def test_main_always_runs_both_jobs(self):
        checks.check(Path("input"), None, SHA, False)
        self.docs.assert_not_called()
        self.lock.assert_called_once()
        self.assertEqual(self.job.call_count, 2)

    def test_private_by_default(self):
        checks.check(Path("input"), 1, SHA, False)
        self.reporter.start.assert_not_called()
        self.reporter.finish.assert_not_called()
        self.assertEqual(self.job.call_count, 2)

    def test_success_only_after_both_revision_checks_per_job(self):
        checks.check(Path("input"), 1, SHA, True)
        self.assertEqual(self.current.call_count, 4)
        self.assertEqual(self.reporter.finish.call_args_list,
                         [call("swift", 10, "success"), call("archives", 11, "success")])

    def test_stale_after_completion(self):
        self.current.side_effect = [None, RuntimeError("stale")]
        with self.assertRaisesRegex(RuntimeError, "stale"):
            checks.check(Path("input"), 1, SHA, True)
        self.reporter.finish.assert_called_once_with("swift", 10, "cancelled")

    def test_interruption(self):
        self.job.side_effect = KeyboardInterrupt
        with self.assertRaises(KeyboardInterrupt):
            checks.check(Path("input"), 1, SHA, True)
        self.reporter.finish.assert_called_once_with("swift", 10, "cancelled")

    def test_failure_does_not_skip_the_other_job(self):
        self.job.side_effect = [subprocess.TimeoutExpired("guest", 1), subprocess.CalledProcessError(1, "guest")]
        with self.assertRaisesRegex(RuntimeError, "swift, archives"):
            checks.check(Path("input"), 1, SHA, True)
        self.assertEqual(self.reporter.finish.call_args_list,
                         [call("swift", 10, "failure"), call("archives", 11, "failure")])

    def test_publishing_main_is_rejected(self):
        with self.assertRaises(RuntimeError):
            checks.check(Path("input"), None, SHA, True)
        self.reporter.start.assert_not_called()

    def test_disconnect_with_zero_status_is_incomplete(self):
        with tempfile.TemporaryFile() as log, patch.object(subprocess, "run"):
            with self.assertRaisesRegex(RuntimeError, "Incomplete"):
                checks.execute("example", log, "true", 10)

    def test_finished_guest_shell(self):
        # Substitute a local shell only for this fixed test string.
        with tempfile.TemporaryFile(buffering=0) as log, patch.object(
            checks, "tart", side_effect=lambda *args: list(args[-3:])
        ):
            checks.execute("example", log, "set -e\necho ok", 5)
            with self.assertRaises(subprocess.CalledProcessError):
                checks.execute("example", log, "set -e\nfalse", 5)

    def test_archive_payload_includes_presets_and_excludes_private_files(self):
        run = subprocess.run
        with tempfile.TemporaryDirectory() as temp, patch.object(checks, "ROOT", Path(temp)):
            folder = checks.ROOT / "input"
            (folder / "source/.git").mkdir(parents=True)
            (checks.ROOT / "bin").mkdir()
            (checks.ROOT / "bin/xcodegen").touch()
            (checks.ROOT / "app.pem").touch()
            (folder / "source/ignored").touch()
            with self.assertRaisesRegex(RuntimeError, "Missing XcodeGen"):
                checks.bundle(folder, False)
            for name in ["base", "Configs/debug", "Configs/release", "Platforms/iOS",
                         "Platforms/tvOS", "Platforms/macOS"]:
                path = checks.ROOT / f"share/xcodegen/SettingPresets/{name}.yml"
                path.parent.mkdir(parents=True, exist_ok=True)
                path.touch()
            with patch.object(subprocess, "run", side_effect=lambda cmd, **kw:
                              None if cmd[0] == "/usr/bin/hdiutil" else run(cmd, **kw)) as invoke:
                iso = checks.bundle(folder, False)
            self.assertIn(iso, invoke.call_args.args[0])
            with tarfile.open(checks.ROOT / "archives/input.tar") as archive:
                paths = archive.getnames()
                self.assertIn("bin/xcodegen", paths)
                self.assertIn("share/xcodegen/SettingPresets/Platforms/iOS.yml", paths)
                self.assertIn("source/.git", paths)
                self.assertNotIn("source/ignored", paths)
                self.assertNotIn("app.pem", paths)

    def test_offline_route_table(self):
        test = checks.OFFLINE_CHECK.replace("/usr/sbin/netstat -nr", "cat")
        for routes, ok in [("", False), ("Destination Gateway\n127.0.0.1 lo0", True),
                           ("Destination Gateway\ndefault link#1", False),
                           ("Destination Gateway\ndefault fe80::%utun0 UGcIg utun0", True),
                           ("Destination Gateway\ndefault fe80::%utun0 UGc utun0", False),
                           ("Destination Gateway\ndefault fe80::%en0 UGcIg en0", False),
                           ("Destination Gateway\n::/0 link#1", False),
                           ("Destination Gateway\n0.0.0.0/0 link#1", False)]:
            with self.subTest(routes=routes):
                result = subprocess.run(["/bin/bash", "-ec", test], input=routes, text=True,
                                        stdout=subprocess.DEVNULL)
                self.assertEqual(result.returncode == 0, ok)

    def test_cleanup_after_guest_exception(self):
        with patch.object(subprocess, "Popen") as run, patch.object(subprocess, "run") as invoke:
            run.return_value.poll.return_value = None
            invoke.return_value.returncode = 37
            with self.assertRaises(KeyboardInterrupt):
                with checks.guest(None, Path("/example.iso")) as name:
                    raise KeyboardInterrupt
            args = run.call_args.args[0]
            self.assertIn("--net-fd", args)
            self.assertIn("--no-clipboard", args)
            self.assertIn("--no-usb-accessories", args)
            self.assertNotIn("--dir", args)
            self.assertEqual(args[args.index("--disk") + 1], "/example.iso:ro")
            self.assertEqual(invoke.call_args.args[0], checks.tart("delete", name))

    def test_actions_keeps_the_two_linux_checks(self):
        workflows = Path(__file__).resolve().parents[1] / ".github/workflows"
        repository = (workflows / "checks.yml").read_text()
        issue = (workflows / "issue-link.yml").read_text()
        self.assertIn("\n  repository:\n    runs-on: ubuntu-latest", repository)
        self.assertIn("\n  issue:\n    runs-on: ubuntu-latest", issue)
        self.assertIn("python3 scripts/test_local_apple_checks.py", repository)
        for workflow in [repository, issue]:
            self.assertNotIn("\n  swift:", workflow)
            self.assertNotIn("\n  archives:", workflow)
            self.assertNotIn("xcode-27", workflow)
            self.assertNotIn("self-hosted", workflow)

    def test_offline_jobs_keep_all_required_steps_in_order(self):
        self.assertEqual(list(checks.JOBS), ["swift", "archives"])
        self.assertIn("Xcode 27.2", checks.PRELUDE)
        self.assertTrue(checks.PRELUDE.startswith("set -euo pipefail\n"))
        swift, archives = checks.JOBS.values()
        self.assertEqual((swift[0], archives[0]), (35, 45))
        self.assertEqual([line for line in swift[1].splitlines() if not line.startswith("export ")], [
            "swift package resolve --force-resolved-versions",
            "scripts/check-ios15-core.sh",
            "scripts/test.sh --jobs 3",
            "python3 scripts/check-files.py",
            "scripts/build-mac.sh release",
            "codesign --verify --deep --strict .local/Kater.app",
            "git diff --exit-code -- Package.resolved",
        ])
        self.assertEqual(archives[1].splitlines(), [
            "xcodegen --version",
            "python3 scripts/testflight.py --av-only",
            "python3 scripts/internal_beta.py --av-only .local/testflight/20*T*Z",
            "scripts/check-touch.sh",
        ])


class AppTests(unittest.TestCase):
    def setUp(self):
        config = tempfile.TemporaryDirectory()
        self.addCleanup(config.cleanup)
        self.root = Path(config.name)
        (self.root / "app-id").write_text("123")
        self.client = app.Reporter(self.root, checks.REPO, SHA)

    @patch.object(app, "api")
    @patch.object(app, "jwt", return_value="example")
    def test_only_checks_on_one_repository(self, sign, api):
        install = {"repository_selection": "selected", "id": 100, "app_id": 123}
        api.side_effect = [install, {"token": "test"}]
        self.assertEqual(self.client.token(), "test")
        self.assertEqual(api.call_args.args[-1], {"repositories": ["Kater"], "permissions": {"checks": "write"}})
        api.side_effect = [dict(install, repository_selection="all")]
        with self.assertRaises(RuntimeError):
            self.client.token()

    @patch.object(app.Reporter, "token", return_value="example")
    @patch.object(app, "api")
    def test_head_source_and_conclusion_must_match(self, api, token):
        reply = dict(app={"id": 123}, name="swift", head_sha=SHA, id=1, conclusion="success")
        api.return_value = reply
        self.assertEqual(self.client.start("swift"), 1)
        self.assertEqual(api.call_args.args[-1]["head_sha"], SHA)
        self.client.finish("swift", 1, "success")
        for changed in [dict(app={"id": 456}), dict(head_sha=BASE), dict(name="archives"),
                        dict(id=2), dict(conclusion="failure")]:
            api.return_value = dict(reply, **changed)
            with self.subTest(change=changed), self.assertRaises(RuntimeError):
                self.client.finish("swift", 1, "success")

    @patch.object(app.Reporter, "token", return_value="example")
    @patch.object(app, "api")
    def test_skipped_summary_does_not_claim_a_build(self, api, token):
        api.return_value = dict(app={"id": 123}, name="swift", head_sha=SHA, id=1, conclusion="skipped")
        self.client.finish("swift", 1, "skipped")
        body = api.call_args.args[-1]
        self.assertEqual(body["conclusion"], "skipped")
        self.assertIn("No Apple build ran", body["output"]["summary"])

    def test_reject_shared_key(self):
        key = self.root / "example"
        key.touch(mode=0o600)
        key.chmod(0o644)
        with self.assertRaises(RuntimeError):
            app.jwt(key, 123)


if __name__ == "__main__":
    unittest.main()
