# Kater in Simulator

Build 19 uses Xcode 27.2, XcodeGen 2.49 and the iOS and tvOS 27.2 runtimes on Apple silicon. For interactive use, run `xcodegen generate`, open `Kater.xcodeproj`, select KaterMobile or KaterTV and choose a simulator. A normal launch opens the source picker. The app comes with no library or channels.

When the selected developer directory points to Command Line Tools, use the full Xcode installation for this shell.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcodebuild -version
xcrun simctl list runtimes
```

## Open a release in Simulator

For a normal first launch, use the [local release snapshot](GUIDE.md#building-and-testing). From a clean checkout, build once with `python3 scripts/snapshot-mac.py --simulators`. If that snapshot already contains the simulator apps, skip the build. Open one device at a time.

```sh
python3 scripts/open-simulator.py phone
python3 scripts/open-simulator.py pad
python3 scripts/open-simulator.py tv
```

Each command opens a dedicated Kater Preview simulator. It starts with no sources and needs no fixture servers. The same device keeps its data across launches on the same runtime. Use **Manage Sources** to remove a saved connection. Close the device in Simulator when finished. To use a saved earlier build, add `--revision` followed by its Git hash. Changing builds preserves the simulator’s data.

The automated checks below use separate temporary devices.

## Check profile validation

Run `python3 scripts/check-simulator.py phone --only testProfileValidation` on a fresh simulator. The test enters an invalid name, verifies the exact guidance, corrects the name and cancels. It reopens the editor to check that the error is gone and the original profile is still active. Both app languages run with the opposite system language. The check saves no profile and needs no server.

## Return to an empty profile

Use `python3 scripts/check-simulator.py phone --only testEmptyLibrary` or replace `phone` with `pad`. The two launches set the previous connection flag on a fresh simulator. Check the source menu, provider cancellation, Files and Profiles & Settings in English and German. No server is needed. Add `--accessibility` to test scrolling with larger text.

## Check setup and Quick Connect

Run each Xtream guide check on a fresh simulator. No provider is needed. The English iPhone case enters a password before adding a guide address. The German iPad case enters the guide first. Back returns to the connection form. Neither case submits the form.

```sh
python3 scripts/check-simulator.py phone --only testXtreamGuide
python3 scripts/check-simulator.py pad --only testXtreamGuide --skip-build
```

Run `scripts/test.sh --filter ConfigurationTests` to exercise the first import with local snapshots. The tests supply a shared private matching key for the two snapshots. It lets Kater compare IPTV sources and guides without storing their URLs in the snapshot. Providing this key across devices and transporting credentials are part of the future iCloud work.

Check the first source chooser on a fresh simulator without a server. Run each command separately. The German and English cases choose the opposite system language. Both check Language before sign-in, invalid input, the six provider forms, Files, Privacy and the return paths. On iPad they rotate the window before opening a form. Add `--accessibility` to check scrolling at the largest text size and increased contrast.

```sh
python3 scripts/check-simulator.py pad --only testFirstSource
python3 scripts/check-simulator.py phone --only testEnglishFirstSource --skip-build
```

With the isolated Jellyfin fixture below running and Quick Connect enabled, run each check separately.

```sh
PLAYER_FIXTURES=1 scripts/test.sh --filter quickConnect
python3 scripts/check-simulator.py phone --only testQuickConnect --boot-timeout 1200
python3 scripts/check-simulator.py tv --only testQuickConnect
```

The server test authorizes a second session and checks that signing it out leaves the first one active. The phone test requests a real code, cancels and checks that password sign-in is still available. The iOS simulator debug build accepts `--quick-connect-fixture` to prefill the loopback address without invoking the software keyboard. The TV test checks access to the Jellyfin form with the remote and requires a server address before requesting a code.

## Recover from an interrupted Xtream setup

Run each command separately. The runner starts a temporary loopback provider on an unused port. No Jellyfin server or existing account is needed.

```sh
python3 scripts/check-simulator.py phone --only testXtreamRecovery
python3 scripts/check-simulator.py pad --only testXtreamRecovery --skip-build
```

The iPhone test selects English and the iPad test selects German, each with the opposite language in the app’s system launch preferences. The test dismisses a system password suggestion if one appears and turns off **Remember on this device**. After a failed lineup request it retries, cancels during a delayed guide request and connects again without retyping the details. It checks the error, the form values and the storage choice before opening Live TV and finding Alpine and Field One.

For the separate import checks, including a guide response lasting over a minute, run `python3 scripts/check-xtream-import.py --slow`.

## Reproduce the handoff

Follow the [first three setup steps](PLAYBACK.md#repeat-the-mac-experiment) to generate media and start the isolated Jellyfin and IPTV servers. Keep both running. Run one command at a time from the repository root. The fixture user must have Jellyfin’s remember-audio and remember-subtitles options enabled. Leave the local provider idle between runs.

```sh
python3 scripts/check-simulator.py phone --playback origin --settle 145
python3 scripts/check-simulator.py tv --playback resume
python3 scripts/check-simulator.py pad --playback resume --settle 145
```

For the build 37 upgrade check, use a full clone containing the build 35 source tree and run the following command while other builds are idle.

```sh
python3 scripts/check-simulator.py phone --playback origin --upgrade-35 --measure --boot-timeout 1200 --settle 55
```

The runner extracts build 35 from Git tree `ca5de525b1badc6deb05a4781fc26eddfafcc343` into a temporary source directory. A fresh simulator opens its AVPlayer-only debug build against the loopback fixtures, reaches Home and terminates. The current development build installs over it. The runner checks an Application Support receipt and launches playback. The launch measurement starts just before the Simulator launch command and includes the fixture login, Home signal delay and polling. It excludes device boot and the requested settling period. The [encrypted storage test](../Tests/MediaCoreTests/StorageTests.swift) independently checks saved file choices because the simulated provider sessions are temporary.

The runner chooses the newest installed compatible runtime. It builds for testing, creates a temporary simulator, installs the debug build and copies the synthetic Jellyfin password to a private cache file inside that app’s container. It deletes the temporary simulator on exit. Keep the generated files under `.local` private. The simulator code accepts only the generated fixture setup. These options are absent from device and release builds.

- **Origin** starts the generated episode at 18:34 with the original German audio and English subtitles selected. The caption appears at 18:40. Playback advances to 18:42 before pausing. The check waits for the server to acknowledge the position.
- **Resume** uses a fresh session and reads the starting position and track selection from Jellyfin. It allows a two-second difference. The visible timecode in the video should read 1122 and the caption should say “Back at the lake”. Interchange the phone and TV commands’ roles to repeat in the opposite direction.
- Both roles tune two continuous MPEG-TS channels through the local relay and an Xtream HLS stream. The runner verifies the number of continuous requests, single-stream limit and teardown. HLS uses a separate rolling playlist.
- The recovery check saves and removes a playlist using a disposable Keychain service. It revokes the fixture session, plays a starred channel with no guide data, checks the local report for accidental disclosure and signs back in. The favourite and the episode position must still be there.

## Settings and synthetic live TV

These cases run without a server or fixture password. Each preferences check starts with setup complete and no remaining sources. The German case launches Kater on an English system and the English case reverses the languages. Run each case on a fresh simulator.

```sh
python3 scripts/check-simulator.py phone --only testGermanPreferences
python3 scripts/check-simulator.py phone --only testEnglishPreferences
python3 scripts/check-simulator.py pad --only testGermanPreferences
python3 scripts/check-simulator.py pad --only testEnglishPreferences
python3 scripts/check-simulator.py phone --only testGermanPreferences --accessibility
```

In the printed result folder, review `shots/` for the Sources sheet, the selected profile, the empty profile editor, Playback and its three sections, Language, Home & Search, Services & Privacy, Trakt, privacy, the Playback Report and Files. Back must restore each parent screen. Compare the compact [larger text and contrast](#larger-text-and-contrast) run with the default size.

The test opens the empty NFS, WebDAV and available SMB forms, checks that Connect is disabled and cancels each one. Dismissing Sources and Files must return to the empty profile. The test leaves profiles unchanged, keeps reports local and skips file pickers, network discovery and service sign-in.

The lineup cases use synthetic channels. The tvOS case moves focus down and up and checks the original channel.

```sh
python3 scripts/check-simulator.py pad --only testLiveLineup
python3 scripts/check-simulator.py tv --only testLiveLineup
python3 scripts/check-simulator.py tv --only testRemoteGuideGroups
```

The [Apple TV guide check](../design/TV-GUIDE-GROUPS.md) switches between two groups in both directions. It checks focus in the guide, Back to the same channel and the empty Favourites guide. The app and system language overrides are opposite in each English and German run. No stream opens. The separate `testRemoteGuide` below plays two synthetic stations and checks the return to the second row.

Run the [timed search checks](../design/SEARCH-CONTINUITY.md) on a fresh phone or pad. Each waits 65 seconds for two guide clock samples. The regular suite skips these waits. Both cases use the synthetic lineup with no server. One expands German Search on an English system. The other checks a group in English Live TV on a German system, then closes the search.

```sh
python3 scripts/check-simulator.py phone --only testExpandedSearchAcrossGuideMinute
python3 scripts/check-simulator.py phone --only testLiveSearchAcrossGuideMinute
python3 scripts/check-simulator.py phone --only testScheduleSearchAcrossGuideMinute
```

Check the difference between editing and adding a connection with the built-in playlist. Edit Connection should immediately offer Save Changes. Go back, choose Add Connection and confirm the new form is empty. Neither form submits a request.

```sh
python3 scripts/check-simulator.py phone --only testSavedConnection
python3 scripts/check-simulator.py pad --only testSavedConnection --skip-build
python3 scripts/check-simulator.py phone --only testSavedConnection --skip-build --accessibility
python3 scripts/check-simulator.py tv --only testRemoteSavedConnection
```

The iPhone check uses English and the iPad check uses German. On Apple TV, use the remote to reach the saved playlist in Settings, open Edit Connection and focus Save Changes. Done returns focus to the playlist. Open Add Connection and check that Connect is disabled and Done returns to the same source.

## Audiobooks on Apple TV

Start a fresh silent recording fixture with `python3 scripts/audiobookshelf-fixture.py --series` and leave it running in a separate terminal. Run the following check on a new disposable Apple TV simulator.

```sh
python3 scripts/check-simulator.py tv --only testRemoteListening
```

The test connects to the local fixture and resumes a recording at 1:37. It checks that Back leaves the recording running while browsing and that time advances across seven seconds on the tvOS Home screen. Reopening the player should preserve progress. Play/Pause should hold the clock and the compact controls should resume and stop playback. Stop the fixture after the run. The silent recording cannot verify audible output or hardware interruptions.

## Discovery, playback and scale

Start the local Jellyfin and IPTV fixtures described above. Seed the episode via the origin playback check before the track and episode UI tests. Each simulator run creates and removes its own device.

```sh
python3 scripts/check-simulator.py phone --only testDiscovery
python3 scripts/check-simulator.py phone --only testGlassPlayer
python3 scripts/check-simulator.py phone --only testGermanLiveControls
python3 scripts/check-simulator.py tv --only testRemoteGuide
python3 scripts/check-simulator.py tv --only testRemoteReveal
python3 scripts/check-simulator.py tv --only testRemoteSleepTimer
python3 scripts/check-simulator.py tv --only testRemoteTrackReturn
python3 scripts/check-simulator.py tv --only testRemoteSubtitleShortcut
python3 scripts/check-simulator.py tv --only testRemoteEpisodeRecovery
python3 scripts/check-simulator.py tv --only testRemoteSeason
python3 scripts/check-simulator.py tv --only testRemoteEpisodes
python3 scripts/check-simulator.py tv --only testRemoteMore
```

Run the [More menu check](../design/TV-MORE-MENU.md) separately with a hybrid build. It uses both North Lake and Field One, pauses playback, opens the menu and checks the name and focus on return in German and English.

Run the four transport checks individually with `--only`. They need one resumable episode in the local Jellyfin fixture and update its saved progress. The default TV run skips them.

The reveal check launches Kater twice on the same disposable Apple TV simulator, first in German and then in English, with the opposite system language each time. After the controls fade, Select should focus Pause while the elapsed time continues to advance. A second Select should pause playback. The check returns to Home before relaunching.

The Sleep Timer check uses the same episode and language pair. It opens More and checks that the button itself has the localised title. Opening the timer and pressing Back twice should return focus to the timer and then to More. The test reads the accessibility hierarchy. Spoken VoiceOver output needs separate review.

The track return check uses a resumable 25-minute episode with two AAC tracks and one subtitle. It pauses with Select and opens Audio & Subtitles. Check Back, changing audio, switching between the subtitle and Off in both directions, and Back again. Down should focus Play without moving the clock. Select should resume the episode. The test reopens the menu to check the selections in both languages.

The subtitle shortcut check uses the same episode. Change subtitles in More, press Back and move Down to Play. Reopen More to verify the choice and restore the original setting. Back and Down should focus Play again without moving the clock. Select should resume.

Run the recovery and season checks individually with `--only`. Before each run, make S1 E1 the single resumable episode in the generated Jellyfin library. The default TV suite leaves these checks out because they depend on that watch history.

The recovery check uses a simulator-only flag to make the initial attempt to switch to S1 E2 fail. Back should restore S1 E1 and its focus in the episode list. On the second attempt, Try Again should open the actual S1 E2 fixture and focus that episode when the list reopens.

For the season check, also mark S1 E2 and S2 E1 watched in the generated series. Inspect Season 2, press Back to stay on Season 1, reopen the choices and select Season 2. Returning to Season 1 should put focus back on the playing episode. Only that episode should report selection. The button should name the selected season in the app language.

On Mac, `scripts/check-scale.sh` generates 10,000 channels and a day of hourly listings. It measures parsing, indexing and lookup without fetching streams. `python3 scripts/check-guide.py` drives the actual offscreen Mac guide, checks wraparound, filters and encrypted favourites, and simulates a failed schedule refresh. `scripts/check-tracks.sh` measures decoded tones in two audio streams against the local Jellyfin fixture.

## Guide and player controls on iPhone

With both loopback servers running, the following cases can also run individually. Run the origin check first to establish a resume position for the generated series.

```sh
python3 scripts/check-simulator.py phone --only testSampleGuide --settle 145
python3 scripts/check-simulator.py phone --only testSchedule --settle 145
python3 scripts/check-simulator.py phone --only testBrowsePlayer --settle 145
```

The sample test leaves the playlist disconnected and checks that programme details have no playback action. The schedule case opens a future listing, returns to the current programme, tunes it, switches stations and verifies the selection on return. The episode case browses two seasons and changes episodes from the player.

## Measure startup and try the controls

```sh
python3 scripts/check-simulator.py tv --playback origin --measure --ui
python3 scripts/check-simulator.py phone --playback origin --measure --ui --settle 145
python3 scripts/check-simulator.py pad --playback origin --measure --ui --settle 160
```

Use a new origin for each combined run because the UI tests let the episode play beyond 18:42. The optional delay allows an empty iOS simulator to finish system migrations on a memory-constrained Mac. Record the delay alongside measurements. It is separate from application startup and playback time.

**Measurements.** The app observes the AVPlayerLayer on iOS or AVPlayerViewController on tvOS and waits for both AVKit display readiness and completion of the app’s loading state. It then verifies at least 0.6 seconds of playback. The timer begins with the app’s play action and includes teardown on channel changes. With `--measure`, the runner opens a direct-play MP4 six times and makes ten channel changes after the initial tune. Compare the median and maximum of the five warm direct starts and ten changes. Inspect `starts.json` for individual times. The independent `frames.txt` records AVKit callbacks, which can occur before an initial seek completes. For a stalled start, inspect `buffer.txt`. Its columns are the fixture step, elapsed second, AVPlayerItem status code, AVPlayer time control status code, app readiness, buffered duration and media time. Neither clock measures the panel, physical input or speaker output.

**Interaction.** With `--ui`, XCTest launches the app again and exercises the welcome screen, Continue Watching and live TV. It uses simulated touch or a Siri Remote. For one case, add `--only testLiveTV`, `--only testWelcome` or `--only testEpisode`. Inspect the screenshots under `pictures/` and `shots/` in the printed result folder. Check the focus highlight, caption placement, timeline and actual video. Keep raw logs and result bundles local.

Run `python3 scripts/check-simulator.py tv --only testRemotePlaybackReport` without a server to open the idle report from Settings in German and English. Check that the title, privacy note, report and Done fit together. Down moves to Done. Try Back and Select separately and check the return focus. See the [report walkthrough](../design/TV-PLAYBACK-REPORT.md) for a failed start and a longer report.

Use `--only testLivePlaybackInfo` on phone or pad with the local IPTV provider running. The check opens More and Playback Info while the clock is moving, repeats while paused and inspects a second station. Leave the menu open past the five-second fade in landscape on the phone and on both playing stations on the tablet. In compact height, scroll past Audio timing to check Player. Closing details must preserve the station and transport state.

Run `python3 scripts/check-simulator.py phone --only testOfflineCredits` or the matching `pad` case on a fresh simulator without a provider. The test opens Privacy before sign-in, checks both link labels without opening them, reads the bundled MPL document and returns to the licence row. It does not need a fixture password.

Use `--only testChannelSurfing` on phone, pad or tv with the local IPTV provider running. The test starts on Field One, steps through Alpine to City News without listings, reverses direction and checks that the guide returns to Alpine. On Apple TV it waits for focus to move to the picture before sending Down. See the [channel switching walkthrough](../design/CHANNEL-SURFING.md) for the delayed stream and failure cases.

On iPhone, run `python3 scripts/check-simulator.py phone --only testPortraitChannels` with the same provider. Tap Alpine and City News without opening the sheet, rotate to landscape and back, step to Alpine and close to its guide row. See the [portrait walkthrough](../design/PORTRAIT-CHANNELS.md).

Use `python3 scripts/check-simulator.py phone --only testPortraitGroups` to [filter the list below the picture](../design/PORTRAIT-GROUPS.md). Pause Field One, choose Travel, enter and exit full screen, clear empty favourites, search and cancel, then switch to Alpine and add it to favourites. Repeat with `--accessibility` on a compact phone.

With the same provider, try an earlier programme on Field One. Use a provider started from this checkout so it serves the separate Catch Up playlist and guide.

```sh
python3 scripts/check-simulator.py phone --only testCatchUp
python3 scripts/check-simulator.py pad --only testCatchUp --skip-build
```

The iPhone check uses English and the iPad check uses German. On iPhone choose **More** then **Catch Up** to open the station browser. On iPad open Channels. Choose **Catch Up**, play *First whistle* and return to the same live station. On iPhone the list below the picture disappears during replay and returns with Field One selected. Closing playback returns to Field One in the guide. The fixture uses the same generated video for both streams.

## Cancel and retry a stalled MKV on Apple TV

With FFmpeg installed, stop the regular Jellyfin fixture and leave loopback port 18792 free. Run the tests separately. Each starts its own [synthetic server](../scripts/direct_play.py) and creates a short H.264 MKV with silent 5.1 audio and an embedded English subtitle. The English case uses E-AC-3. The German case uses DTS and three external bitmap entries preceding the file streams. Its first response refuses Direct Play. The server accepts one follow-up scoped to that media source with subtitle delivery separated from the file. The player must still select the embedded subtitle and report the original server indices, including after Retry.

```sh
python3 scripts/check-simulator.py tv --only testRemoteDirectPlay
python3 scripts/check-simulator.py tv --only testRemoteGermanDirectPlay
python3 scripts/check-simulator.py tv --only testRemoteBitmapDirectPlay
python3 scripts/check-simulator.py tv --only testRemoteStreamRecovery
```

The separate stream recovery case advertises an AV1 original and intentionally serves unreadable bytes. With When Needed selected, the player should request one H.264 rendition of the same version. The local server checks the request, the two-second resume point and one start/stop pair for the new session. The simulator must display both the generated HLS colour bars and the text caption.

The bitmap variant serves a generated VobSub track in a separate Matroska file. The screenshot must show a white rectangle crossing the colour bars. The embedded English subtitle must remain off. The server must see subtitle index zero.

Wait for the first-boot Control Center hint to clear from Home. Press Back immediately after Resume while a simulated delay holds the start before network access. Repeat and hold Back for a quarter of a second to cover the transition as Cancel appears.

The test relaunches without the simulated delay. Decoder selection stays on Automatic and Direct Play is required to prevent fallback to HLS. The server sends only the first 128 bytes of each range. Press Up and check that Cancel keeps focus. Use Back, then repeat with Select. All four cancellations must keep Kater in the foreground with Resume focused. See the [remote focus walkthrough](../design/TV-OPENING.md).

Let the next attempt time out. The test confirms **MPV** and **Direct play** in the Playback Report, then selects **Try Again**. On retry it checks the two-second resume position, subtitle, visible colour bars and advancing playback time, then returns to Home. The server must see range requests for every network attempt, no playback reports before the retry and one Direct Play start and stop for the retry.

The English run also simulates a failed display handoff after decoding. Kater must open the same video once in the current display mode and resume at the same point. Only the replacement should report playback. The German run uses normal display matching and leaves during playback using the system Home button. Both runs also leave during a delayed start and check that returning keeps focus on Resume.

In the results directory, `frames.txt` records the successful retry's method, milliseconds to player readiness and media position in seconds. Use the screenshot in `shots/` to confirm that the picture was visible. The readiness signal alone cannot establish when it appeared.

This isolates a stalled response after the first bytes arrive. It does not reproduce a particular server, HTTPS proxy, hardware decoder, audio route or HDMI transition.

## Check Apple TV setup and Settings with the remote

Run each case on a fresh tvOS simulator. These checks need no account, server or fixture password. Use `--skip-build` only with the same checkout and toolchain as the first run.

```sh
python3 scripts/check-simulator.py tv --only testFirstConnectionChoices
python3 scripts/check-simulator.py tv --only testRemoteHomeSettings --skip-build
python3 scripts/check-simulator.py tv --only testRemoteEnglishSettings --skip-build
python3 scripts/check-simulator.py tv --only testRemoteGermanLineup --skip-build
```

The first case opens all six provider forms and Privacy, checks Back after each selection and moves up through the choices again. It stops before sign-in.

The two Settings cases use a fictional channel list. They open Playback, Home & Search, Language, Services & Privacy and Playback Report. Back should restore focus to the row that opened each screen. The first run uses German app labels with an English system language override. The second reverses those languages. The lineup case checks the German guide heading and moves focus from the first channel to groups and back.

Review the screenshots under `shots/` in each results folder. The simulated remote checks focus and navigation. Viewing distance, spoken VoiceOver and a physical remote need separate verification.

## Check the tvOS transition from AVPlayer to mpv

Run `swift test --filter 'DisplaySwitchTests|DisplayMatchingTests'` on macOS to check AVKit teardown, the paused mpv handoff, retry limits and cancellation. These tests run without a TV, account or media server.

For a simulator integration check, start an MP4 in AVPlayer, release its item and immediately open a local 3840 × 2160 HEVC Main 10 MKV at 1.2 seconds in mpv. In a separate debug test host, MPVUI 0.11 exposes `displayMatchingTargetOverrideForTesting` through `@testable import MPVUI`. Have that target report a switch when it receives the first display criteria. Return to idle after the initial three-second preparation deadline and deliberately omit the end notification. Keep the requested resolution and cadence in the test log.

Verify that the player remains paused at the requested frame until the hold clears. Then play through at least 0.9 seconds, pause, seek to 5 seconds and resume. Repeat with a normal end notification and with matching disabled. If the switch never ends, the existing startup error must remain recoverable. The player must not report a successful start or request repackaging because of a display timeout. Cancelling during preparation must leave the next title in control.

The simulator can exercise the playback clock and a missing notification. Verify the actual HDMI mode, HDR, audio and first visible frame on hardware separately, both from a cold start and immediately after an AVPlayer item.

On Apple TV, use the regular inline player and a direct-play pair that triggers Match Content. Confirm that the window's display manager is still switching when leaving the AVPlayer title. Repeat with a direct selection, Back followed by a new selection, two rapid selections and cancellation followed by a retry. Also check a settled display, another AVPlayer title and the return from mpv to AVPlayer.

Back must return control immediately. During an active switch the old AVKit controller stays attached, paused and inert until the display has been quiet for 250 ms, with a nine-second limit on this cleanup. An idle display skips the wait. Verify that only the last selection starts. Record time to advancing video separately from first-frame readiness, then check sustained playback, drop counters, A/V drift, track changes, seeking and resume. Keep library identifiers and raw logs private.

## Check the mobile playback report

Use fresh simulators with isolated pasteboards. The rejected file case in each language opens the report over the dark player, copies a synthetic diagnostic, checks the confirmation, then returns to the same error. See the [contrast comparison](../design/MOBILE-REPORT.md) for the corresponding path from Sources.

```sh
python3 scripts/check-simulator.py phone --only testRejectedPlayback
python3 scripts/check-simulator.py pad --only testRejectedPlayback
```

## Larger text and contrast

On iOS, `--only testLibrary` opens a movie, returns to Library, opens North Lake, switches seasons when available, plays the second episode and returns to the list. A fresh fixture setup includes both seasons. If the local server was created before build 9, restart the fixture script and rescan its Shows library for the second season.

The iOS case `--only testOpening` filters to the Shows library and cancels a deliberately delayed start. The delay is compiled only for debug builds in Simulator and requires both fixture flags.

The iOS tests `--only testNextEpisode` and `--only testWatchlist` start with the episode as the Home feature. Run the origin check first and make sure season two has been scanned. Next Episode seeks the second fixture episode to three seconds before the end, cancels the countdown, starts season two manually, then repeats the transition on the timer. The Watchlist test toggles a Jellyfin favourite, reopens the details and restores the original state. These tests run only against the isolated fixture account.

The iOS UI suite includes `testAccessibleBrowsing`. It checks that Resume is reachable and describes the episode, stars a channel and searches for “alpine”. Both a channel and a film should appear. The search field must be available on the first visit to Search. To run just this case at the default size, use `--only testAccessibleBrowsing`.

For the largest Dynamic Type setting, Dark Mode and Increase Contrast, run either of these commands with both fixture servers still running.

```sh
python3 scripts/check-simulator.py phone --accessibility --settle 160
python3 scripts/check-simulator.py phone --accessibility --playback origin --ui --settle 160
```

The first runs the browsing case. The second includes playback, the track picker, changing channels and connecting a playlist from a clean launch. The runner prefers the third-generation iPhone SE when available. Substitute `pad` to check the iPad. These options affect only the temporary simulator.

On Home, in Library and in the guide, XCTest checks clipping, touch targets, descriptions, traits and contrast. If a static label fails contrast behind a floating bar, the test scrolls it clear, verifies its bounds and repeats the contrast check. Review the saved images as well. A spoken VoiceOver session and a check of the actual display are separate [field tests](FIELD-TEST.md).

## Background playback and CarPlay

With both loopback servers running, use

```sh
python3 scripts/check-simulator.py phone --playback origin --continuity --settle 160
```

The same option works on `pad`. This check disables Picture in Picture only for the test. The runner opens Settings on the temporary simulator twice. It leaves the paused episode in the background for six seconds and checks for less than a quarter second of drift. It also checks relative skips and absolute seeking while paused. After switching to live TV it checks that the clock advances at least four seconds during five seconds entirely in the background. The same player item must survive each round trip. Inspect `playingReturned.png` for the first picture and `picture.png` for the follow-up. The runner checks the generated colour bars on the paused return and on the live follow-up. It checks the provider counters across the whole run.

The continuity check requires a nonmixable playback session and a positive Now Playing rate on both mpv transport streams and AVPlayer HLS. It checks enabled remote commands, pauses and resumes through their app handlers without retuning, then verifies the channel title after Next and Previous. The additional return to the first channel makes three transport requests. Timing runs keep their existing sequence. Verify the actual Control Center and Lock Screen on a device separately.

Both iOS playback roles verify Now Playing titles, live status and cleanup. After revoking the isolated Jellyfin login, the test creates real CarPlay list items with audio and video capability inputs. It checks their declared presentation and invokes their handlers to play a starred channel, pause it and resume it without a second tune. After sign-in it checks the Continue Watching time and duration.

These are app-level checks in an ordinary iOS simulator. They cannot establish speaker output, actual Lock Screen or steering-wheel command delivery, AirPlay routing, the dashboard connection, or permission to play video in a car. See the [field checks](FIELD-TEST.md#background-audio-and-carplay).

After running the checks, stop both test servers. Use [the field test](FIELD-TEST.md) to evaluate real devices, spoken audio, accessibility and a viewer’s first experience.
