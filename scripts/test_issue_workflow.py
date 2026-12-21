"""Exercise issue updates without any GitHub access."""
import os
import unittest
from unittest.mock import patch

import issue_workflow as workflow

SHA = "a" * 40
REPO = "example/Kater"
ISSUE = {"number": 7, "state": "closed", "state_reason": "completed"}


@patch.dict(os.environ, GITHUB_REPOSITORY=REPO)
class IssueWorkflowTests(unittest.TestCase):
    def setUp(self):
        mock = patch.object(workflow, "api")
        self.api = mock.start()
        self.addCleanup(mock.stop)

    def test_links(self):
        body = "Refs #4\r\nFixes #7.\r\nCloses #7\r\n<!--\nRefs #3\n-->\n~~~md\nRefs #5\n~~~\n```\nFixes #6"
        self.assertEqual(workflow.links(body), {("refs", 4), ("fixes", 7), ("closes", 7)})

    def test_require_real_local_issue(self):
        for body in (None, "Discuss #7", "Refs owner/repo#7", "<!-- Closes #7 -->", "`Closes #7`"):
            with self.assertRaises(SystemExit):
                workflow.check({"body": body})
        self.api.assert_not_called()
        self.api.return_value = dict(ISSUE, pull_request={})
        with self.assertRaises(SystemExit):
            workflow.check({"body": "Closes #7"})
        self.api.return_value = ISSUE
        workflow.check({"body": "Refs #7"})

    def test_merge_and_retry(self):
        pr = {"number": 10, "merged_at": "today", "merge_commit_sha": SHA,
              "base": {"ref": "main", "repo": {"full_name": REPO}},
              "labels": [], "body": "Closes #7\nRefs #8"}
        self.api.side_effect = [[pr], ISSUE, [], {}, {}]
        workflow.merged(SHA)
        self.assertEqual([c.args[0] for c in self.api.call_args_list if c.kwargs.get("method") == "POST"],
                         ["issues/7/labels", "issues/7/comments"])
        comment = {"body": self.api.call_args.kwargs["data"]["body"], "user": {"login": workflow.BOT}}
        self.api.side_effect = [[pr], ISSUE, [comment]]
        workflow.merged(SHA)
        self.api.side_effect = [[pr], dict(ISSUE, state="open")]
        workflow.merged(SHA)
        self.api.side_effect = [[dict(pr, labels=[{"name": "skip-changelog"}])], ISSUE, [], {}]
        workflow.merged(SHA)
        self.assertEqual(self.api.call_args.args[0], "issues/7/comments")
        self.assertNotIn("App Store", self.api.call_args.kwargs["data"]["body"])

    def test_build_and_draft_never_announce_shipping(self):
        workflow.released("v0.1.0-build.44")
        self.api.assert_not_called()
        for draft in (True, False):
            self.api.side_effect = [{"draft": draft, "prerelease": not draft}]
            workflow.released("v0.1.0")

    def test_release_requires_a_trusted_marker_and_included_commit(self):
        release = {"draft": False, "prerelease": False, "html_url": "https://example.org/release"}
        marker = {"user": {"login": workflow.BOT}, "body": f"<!-- kater-merged {SHA} -->"}
        self.api.side_effect = [release, [ISSUE], [dict(marker, user={"login": "someone"})]]
        workflow.released("v0.1.0")
        for status in ("behind", "diverged"):
            self.api.side_effect = [release, [ISSUE], [marker], {"status": status}]
            workflow.released("v0.1.0")
        for status in ("ahead", "identical"):
            self.api.side_effect = [release, [ISSUE], [marker], {"status": status}, {}, []]
            workflow.released("v0.1.0")
            self.assertIn("v0.1.0", self.api.call_args_list[-2].kwargs["data"]["body"])
            self.assertEqual(self.api.call_args.kwargs["method"], "DELETE")
        sent = dict(marker, body="<!-- kater-released v0.1.0 -->")
        self.api.side_effect = [release, [ISSUE], [marker, sent], {"status": "ahead"}, []]
        workflow.released("v0.1.0")
        self.assertEqual(self.api.call_args.kwargs["method"], "DELETE")


if __name__ == "__main__":
    unittest.main()
