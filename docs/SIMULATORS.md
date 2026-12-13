# Player in Simulator

Build 6 uses Xcode 27.2, XcodeGen 2.49 and the iOS and tvOS 27.2 runtimes on Apple silicon. For interactive use, run `xcodegen generate`, open `Player.xcodeproj`, select PlayerMobile or PlayerTV and choose a simulator. A normal launch opens the source picker. The app comes with no library or channels.

## Reproduce the handoff

Follow the [first three setup steps](PLAYBACK.md#repeat-the-mac-experiment) to generate media and start the isolated Jellyfin and IPTV servers. Keep both running. Run one command at a time from the repository root. The fixture user must have Jellyfin’s remember-audio and remember-subtitles options enabled. Leave the local provider idle between runs.

```sh
python3 scripts/check-simulator.py phone --playback origin --settle 145
python3 scripts/check-simulator.py tv --playback resume
python3 scripts/check-simulator.py pad --playback resume --settle 145
```

The runner chooses the newest installed compatible runtime. It builds for testing, creates a temporary simulator, installs the debug build and copies the synthetic Jellyfin password to a private cache file inside that app’s container. It deletes the temporary simulator on exit. Keep the generated files under `.local` private. The simulator code accepts only the generated fixture setup. These options are absent from device and release builds.

- **Origin** starts the generated episode at 18:40 with the original German audio and English subtitles selected. Playback advances to 18:42 before pausing. The check waits for the server to acknowledge the position.
- **Resume** uses a fresh session and reads the starting position and track selection from Jellyfin. It allows a two-second difference. The visible timecode in the video should read 1122 and the caption should say “Back at the lake”. Interchange the phone and TV commands’ roles to repeat in the opposite direction.
- Both roles tune two continuous MPEG-TS channels through the local relay and an Xtream HLS stream. The runner verifies the number of continuous requests, single-stream limit and teardown. HLS uses a separate rolling playlist.
- The recovery check saves and removes a playlist using a disposable Keychain service. It revokes the fixture session, plays a starred channel with no guide data, checks the local report for accidental disclosure and signs back in. The favourite and the episode position must still be there.

## Measure startup and try the controls

```sh
python3 scripts/check-simulator.py tv --playback origin --measure --ui
python3 scripts/check-simulator.py phone --playback origin --measure --ui --settle 145
python3 scripts/check-simulator.py pad --playback origin --measure --ui --settle 160
```

Use a new origin for each combined run because the UI tests let the episode play beyond 18:42. The optional delay allows an empty iOS simulator to finish system migrations on a memory-constrained Mac. Record the delay alongside measurements. It is separate from application startup and playback time.

**Measurements.** The app observes the current AVPlayerViewController and waits for both AVKit display readiness and completion of the app’s loading state. It then verifies at least 0.6 seconds of playback. The timer begins with the app’s play action and includes teardown on channel changes. With `--measure`, the runner opens a direct-play MP4 six times and makes ten channel changes after the initial tune. Compare the median and maximum of the five warm direct starts and ten changes. Inspect `starts.json` for individual times. The independent `frames.txt` records AVKit callbacks, which can occur before an initial seek completes. For a stalled start, inspect `buffer.txt`. Its columns are the fixture step, elapsed second, AVPlayerItem status code, AVPlayer time control status code, app readiness, buffered duration and media time. Neither clock measures the panel, physical input or speaker output.

**Interaction.** With `--ui`, XCTest launches the app again and exercises the welcome screen, Continue Watching and live TV. It uses simulated touch or a Siri Remote. For one case, add `--only testLiveTV`, `--only testWelcome` or `--only testEpisode`. Inspect the screenshots under `pictures/` and `shots/` in the printed result folder. Check the focus highlight, caption placement, timeline and actual video. Keep raw logs and result bundles local.

After running the checks, stop both test servers. Use [the field test](FIELD-TEST.md) to evaluate real devices, spoken audio, accessibility and a viewer’s first experience.
