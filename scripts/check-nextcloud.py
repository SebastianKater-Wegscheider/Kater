"""Exercise Nextcloud WebDAV, token revocation and both Mac players on loopback."""
import argparse
import hashlib
import http.client
import json
import os
from pathlib import Path
import runpy
import secrets
import shutil
import socket
import ssl
import subprocess
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

# This source is injected only into the disposable copy of the network
# delegate. No test certificate or trust exception enters a Kater target.
TEST_TRUST = """
        let fixture = challenge.protectionSpace
        var reason: CFError?
        if fixture.host == "127.0.0.1", fixture.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           let der = ProcessInfo.processInfo.environment["DAV_TEST_CA"],
           let bytes = Data(base64Encoded: der),
           let anchor = SecCertificateCreateWithData(nil, bytes as CFData),
           let trust = fixture.serverTrust {
            guard SecTrustSetAnchorCertificates(trust, [anchor] as CFArray) == errSecSuccess,
                  SecTrustSetAnchorCertificatesOnly(trust, true) == errSecSuccess,
                  SecTrustEvaluateWithError(trust, &reason) else {
                print("Test server certificate failed", String(describing: reason))
                completionHandler(.cancelAuthenticationChallenge, nil)
                return
            }
            completionHandler(.useCredential, URLCredential(trust: trust))
            return
        }
"""

def prepare(folder):
    path = folder / "Sources/MediaCore/HTTP.swift"
    text = path.read_text()
    marker = "        defer { completionHandler(.performDefaultHandling, nil) }"
    if text.count(marker) != 1:
        raise RuntimeError("Review the test delegate before running the Nextcloud checks")
    forward = """
    func urlSession(
        _ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        urlSession(session, didReceive: challenge, completionHandler: completionHandler)
    }
"""
    name = "private final class RedirectPolicy: NSObject, URLSessionDownloadDelegate {"
    path.write_text(text.replace(marker, TEST_TRUST + marker).replace(name, name + forward))

def build(folder):
    builder = runpy.run_path("scripts/check-viewing.py")["build"]
    return builder(folder, True, probe=Path("scripts/check-nextcloud.swift"), prepare=prepare)


def tls(folder):
    import base64
    def run(*args):
        return subprocess.check_output(["openssl", *args], cwd=folder, stderr=subprocess.PIPE)
    run("req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "1", "-keyout", "ca.key",
        "-out", "ca.crt", "-subj", "/CN=Kater Temporary Test Root", "-addext", "basicConstraints=critical,CA:TRUE")
    run("req", "-newkey", "rsa:2048", "-nodes", "-keyout", "leaf.key", "-out", "leaf.csr", "-subj", "/CN=127.0.0.1")
    (folder / "ext").write_text("subjectAltName=IP:127.0.0.1\nbasicConstraints=CA:FALSE\nextendedKeyUsage=serverAuth\n")
    run("x509", "-req", "-in", "leaf.csr", "-CA", "ca.crt", "-CAkey", "ca.key",
        "-CAcreateserial", "-extfile", "ext", "-out", "leaf.crt", "-days", "1")
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(folder / "leaf.crt", folder / "leaf.key")
    anchor = base64.b64encode(run("x509", "-in", "ca.crt", "-outform", "der")).decode()
    return context, anchor


class Gateway(BaseHTTPRequestHandler):
    """Terminate TLS for the local PHP process and cut one response short."""
    def log_message(self, *args):
        pass

    def do_GET(self):
        if not self.path.startswith("/remote.php/dav/files/davcheck/Media/"):
            self.send_error(404)
            return
        data = self.rfile.read(int(self.headers.get("Content-Length", 0)))
        client = http.client.HTTPConnection("127.0.0.1", self.server.upstream, timeout=60)
        try:
            allowed = ("Authorization", "Content-Type", "Depth", "Range")
            headers = {k: self.headers[k] for k in allowed if k in self.headers}
            client.request(self.command, self.path, data, headers)
            result = client.getresponse()
            self.send_response(result.status)
            for key in ("Content-Type", "Content-Length", "Content-Range", "ETag", "Last-Modified", "Accept-Ranges"):
                if value := result.getheader(key):
                    self.send_header(key, value)
            self.send_header("Connection", "close")
            self.end_headers()
            self.server.statuses.append(result.status)
            flag = self.server.folder / "interrupt"
            if self.command == "GET" and result.status == 200 and flag.is_file():
                flag.unlink()
                self.wfile.write(result.read(524288))
                self.wfile.flush()
                # Wait for the consumer to commit a block. A socket flush alone
                # may leave every byte in transport buffers on a busy host.
                deadline = time.monotonic() + 15
                while not (self.server.folder / "committed").is_file() and time.monotonic() < deadline:
                    time.sleep(0.02)
                return
            shutil.copyfileobj(result, self.wfile, 65536)
        except (BrokenPipeError, ConnectionResetError, ssl.SSLError):
            pass
        finally:
            client.close()

    do_PROPFIND = do_HEAD = do_GET


def install(folder, php, archive):
    root = folder / "nextcloud"
    with archive.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    if digest != "512ba61a58aa033d42c1fe672637c26c3826b78684e18260f1447a55d3d1d5ec":
        raise ValueError("Expected the official Nextcloud 35.0.4 tar.bz2 archive")
    subprocess.run(["tar", "-xjf", archive, "-C", folder], check=True)
    cli = [php, "-n", "-d", "memory_limit=768M"]
    def occ(*args, password=None):
        env = {"PATH": os.environ["PATH"], "CI": "1", "HOME": str(folder), "TMPDIR": str(folder)}
        if password:
            env["NC_PASS"] = password
        return subprocess.check_output([*cli, root / "occ", "--no-interaction", *args],
                                       env=env, cwd=root, text=True, timeout=180)
    occ("maintenance:install", "--database=sqlite", "--disable-admin-user", "--data-dir=" + str(folder / "data"))
    print("Installed", occ("-V").strip(), flush=True)
    password = secrets.token_urlsafe(36)
    occ("user:add", "--password-from-env", "davcheck", password=password)
    def issue(name):
        return occ("user:auth-tokens:add", "--password-from-env", "--name=" + name, "davcheck",
                   password=password).strip().splitlines()[-1]
    access = issue("replace")
    fresh = issue("renewed")
    tokens = json.loads(occ("user:auth-tokens:list", "--output=json", "davcheck"))
    identifier = str(next(t["id"] for t in tokens if t["name"] == "replace"))
    media = folder / "data/davcheck/files/Media"
    many = media / "Many"
    many.mkdir(parents=True)
    for n in range(5000):
        (many / f"record-{n:04}.txt").write_text("fixture\n")
    videos = media / "Café & 夜 #1 + 50%"
    videos.mkdir()
    shutil.copyfile(".local/media/movie.mp4", videos / "Test & 演奏 + 100%.mp4")
    shutil.copyfile(".local/media/episode.mkv", videos / "Episode.mkv")
    occ("files:scan", "--path=/davcheck/files/Media")
    return cli, root, access, fresh, lambda: occ("user:auth-tokens:delete", "davcheck", identifier)


def exercise(folder, binary, php, archive):
    cli, root, access, fresh, revoke = install(folder, php, archive)
    context, anchor = tls(folder)
    with socket.socket() as available:
        available.bind(("127.0.0.1", 0))
        port = available.getsockname()[1]
    # Limit the test backend to the DAV route and the local throwaway user.
    router = folder / "router.php"
    router.write_text("""<?php
if (!str_starts_with($_SERVER['REQUEST_URI'], '/remote.php/dav/files/davcheck/Media/') ||
    !in_array($_SERVER['REQUEST_METHOD'], ['GET', 'HEAD', 'PROPFIND'])) {
    http_response_code(404);
    return true;
}
$_SERVER['HTTPS'] = 'on';
$_SERVER['SCRIPT_NAME'] = '/remote.php';
$_SERVER['SCRIPT_FILENAME'] = __DIR__ . '/nextcloud/remote.php';
$_SERVER['PATH_INFO'] = substr(rawurldecode(parse_url($_SERVER['REQUEST_URI'], PHP_URL_PATH)), 11);
require $_SERVER['SCRIPT_FILENAME'];
""")
    server = subprocess.Popen([*cli, "-S", f"127.0.0.1:{port}", "-t", root, router], cwd=root,
                              env={"PATH": os.environ["PATH"], "CI":"1", "HOME":str(folder), "TMPDIR":str(folder)},
                              stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        with ThreadingHTTPServer(("127.0.0.1", 0), Gateway) as gateway:
            gateway.socket = context.wrap_socket(gateway.socket, server_side=True)
            gateway.folder = folder
            gateway.upstream = port
            gateway.statuses = []
            threading.Thread(target=gateway.serve_forever, daemon=True).start()
            env = dict(os.environ, DAV_TEST_DIRECTORY=str(folder), DAV_TEST_PASSWORD=access,
                       DAV_TEST_REPLACEMENT=fresh, DAV_TEST_CA=anchor,
                       DAV_TEST_ROOT=f"https://127.0.0.1:{gateway.server_port}/remote.php/dav/files/davcheck/Media/")
            time.sleep(0.4)
            if server.poll() is not None:
                raise RuntimeError("Could not start the temporary WebDAV server")
            probe = subprocess.Popen([binary, "-playback.avOnly", "NO"], env=env)
            try:
                deadline = time.monotonic() + 300
                while probe.poll() is None:
                    if time.monotonic() > deadline:
                        raise TimeoutError("Nextcloud checks exceeded five minutes")
                    if (folder / "revoke").is_file():
                        (folder / "revoke").unlink()
                        revoke()
                        (folder / "revoked").touch()
                    time.sleep(0.1)
                if probe.returncode or not {200, 206, 207}.issubset(gateway.statuses) or not {401,403}.intersection(gateway.statuses):
                    raise RuntimeError(f"Nextcloud check failed. HTTP status codes {set(gateway.statuses)}")
            finally:
                if probe.poll() is None:
                    probe.kill()
                    probe.wait()
                gateway.shutdown()
    finally:
        server.terminate()
        server.wait(timeout=10)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--php", type=Path, required=True, help="PHP CLI with SQLite, XML, ZIP, GD and mbstring")
    parser.add_argument("--archive", type=Path, required=True, help="Verified Nextcloud 35.0.4 tar.bz2 file")
    args = parser.parse_args()
    php, archive = args.php.resolve(), args.archive.resolve()
    os.chdir(Path(__file__).resolve().parents[1])
    os.umask(0o077)
    for name in ("movie.mp4", "episode.mkv"):
        if not (Path(".local/media") / name).is_file():
            parser.error("Run scripts/fixtures.sh first")
    with tempfile.TemporaryDirectory(dir=".local") as temp:
        directory = Path(temp).resolve()
        exercise(directory, build(directory), php, archive)
