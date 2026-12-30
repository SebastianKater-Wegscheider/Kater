"""Host-only GitHub App client for Kater's manual Apple checks."""
import base64
import json
import os
import subprocess
import time
import urllib.request


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


def api(path, token, method="GET", body=None):
    data = json.dumps(body).encode() if body is not None else None
    headers = {"Accept": "application/vnd.github+json", "Content-Type": "application/json",
               "User-Agent": "Kater-local-checks", "Authorization": "Bearer " + token}
    request = urllib.request.Request("https://api.github.com" + path, data=data,
                                     headers=headers, method=method)
    with urllib.request.build_opener(NoRedirect).open(request, timeout=30) as reply:
        return json.load(reply)


def encode(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=")


def jwt(key, app_id):
    info = key.lstat()
    if not key.is_file() or key.is_symlink() or info.st_uid != os.getuid() or info.st_mode & 0o077:
        raise RuntimeError("The GitHub App key must be a private user-owned file")
    now = int(time.time())
    header = encode(b'{"alg":"RS256","typ":"JWT"}')
    claims = encode(json.dumps({"iat": now - 60, "exp": now + 300, "iss": app_id}).encode())
    message = header + b"." + claims
    signature = subprocess.check_output(["/usr/bin/openssl", "dgst", "-sha256", "-sign", key],
                                        input=message, timeout=10)
    return (message + b"." + encode(signature)).decode("ascii")


class Reporter:
    def __init__(self, root, repo, sha):
        self.repo = repo
        self.sha = sha
        self.root = root
        self.app_id = int((root / "app-id").read_text().strip())
        self.path = f"/repos/{repo}/check-runs"

    def token(self):
        # Mint only at report time. A long build can outlive an installation token.
        auth = jwt(self.root / "app.pem", self.app_id)
        install = api(f"/repos/{self.repo}/installation", auth)
        if install["repository_selection"] != "selected" or install["app_id"] != self.app_id:
            raise RuntimeError("Expected the dedicated Kater installation with selected repositories")
        grant = api(f"/app/installations/{install['id']}/access_tokens", auth, "POST",
                    {"repositories": [self.repo.split("/")[1]], "permissions": {"checks": "write"}})
        return grant["token"]

    def verify(self, reply, name):
        if (reply["head_sha"] != self.sha or reply["name"] != name
                or reply["app"]["id"] != self.app_id):
            raise RuntimeError("Unexpected GitHub check identity")
        return reply["id"]

    def start(self, name):
        reply = api(self.path, self.token(), "POST",
                    {"name": name, "head_sha": self.sha, "status": "in_progress"})
        return self.verify(reply, name)

    def finish(self, name, run_id, result):
        summaries = {
            "skipped": "Documentation-only change verified against current main. No Apple build ran.",
            "success": "The offline Xcode 27.2 check passed at the reviewed revision.",
            "failure": "The local check failed. The maintainer has private diagnostics.",
            "cancelled": "The check was interrupted or the reviewed revision changed. Run again.",
        }
        reply = api(f"{self.path}/{run_id}", self.token(), "PATCH", {
            "status": "completed", "conclusion": result,
            "output": {"title": f"Kater · {name}", "summary": summaries[result]},
        })
        if self.verify(reply, name) != run_id or reply["conclusion"] != result:
            raise RuntimeError("GitHub did not confirm the intended result")
