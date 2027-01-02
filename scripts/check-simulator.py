"""Build and run Kater UI tests on one isolated, disposable Apple simulator."""
import argparse
from contextlib import contextmanager, nullcontext
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
import re
from pathlib import Path
import shutil
from statistics import median
import subprocess
import tempfile
import threading
import time
from urllib.request import urlopen
import uuid

from direct_play import direct_play_fixture
from simulators import destination, output, sim
from xtream_fixture import xtream_fixture


def logrun(log, *args, timeout=600, env=None):
    with open(log, "w") as stream:
        result = subprocess.run(args, stdout=stream, stderr=subprocess.STDOUT, timeout=timeout, env=env)
    if result.returncode:
        raise SystemExit(f"Command failed with exit {result.returncode}. See {log}")


@contextmanager
def rejected_account():
    """Keep the first renewal pending for Cancel, then reject the retry."""
    attempts = []

    class Rejected(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def do_POST(self):
            data = self.rfile.read(int(self.headers.get("Content-Length", 0)))
            if self.path != "/emby/Users/AuthenticateByName" or json.loads(data).get("Username") != "Robin":
                self.send_error(400)
                return
            attempts.append(True)
            if len(attempts) == 1:
                time.sleep(8)
            self.send_response(401)
            self.end_headers()

    with ThreadingHTTPServer(("127.0.0.1", 0), Rejected) as server:
        thread = threading.Thread(target=server.serve_forever)
        thread.start()
        try:
            yield dict(os.environ, TEST_RUNNER_KATER_RENEW_PORT=str(server.server_port))
            if len(attempts) != 2:
                raise SystemExit("Expected cancellation and a retry for the same Emby account.")
        finally:
            server.shutdown()
            thread.join()


def provider():
    with urlopen("http://127.0.0.1:18791/stats", timeout=4) as response:
        return json.load(response)


def playback(device, cache, folder, role, measure, continuity):
    pictures = folder / "pictures"
    pictures.mkdir()
    args = ["--local-fixtures", "--playback-check", "--muted"]
    if role == "origin":
        args.append("--origin")
    before = provider()
    if before["active"]:
        raise SystemExit("Wait for the local test provider to be idle.")
    if measure:
        args.append("--measure-starts")
    if continuity:
        args.append("--continuity")
    launched = time.monotonic()
    sim("launch", device, "cloud.kater.player", *args)
    step = cache / "local-fixture-step"
    stages = {"home", "episode", "first", "second", "hls", "expired", "withoutGuide", "restored"}
    if measure:
        stages.update("direct" + str(i) for i in range(6))
        stages.update("switch" + str(i) for i in range(2, 11))
    if continuity:
        stages.add("picture")
        if not measure:
            stages.add("previous")
        stages.update(mode + state for mode in ("playing", "paused") for state in ("Leave", "Entered", "Returned"))
    timings = {}
    deadline = time.monotonic() + 180
    seen = set()
    while time.monotonic() < deadline:
        time.sleep(0.25)
        if not step.exists():
            continue
        row = step.read_text().split()
        if not row or row[0] in seen:
            continue
        name = row[0]
        if name == "passed" and stages == seen:
            after = provider()
            expected = 11 if measure else (3 if continuity else 2)
            if (after["active"] or after["peak"] != 1 or after["busy"] != before["busy"]
                    or after["opens"] - before["opens"] != expected):
                raise SystemExit("Unexpected provider activity. Check the synthetic stream counters.")
            print(expected, "TS requests, peak one, no rejections, all closed", flush=True)
            if continuity:
                subprocess.run(["xcrun", "swift", "scripts/check-picture.swift",
                                pictures / "pausedReturned.png", pictures / "picture.png"], check=True)
                print("Verified the colour bars after both returns", flush=True)
            if measure:
                for kind, keys in [("direct", ["direct" + str(i) for i in range(1, 6)]),
                                   ("switch", ["second"] + ["switch" + str(i) for i in range(2, 11)])]:
                    times = [timings[k] for k in keys]
                    print(kind, "warm median", round(median(times), 3), "maximum", round(max(times), 3), flush=True)
            return
        if name not in stages:
            sim("io", device, "screenshot", pictures / "failure.png")
            raise SystemExit("Failed after " + ", ".join(sorted(seen)) + ": " + name)
        seen.add(name)
        if name == "home":
            print("Launch to fixture Home signal", round(time.monotonic() - launched, 3), "seconds", flush=True)
        if name.endswith("Leave"):
            sim("launch", device, "com.apple.Preferences")
            continue
        if name.endswith("Entered"):
            if name == "playingEntered":
                print("Live clock after five background seconds", round(float(row[1]), 3), flush=True)
            else:
                time.sleep(6)
            sim("launch", device, "cloud.kater.player")
            continue
        if name.endswith("Returned"):
            print(name, "media time change (seconds)", round(float(row[1]), 3), flush=True)
        elif name == "episode":
            print("Episode position", row[1], flush=True)
        elif name not in {"home", "expired", "restored", "picture"}:
            timings[name] = float(row[1])
            (folder / "starts.json").write_text(json.dumps(timings, indent=2) + "\n")
            print("Selection to ready (seconds)", name, round(timings[name], 3), flush=True)
        if not name.startswith(("direct", "switch")) or name in {"direct0", "switch10"}:
            sim("io", device, "screenshot", pictures / (name + ".png"))
        (cache / "local-fixture-ack").write_text(name)
        deadline = time.monotonic() + 110
    sim("io", device, "screenshot", pictures / "timeout.png")
    raise SystemExit("Timed out after " + ", ".join(sorted(seen)))


def collect_frames(frames, folder):
    samples = frames.with_name("local-fixture-buffer")
    if samples.is_file():
        rows = [line for line in samples.read_text().splitlines()
                if re.fullmatch(r"[a-zA-Z0-9]+ [0-9]+ -?[0-9]+ [0-9]+ (true|false) [0-9.]+ [0-9.]+", line)]
        (folder / "buffer.txt").write_text("\n".join(rows) + "\n")
    if not frames.is_file():
        return
    rows = [line for line in frames.read_text().splitlines()
            if re.fullmatch(r"(DirectPlay|DirectStream|Transcode|Live) [0-9]+ [0-9.]+", line)]
    (folder / "frames.txt").write_text("\n".join(rows) + "\n")


def build_previous(folder, scheme, platform, sdk):
    """Build the last checked-in candidate in isolation, using no real account."""
    source = folder / "previous"
    source.mkdir()
    archive = source / "previous.tar"
    # Build 35 source tree. Tree IDs survive changes to commit author information.
    previous_tree = "ca5de525b1badc6deb05a4781fc26eddfafcc343"
    subprocess.run(["git", "archive", "-o", archive, previous_tree,
                    "Config", "Sources", "Tests", "project.yml", "testflight.yml"], check=True)
    subprocess.run(["tar", "-xf", archive, "-C", source], check=True)
    archive.unlink()
    logrun(folder / "previous-generate.log", "xcodegen", "generate", "--spec", source / "testflight.yml")
    derived = folder / "previous-derived"
    logrun(folder / "previous-build.log", "xcodebuild", "-project", source / "KaterTestFlight.xcodeproj",
           "-scheme", scheme, "-configuration", "Debug", "-destination", f"generic/platform={platform} Simulator",
           "-derivedDataPath", derived, "-jobs", "2", "ARCHS=arm64", "build")
    return derived / f"Build/Products/Debug-{sdk}/Kater.app"


def first_launch(device, bundle, password):
    sim("install", device, bundle)
    container = Path(sim("get_app_container", device, "cloud.kater.player", "data"))
    cache = container / "Library/Caches"
    cache.mkdir(exist_ok=True, parents=True)
    marker = cache / "local-fixture-password"
    with marker.open("xb") as dest, password.open("rb") as source:
        os.fchmod(dest.fileno(), 0o600)
        shutil.copyfileobj(source, dest)
    begin = time.monotonic()
    sim("launch", device, "cloud.kater.player", "--local-fixtures", "--playback-check", "--muted")
    step = cache / "local-fixture-step"
    while not step.exists() and time.monotonic() - begin < 90:
        time.sleep(0.25)
    if not step.exists() or not step.read_text().startswith("home "):
        raise SystemExit("Previous build did not reach fixture Home")
    print("Fresh build 35 launch to fixture Home signal", round(time.monotonic() - begin, 3), "seconds", flush=True)
    sim("terminate", device, "cloud.kater.player")
    marker.unlink(missing_ok=True)
    step.unlink()
    receipt = uuid.uuid4().hex
    support = container / "Library/Application Support"
    support.mkdir(exist_ok=True, parents=True)
    (support / "upgrade-receipt").write_text(receipt)
    return receipt


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("device", choices=["phone", "pad", "tv"])
    parser.add_argument("--upgrade-35", action="store_true", help="Launch build 35 before installing the current build in place.")
    parser.add_argument("--clone-preview", action="store_true",
                        help="Run the lineup, listening or settings check on a temporary clone of the project's stopped preview simulator.")
    parser.add_argument("--skip-build", action="store_true", help="Reuse a matching build-for-testing.")
    library_cases = ("testAccessibleBrowsing", "testSearchPrioritisesLibrary", "testLibrary", "testOpening",
                     "testNextEpisode", "testWatchlist", "testBrowsePlayer", "testSchedule", "testSampleGuide",
                     "testDiscovery", "testGlassPlayer", "testHeroNavigation")
    listening_cases = ("testListening", "testEnglishListening", "testBookDownload", "testBookEdition")
    video_cases = ("testRemoteSeason", "testRemoteEpisodeRecovery",
                   "testRemoteReveal", "testRemoteSleepTimer", "testRemoteTrackReturn", "testRemoteSubtitleShortcut")
    tv_navigation = ("testFirstConnectionChoices", "testFirstConnectionFocus", "testRemoteHomeSettings",
                     "testRemoteEnglishSettings", "testRemoteGermanLineup", "testRemoteGuideBoundary")
    preferences = ("testGermanPreferences", "testEnglishPreferences")
    setup_cases = ("testFirstSource", "testEnglishFirstSource")
    timed_search = ("testExpandedSearchAcrossGuideMinute", "testLiveSearchAcrossGuideMinute",
                    "testScheduleSearchAcrossGuideMinute")
    mobile_only = ("testOfflineCredits", *preferences, "testGermanLiveControls", "testCatchUp", "testLivePlaybackInfo",
                   "testConnectedTabs", "testXtreamGuide", "testSavedConnection", "testXtreamRecovery", *library_cases, *listening_cases, *timed_search, *setup_cases)
    synthetic = ("testOfflineCredits", "testLiveLineup", *preferences, "testConnectedTabs", "testXtreamGuide",
                 "testRejectedPlayback", "testSavedConnection", "testRemoteSavedConnection", "testRemoteListening",
                 "testRemotePlaybackReport", *listening_cases, *timed_search, *setup_cases)
    empty_case = "testEmptyLibrary"
    mobile_only += (empty_case,)
    synthetic += (empty_case,)
    profile_check = "testProfileValidation"
    mobile_only += (profile_check,)
    synthetic += (profile_check,)
    portrait_cases = ("testPortraitChannels", "testPortraitGroups")
    parser.add_argument("--only", choices=["testLiveLineup", "testLiveTV", "testChannelSurfing", *portrait_cases,
                                           "testRemoteGuideGroups", "testRemoteSavedConnection", "testRemoteListening",
                                           "testRemoteGuide", "testRemoteLibrary", "testRemoteGermanLibrary", "testRemoteMore", "testRemoteEpisodes",
                                           "testRemoteTrackFocus", *video_cases, "testRemoteDirectPlay", "testRemoteGermanDirectPlay", "testRemoteBitmapDirectPlay",
                                           "testRemoteStreamRecovery",
                                           *tv_navigation, "testRemotePlaybackReport", "testRejectedPlayback",
                                           "testWelcome", "testQuickConnect", "testEpisode", *mobile_only])
    parser.add_argument("--playback", choices=["origin", "resume"], help="Drive the real player from inside the simulator.")
    parser.add_argument("--ui", action="store_true", help="Follow a playback check with the UI suite on the same simulator.")
    parser.add_argument("--measure", action="store_true", help="Include six MP4 starts and ten live channel changes.")
    parser.add_argument("--continuity", action="store_true", help="Check background playback and pause on iOS.")
    parser.add_argument("--accessibility", action="store_true",
                        help="Check large text and contrast on a compact iPhone or an iPad.")
    parser.add_argument("--boot-timeout", type=int, default=300, help="Maximum seconds to wait for Simulator to boot.")
    parser.add_argument("--settle", type=int, default=0, help="Seconds to wait for first-boot migrations after boot.")
    args = parser.parse_args()
    if args.only == "testRemoteGuideGroups" and (args.device != "tv" or args.playback):
        parser.error("Use a fresh TV simulator for the guide focus check.")
    bitmap = args.only == "testRemoteBitmapDirectPlay"
    recovery = args.only == "testRemoteStreamRecovery"
    direct = recovery or bitmap or args.only in ("testRemoteDirectPlay", "testRemoteGermanDirectPlay")
    if direct and (args.device != "tv" or args.playback):
        parser.error("Use a fresh TV simulator with the direct playback fixture alone.")
    if args.only in tv_navigation and (args.device != "tv" or args.playback):
        parser.error("Run this navigation check alone on a fresh TV simulator.")
    if args.only in portrait_cases and args.device != "phone":
        parser.error("The portrait channel list requires an iPhone.")
    if args.only == "testRemotePlaybackReport" and (args.device != "tv" or args.playback or args.clone_preview):
        parser.error("Use a fresh TV simulator with the synthetic report alone.")
    if args.only == profile_check and (args.playback or args.clone_preview):
        parser.error("Use a fresh phone or pad simulator for profile validation.")
    if args.only == "testXtreamGuide" and (args.clone_preview or args.playback):
        parser.error("The Xtream guide entry check needs a fresh simulator.")
    if args.only in timed_search and (args.playback or args.clone_preview):
        parser.error("Use a fresh phone or pad simulator for the timed search checks.")
    if args.only == "testOfflineCredits" and (args.playback or args.clone_preview):
        parser.error("Use a fresh phone or pad simulator for offline credits without playback.")
    if args.only == "testConnectedTabs" and (args.playback or args.clone_preview):
        parser.error("Use a fresh iPhone or iPad simulator for connected tabs without playback.")
    if args.only == "testRejectedPlayback" and (args.playback or args.clone_preview):
        parser.error("Use a fresh simulator for the fictional playback account.")
    if args.only == "testRemoteListening" and (args.device != "tv" or args.playback or args.clone_preview):
        parser.error("Use a fresh Apple TV with scripts/audiobookshelf-fixture.py --series.")
    if args.only in listening_cases and (args.device == "tv" or args.playback):
        parser.error("Use a fresh iPhone or iPad with scripts/audiobookshelf-fixture.py for the listening tests.")
    if args.only in preferences and args.playback:
        parser.error("Run the preferences checks on an empty profile without playback.")
    xtream = args.only == "testXtreamRecovery"
    if xtream and args.playback:
        parser.error("The Xtream setup check requires a fresh simulator without a connected source.")
    if args.only == empty_case and (args.playback or args.clone_preview):
        parser.error("Use a fresh phone or pad simulator for the empty library.")
    if args.only in setup_cases and (args.playback or args.clone_preview):
        parser.error("First source checks need a fresh simulator without playback.")
    if args.clone_preview and (args.only not in synthetic or args.playback or args.accessibility):
        parser.error("--clone-preview is for the isolated lineup, listening and preferences checks only.")
    if args.accessibility and not (args.playback or args.only or args.ui):
        args.only = "testAccessibleBrowsing"
    if (args.accessibility or args.only in mobile_only) and args.device == "tv":
        parser.error("This browsing case requires a phone or pad.")
    if args.only in ("testRemoteGuide", "testRemoteLibrary", "testRemoteGermanLibrary", "testRemoteMore", "testRemoteEpisodes",
                     "testRemoteTrackFocus", *video_cases, "testRemoteSavedConnection") and args.device != "tv":
        parser.error("Remote checks require tvOS.")
    if args.continuity and (args.device == "tv" or not args.playback):
        parser.error("--continuity needs --playback on phone or pad.")
    if args.upgrade_35 and not args.playback:
        parser.error("--upgrade-35 needs --playback.")
    if args.measure and not args.playback:
        parser.error("--measure needs --playback.")
    if args.boot_timeout <= 0:
        parser.error("--boot-timeout must be positive.")
    if args.settle < 0:
        parser.error("--settle must be non-negative.")
    root = Path(__file__).resolve().parents[1]
    os.chdir(root)
    platform, scheme, sdk, tests = (
        ("tvOS", "KaterTV", "appletvsimulator", "TVUITests") if args.device == "tv"
        else ("iOS", "KaterMobile", "iphonesimulator", "MobileUITests"))
    if args.only and args.playback and not args.ui:
        parser.error("Use --ui to run a UI test after playback.")
    if os.uname().machine != "arm64":
        raise SystemExit("Run these simulator checks on Apple silicon.")
    base = root / ".local/xcode"
    base.mkdir(parents=True, exist_ok=True)
    derived = base / "Derived"
    folder = Path(tempfile.mkdtemp(prefix=args.device + "-", dir=base))
    if direct:
        password = folder / "test-password"
        password.write_text("synthetic")
    else:
        password = root / ".local/jf/test-password"
    print("Test results", folder, flush=True)
    if (args.playback or args.only in (
            None, "testEpisode", "testRemoteLibrary", "testRemoteGermanLibrary", "testRemoteMore", "testRemoteTrackFocus", *video_cases, *library_cases)) and not password.is_file():
        raise SystemExit("Set up the isolated Jellyfin fixture before testing an episode.")
    runtime, model = destination(args.device, platform, args.accessibility)
    print("Testing", model["name"], runtime["name"], flush=True)
    if not args.skip_build:
        logrun(folder / "generate.log", "xcodegen", "generate")
        logrun(folder / "build.log", "xcodebuild", "-project", "Kater.xcodeproj", "-scheme", scheme,
               "-configuration", "Debug", "-destination", f"generic/platform={platform} Simulator",
               "-derivedDataPath", derived, "-jobs", "3", "ARCHS=arm64", "build-for-testing")
    products = derived / "Build/Products"
    bundle = products / f"Debug-{sdk}/Kater.app"
    runfile = products / (scheme + "_" + sdk + output("xcrun", "--sdk", sdk, "--show-sdk-version")
                          + "-arm64.xctestrun")
    if not bundle.exists() or not runfile.exists():
        raise SystemExit("Build the simulator tests first.")
    previous = build_previous(folder, scheme, platform, sdk) if args.upgrade_35 else None
    name = "Kater Test " + uuid.uuid4().hex[:8]
    if args.clone_preview:
        reference = root / ".local/previews" / (args.device + "-" + runtime["identifier"])
        saved = reference.read_text().strip() if reference.is_file() else None
        devices = json.loads(sim("list", "devices", "available", "-j"))["devices"].get(runtime["identifier"], [])
        names = ("Kater Preview " + model["name"], "Player Preview " + model["name"])
        if not any(d["udid"] == saved and d["name"] in names and d["state"] == "Shutdown" for d in devices):
            raise SystemExit("No matching stopped preview. Omit --clone-preview to create a fresh simulator.")
        device = sim("clone", saved, name)
    else:
        device = sim("create", name, model["identifier"], runtime["identifier"])
    result = folder / "Run.xcresult"
    frames = None
    try:
        logrun(folder / "boot.log", "xcrun", "simctl", "bootstatus", device, "-b", timeout=args.boot_timeout)
        if args.settle:
            print("Waiting for first-boot services", flush=True)
            time.sleep(args.settle)
        if args.accessibility:
            for option, setting in [("appearance", "dark"), ("increase_contrast", "enabled"),
                                    ("content_size", "accessibility-extra-extra-extra-large")]:
                sim("ui", device, option, setting)
                if sim("ui", device, option) != setting:
                    raise SystemExit(f"Could not set {option} on the test simulator.")
        receipt = first_launch(device, previous, password) if previous else None
        sim("install", device, bundle)
        container = Path(sim("get_app_container", device, "cloud.kater.player", "data"))
        if receipt:
            check = container / "Library/Application Support/upgrade-receipt"
            if not check.is_file() or check.read_text() != receipt:
                raise SystemExit("Upgrade did not retain the app's data container")
            check.unlink()
            print("In-place build 35 upgrade retained Application Support", flush=True)
        frames = container / "Library/Caches/local-fixture-frames"
        if (args.only != "testRemoteGuideGroups" and args.only not in tv_navigation
                and args.only not in synthetic and not xtream and password.is_file()):
            marker = container / "Library/Caches/local-fixture-password"
            marker.parent.mkdir(parents=True, exist_ok=True)
            with marker.open("xb") as dest, password.open("rb") as source:
                os.fchmod(dest.fileno(), 0o600)
                shutil.copyfileobj(source, dest)
        failure = None
        if args.playback:
            try:
                playback(device, container / "Library/Caches", folder, args.playback, args.measure, args.continuity)
                print("Playback passed on", model["name"], flush=True)
            except SystemExit as error:
                if not args.ui or not (folder / "pictures/episode.png").exists():
                    raise
                # A failed tune must still fail the run. Collect independent UI results too.
                failure = error
                print(error, flush=True)
            # XCTest may reinstall the app and move its data container.
            collect_frames(frames, folder)
            if not args.ui:
                return
            sim("terminate", device, "cloud.kater.player")
        if args.clone_preview and platform == "iOS":
            # A restored device can take longer than XCTest's launch deadline
            # to register the first process. Warm up before the UI test.
            print("Warming up the preview simulator", flush=True)
            if args.only in preferences:
                german = args.only == "testGermanPreferences"
                warmup = ["-setup.hasConnectedSource", "YES", "-language.interface", "de" if german else "en",
                          "-AppleLanguages", "(en)" if german else "(de)"]
            else:
                warmup = ["--lineup-fixture", "--live-tab", "-AppleLanguages", "(en)"]
            sim("launch", device, "cloud.kater.player", *warmup)
            time.sleep(20)
            sim("terminate", device, "cloud.kater.player")
        print("Running", args.only or "all cases", flush=True)
        # Listening and Xtream recovery need their own fixtures. Guide entry starts with an empty setup.
        if args.only == empty_case:
            selection = [f"-only-testing:{tests}/EmptyLibraryUITests/{args.only}"]
        elif args.only in setup_cases:
            selection = [f"-only-testing:{tests}/FirstSourceUITests/{args.only}"]
        elif args.only == profile_check:
            selection = [f"-only-testing:{tests}/ProfileLanguageUITests/{args.only}"]
        elif args.only in listening_cases or args.only == "testRemoteListening":
            selection = [f"-only-testing:{tests}/AudiobookUITests/{args.only}"]
        elif args.only == "testConnectedTabs":
            selection = [f"-only-testing:{tests}/ConnectedTabUITests/{args.only}"]
        elif args.only:
            selection = [f"-only-testing:{tests}/PlayerUITests/{args.only}"]
        else:
            separate = (("AudiobookUITests", "ConnectedTabUITests", "ProfileLanguageUITests",
                         "FirstSourceUITests", "EmptyLibraryUITests",
                         "PlayerUITests/testXtreamGuide", "PlayerUITests/testXtreamRecovery")
                        if platform == "iOS" else
                        ("AudiobookUITests", "PlayerUITests/testRemoteMore", "PlayerUITests/testRemoteTrackFocus",
                         *(f"PlayerUITests/{case}" for case in video_cases)))
            selection = [f"-skip-testing:{tests}/{case}" for case in separate]
            # Run the real-time minute checks explicitly on a fresh lineup.
            if platform == "iOS":
                selection.extend(f"-skip-testing:{tests}/PlayerUITests/{case}" for case in timed_search)
        fixture = direct_play_fixture(folder, sidecars=bitmap or args.only == "testRemoteGermanDirectPlay",
                                      bitmap=bitmap, recovery=recovery) if direct else nullcontext()
        if args.only == "testRejectedPlayback" and args.device != "tv":
            fixture = rejected_account()
        with (xtream_fixture() if xtream else nullcontext()) as port, fixture as env:
            if port:
                env = dict(os.environ, TEST_RUNNER_KATER_IMPORT_PORT=str(port))
            logrun(folder / "test.log", "xcodebuild", "test-without-building", "-xctestrun", runfile,
                   "-destination", f"id={device}", "-resultBundlePath", result,
                   "-parallel-testing-enabled", "NO", *selection, timeout=900, env=env)
        if direct:
            # XCTest may have moved the container on reinstall.
            container = Path(sim("get_app_container", device, "cloud.kater.player", "data"))
            frames = container / "Library/Caches/local-fixture-frames"
        print("UI checks passed on", model["name"], flush=True)
        if failure is not None:
            raise failure
    finally:
        try:
            if frames is not None and not (folder / "frames.txt").exists():
                collect_frames(frames, folder)
        finally:
            subprocess.run(["xcrun", "simctl", "shutdown", device], stdout=subprocess.DEVNULL)
            sim("delete", device)
        if result.exists():
            subprocess.run(["xcrun", "xcresulttool", "export", "attachments", "--path", result,
                            "--output-path", folder / "shots", "--filter", "*.png"], stdout=subprocess.DEVNULL)
    if direct:
        pictures = list((folder / "shots").glob("*.png"))
        if len(pictures) != 1:
            raise SystemExit("Expected one Direct Play screenshot.")
        flags = ["--bitmap"] if bitmap else []
        subprocess.run(["xcrun", "swift", "scripts/check-picture.swift", *flags, pictures[0]], check=True)
        print("Verified visible colour bars after recovery.", flush=True)


if __name__ == "__main__":
    main()
