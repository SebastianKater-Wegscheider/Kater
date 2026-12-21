"""Check local issue links and report merges and stable releases. Uses gh on Actions."""
import json
import os
import re
import subprocess
import sys
from pathlib import Path

LINK = re.compile(r"(?im)^[ \t]*(closes|fixes|resolves|refs)[ \t]+#([1-9][0-9]*)[ \t]*[.]?[ \t]*$")
PENDING = "awaiting-release"
BOT = "github-actions[bot]"
STABLE = re.compile(r"v[0-9]+\.[0-9]+\.[0-9]+")


def links(body):
    """Only explicit standalone lines count. Ignore examples in comments or code fences."""
    text = re.sub(r"<!--.*?(?:-->|\Z)", "", body or "", flags=re.S)
    result = set()
    fence = None
    for line in text.splitlines():
        if fence:
            if line.strip().startswith(fence) and not line.strip().strip(fence[0]):
                fence = None
            continue
        opening = re.match(r"^\s*(`{3,}|~{3,})", line)
        if opening:
            fence = opening[1]
        elif match := LINK.fullmatch(line):
            result.add((match[1].lower(), int(match[2])))
    return result


def api(path, *, pages=False, method="GET", data=None):
    cmd = ["gh", "api", "--method", method, f"repos/{os.environ['GITHUB_REPOSITORY']}/{path}"]
    if pages:
        cmd += ["--paginate", "--slurp"]
    if data is not None:
        cmd += ["--input", "-"]
    result = subprocess.run(cmd, check=True, text=True, stdout=subprocess.PIPE,
                            input=json.dumps(data) if data is not None else None)
    value = json.loads(result.stdout or "null")
    return [entry for page in value for entry in page] if pages else value


def check(pr):
    refs = links(pr["body"])
    if not refs:
        raise SystemExit("Put Closes #123 or Refs #123 on its own line in the PR body. Use the actual Kater issue number.")
    for number in sorted({n for _, n in refs}):
        issue = api(f"issues/{number}")
        if "pull_request" in issue or issue["number"] != number:
            raise SystemExit(f"#{number} must refer to an issue in this repository.")
        print(f"Verified issue #{number}")


def comments(number):
    return [c["body"] for c in api(f"issues/{number}/comments?per_page=100", pages=True)
            if c["user"]["login"] == BOT]


def post(number, body):
    api(f"issues/{number}/comments", method="POST", data={"body": body})
    print(f"Updated #{number}")


def merged(sha):
    """Only process reviewed changes already on main. Never run on an unmerged PR."""
    for pr in api(f"commits/{sha}/pulls"):
        if (pr["base"]["ref"] != "main" or pr["base"]["repo"]["full_name"] != os.environ["GITHUB_REPOSITORY"]
                or not pr["merged_at"] or pr["merge_commit_sha"] != sha):
            continue
        internal = any(label["name"] == "skip-changelog" for label in pr["labels"])
        for number in sorted({n for action, n in links(pr["body"]) if action != "refs"}):
            issue = api(f"issues/{number}")
            if "pull_request" in issue or issue["state"] != "closed" or issue.get("state_reason") != "completed":
                continue
            marker = f"<!-- kater-merged {sha} -->"
            if any(marker in c for c in comments(number)):
                continue
            body = f"Implemented in #{pr['number']} and merged into main ({sha[:8]})."
            if not internal:
                api(f"issues/{number}/labels", method="POST", data={"labels": [PENDING]})
                body += " This change may still be missing from the App Store build. We’ll link the stable release here."
            post(number, body + "\n\n" + marker)


def released(tag):
    if not STABLE.fullmatch(tag):
        print("Skipping a build or pre-release tag.")
        return
    release = api(f"releases/tags/{tag}")
    if release["draft"] or release["prerelease"]:
        return
    pending = api(f"issues?state=closed&labels={PENDING}&per_page=100", pages=True)
    for issue in pending:
        if "pull_request" in issue or issue.get("state_reason") != "completed":
            continue
        number = issue["number"]
        history = comments(number)
        commits = re.findall(r"<!-- kater-merged ([0-9a-f]{40}) -->", "\n".join(history))
        if not commits:
            continue
        comparison = api(f"compare/{commits[-1]}...{tag}?per_page=1")
        if comparison["status"] not in ("ahead", "identical"):
            continue
        marker = f"<!-- kater-released {tag} -->"
        if not any(marker in c for c in history):
            post(number, f"The fix or feature is included in [Kater {tag}]({release['html_url']}). "
                         f"See the release notes for availability by platform.\n\n{marker}")
        api(f"issues/{number}/labels/{PENDING}", method="DELETE")


def main():
    event = json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text())
    kind = os.environ["GITHUB_EVENT_NAME"]
    if kind == "pull_request":
        check(event["pull_request"])
    elif kind == "push":
        merged(event["after"])
    elif kind == "release":
        released(event["release"]["tag_name"])
    elif kind == "workflow_dispatch":
        released(event["inputs"]["tag"])
    else:
        sys.exit("Unexpected issue workflow event")


if __name__ == "__main__":
    main()
