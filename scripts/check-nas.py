"""Check disposable SMB and NFS shares over loopback. Never use a real media directory."""
import argparse
import os
from pathlib import Path
import runpy
import network_media
import socket
import subprocess
import tempfile
import time


def exercise(mode, root, binary, server):
    print("Checking", mode, flush=True)
    signals = root / mode
    signals.mkdir()
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    command = [server]
    if mode == "nfs":
        command += [root / "media", str(port)]
    else:
        command += ["--advertise=false", "-s", "Media", "-m", root / "media", "-l", f"127.0.0.1:{port}"]
        if mode == "guest":
            command += ["--guest"]

    def start():
        process = subprocess.Popen(command, cwd=root, env={**os.environ, "HOME": str(root)},
                                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        time.sleep(0.6)
        if process.poll() is not None:
            raise RuntimeError("The test server did not start")
        return process

    def stop(process):
        if process and process.poll() is None:
            process.kill()
            process.wait()

    process = start()
    probe = None
    try:
        probe = subprocess.Popen([binary, mode, str(port), signals])
        end = time.monotonic() + 210
        while probe.poll() is None:
            if time.monotonic() > end:
                raise TimeoutError(mode)
            if (signals / "stop").exists() and not (signals / "stop.done").exists():
                stop(process)
                (signals / "stop.done").touch()
            if (signals / "restart").exists() and not (signals / "restart.done").exists():
                process = start()
                (signals / "restart.done").touch()
            time.sleep(.1)
        if probe.returncode:
            raise RuntimeError(f"{mode} check failed")
    finally:
        stop(probe)
        stop(process)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--smb-server", type=Path, help="Local macos-fuse-t/go-smb2 test executable")
    parser.add_argument("--probe", type=Path, help="Reuse a previously built CheckViewing probe")
    parser.add_argument("--mode", choices=["guest", "smb", "nfs"], action="append")
    args = parser.parse_args()
    modes = args.mode or ["guest", "smb", "nfs"]
    if any(mode != "nfs" for mode in modes) and not args.smb_server:
        parser.error("--smb-server is required for SMB checks")
    with tempfile.TemporaryDirectory(dir=".local") as directory:
        root = Path(directory).resolve()
        media = root / "media"
        network_media.seed(media)
        (media / ".kater-fixture").touch()
        (media / "Restricted.txt").write_text("restricted")
        nfs = root / "nfs-server"
        if "nfs" in modes:
            subprocess.run(["go", "build", "-mod=readonly", "-o", nfs, "."], cwd="scripts/nfs-fixture", check=True)
        if args.probe:
            binary = args.probe.resolve()
        else:
            folder = root / "build"
            folder.mkdir()
            binary = runpy.run_path("scripts/check-viewing.py")["build"](
                folder, True, probe=Path("scripts/check-nas.swift"), prepare=lambda _: None, network_shares=True)
        for mode in modes:
            exercise(mode, root, binary, nfs if mode == "nfs" else args.smb_server.resolve())


if __name__ == "__main__":
    main()
