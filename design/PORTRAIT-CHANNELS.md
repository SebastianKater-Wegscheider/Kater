# Changing channels in portrait on iPhone

**Review open for [#32](https://github.com/SebastianKater-Wegscheider/Kater/issues/32).** Keep Apple template content inside eligible Apple UI mock-ups. See the [preview restrictions](README.md#design-sources-and-limits).

## Task and acceptance

Start in Live TV on Field One. Watch the match while scrolling to another station. Tap Alpine once, change again while it opens and check City News without listings. Try a failed stream, retry or pick another row. Step in both directions, turn the phone sideways and back, then close playback. Find the selected station in the guide. Repeat with a short favourites list.

The picture must stay in place while browsing. Only an explicit selection may change the stream. Use the same order as Previous and Next. Keep the chosen row visible after a switch, mark it without relying on colour and show programme progress only when known. A station without listings still has a full tap target. Keep the full browser for search, catch-up and multiview. Lock hides the list. A single station needs no switcher.

Only iPhone portrait has the unused space below this transport. Landscape and iPad use controls over video. Mac and Apple TV have separate players, CarPlay has its own system controls. Replays, on-demand titles and two simultaneous pictures keep their existing controls.

## FigCraft review before implementation

Start at **00 Guide** or **01 Match** in the local `design/Portrait channels.figcraft`. The [previous portrait player](native/iphone-no-listings.png) leaves space around the title and transport but requires opening a sheet to choose a specific station. Keep the existing picture, tighten that spacing and give the remaining height to a native list. The header continues to show the programme, elapsed time and what follows. Rows use the station mark, name, current programme and end time. The checkmark identifies the selected destination even before video arrives. The spinner indicates a connection in progress.

| Present path | Check |
| --- | --- |
| 00 → 01 → 10 → 04 → 15 | Use S to simulate scrolling. The picture stays put. City News works without a schedule. Close returns to its row. |
| 01 → 02 → 04 → 05 → 06 → 07 → 16 | Skip a slow tune. Recover from Lakeside with Try Again and Return, another row, Next or Back. No automatic retry from the list. |
| 01 → 02 → 03 → 08 → 03 → 14 | Return simulates the first picture. R rotates the phone. Keep Alpine selected on return. Escape also cancels a tune from 02. |
| 00 → 11 ↔ 12 | F simulates a two-station favourites group. Steps and taps stay in that group. |
| 01 → 13 → 01 and 01 → 17 → 09 | L simulates lock. Unlock restores the list. E simulates a refresh removing all listed stations. Keep Close available and do not silently expand the group. |

The headless FigCraft Present pass visited the linked paths in 42 steps. All 18 frames are reachable and have a return path. All 109 links resolve. The iPhone uses the local iOS 27 library. The walkthrough simulates playback and scrolling. It cannot verify system focus, timing or the native media surface. The earlier full browser and transport actions remain available separately.

## Full screen task

For [#34](https://github.com/SebastianKater-Wegscheider/Kater/issues/34), keep the phone upright, switch from the list to landscape video and return with the same channel and pause state. Change channels in landscape and check the new selection on return. Exit fullscreen separately from closing the player. Keep Fill Screen for cropping and keep the system's normal rotation behaviour. If the scene cannot rotate, let the viewer dismiss an explanation and continue watching.

### Revised FigCraft walkthrough before implementing full screen

The original 03 → 08 path required rotating the phone. The revised 01 → 18 → 08 → 19 → 04 path starts at the outward arrows, steps twice and returns via the inward arrows. Close remains at the opposite edge. The native button uses SF Symbols and system accessibility labels. The controls fade as before in landscape. A tap on the picture brings them back.

The second headless Present pass covered 72 steps including 02 → 24 → 08 for a pending tune, 06 → 25 → 21 for retry and 11 → 22 → 23 → 12 for favourites. D on 01 simulates a [denied rotation request](previews/iphone-rotation-denied.png). OK returns to 01. All 26 frames have paths to and from a start and all 173 interactions resolve. Check the actual interface orientation and playback state in the app.

## Comparison and checks

| Before, iPhone simulator | 01 Match | 02 Tuning | 05 Offline |
| --- | --- | --- | --- |
| ![Earlier controls](native/iphone-tuning.png) | ![Channels under the picture](previews/iphone-portrait-channels.png) | ![Opening Alpine](previews/iphone-portrait-opening.png) | ![Retry or pick a row](previews/iphone-portrait-offline.png) |

[08 Alpine in landscape](previews/iphone-channel-fullscreen.png) uses inward arrows to return to the list. The earlier capture comes from the [channel switching review](CHANNEL-SURFING.md). The numbered previews are FigCraft mock-ups. All streams and programme titles are fictional.

The iPhone implementation keeps the same video layer and a stable 16:9 viewing area while switching. The native player fits the source inside it unless the viewer chooses Fill Screen. The station list uses the order that launched playback, including a filtered list. Missing rows after a guide refresh do not cause the list to expand to the full catalogue. The full browser remains available. The orientation button uses the player window's scene. System rotation requests can fail, so the button follows the actual layout and the viewer can dismiss an error.

### Verification status

- After integrating main at `b3d4932`, the AVPlayer KaterMobile test build passed on Xcode 27.2. The localisation check found 1,049 entries, 130 dynamic keys and 809 compiler keys. The documentation and catalogue checks passed.
- The [issue link](https://github.com/SebastianKater-Wegscheider/Kater/actions/runs/50979857048) and [repository, Swift and unsigned archive checks](https://github.com/SebastianKater-Wegscheider/Kater/actions/runs/50979857050) passed on `432e3eb`. The archive job covers iOS, macOS and tvOS. The Swift job also exercised iOS 15 MediaCore compatibility and HTTP transfers.

### iPhone 17 Pro simulator · iOS 27.2

The [native starting screen](native/iphone-portrait-start.png) corresponds to frame **00 Guide**. A disposable AVPlayer build used a separate loopback port for a fictional twelve-channel playlist and programme guide. The app opened Live TV in English with German as the launch language. Field One and Alpine showed their current programmes. City News had no schedule and remained in the list.

The first XCTest run timed out during app termination. After a fresh launch, XCTest could not determine a hit point for the Field One button. A separate run attached to the open guide, located the row and sent a tap at its visible position. The guide stayed on screen and the provider received no media request. The run was stopped while XCTest waited for the app to become idle. These observations cover the guide only. The cause of the stall remains unknown.

### iPhone 17e simulator · iOS 27.2

The follow-up at `e5d3957` used the AVPlayer build with the isolated playlist port, fictional streams and a fresh simulator. The build and the 809-key compiler extraction check passed. XCTest aborted in its runner before the test started. These results come from direct simulated touches, screen captures and requests observed at the test provider. Some touches needed a repeat. This run does not establish reliable first-tap behaviour or timing.

| Earlier player | 01 Match | Native player | 02 Tuning | Native switch |
| --- | --- | --- | --- | --- |
| ![Earlier](native/iphone-no-listings.png) | ![Prototype with list](previews/iphone-portrait-channels.png) | ![Watching Field One](native/live35-initial.png) | ![Prototype opening Alpine](previews/iphone-portrait-opening.png) | ![Opening Alpine](native/live35-alpine.png) |

English with German as the launch language covered the following paths.

- **00 → 01 → 02 → 03.** Field One played. Selecting Alpine changed the checkmark and opened the next stream in the same player. The picture area stayed in place.
- **18 → 08 → 19.** With Alpine [paused](native/live35-pause.png), the [full screen button](native/live35-landscape.png) reached landscape without turning the phone. The [return to portrait](native/live35-paused-return.png) kept Alpine selected and paused.
- **04 → 05 → 06.** Next played [City News without listings](native/live35-news.png). Lakeside returned an HTTP 404 and showed the [unavailable state](native/live35-unavailable.png). After restoring the fixture, Try Again [played Lakeside](native/live35-retry.png). Closing the player [returned to the selected guide row](native/live35-back.png).

German with English as the launch language used dark appearance, Accessibility Medium and Increase Contrast. The [guide](native/live35-de-guide.png) wrapped a long channel and programme title. The [portrait list](native/live35-de-player.png) used larger rows. [Scrolling](native/live35-de-scroll.png) left Field One playing. Tapping Lakeside displayed the [German recovery actions](native/live35-de-offline.png). Selecting [City News](native/live35-de-recovery.png) directly from that state started the stream without listings.

### iPhone 17 Pro simulator · iOS 27.2

In German with an English system, rapid changes ended on City News. With only Field One and City News marked as favourites, Next skipped Alpine and the list contained just those two stations. Locking the controls hid the list. Unlock restored it. The landscape controls changed stations, and closing in landscape returned to the portrait guide with the new station selected.

In **01 Match**, XCTest repeatedly found the combined programme announcement extending over Close, even though the visible rows were separate. Waiting for the transition did not fix it. The title now has its own accessibility container. The [live TV test](../Tests/PlayerUITests/PlayerUITests.swift) checks that the title starts below Close, that the controls remain hittable after six seconds and that closing after the switch to Alpine restores the guide. The test passed. The visible layout is unchanged.

The [portrait walkthrough](../docs/SIMULATORS.md#measure-startup-and-try-the-controls), channel swipes and German live controls also passed under XCTest. These runs covered a missing schedule, pause, both full screen actions, simulated device rotation and returning to the selected guide row.

### Simulator review of denied rotation

The revised D path on 01 used the app’s actual rotation request and refusal handler on an iPhone 17 Pro simulator with iOS 27.3. A separate local build allowed portrait only in its application property list. The app sources matched the combined player and filter build. No rotation setting in the shipping project changed.

The simulator declined the request while playing and again while paused in both app languages. The system launch language was reversed each time. The [German alert](native/portrait-check-denied-de.png) and [English alert](native/portrait-check-denied-en.png) offered OK. All four dismissals kept Field One selected, its prior play or pause state, the [portrait controls](native/portrait-check-recovered.png) and a usable Full Screen action. Closing returned to Field One in the guide. The four checks took 44.7 seconds.

With the normal orientation settings the list test passed in 29.0 seconds. A paused station without listings entered landscape on request and returned paused. Ordinary simulated rotation still worked. After another channel change and Close, [Alpine was selected in the guide](native/portrait-check-back.png). The portrait-only test exercises a refusal from the system. The physical orientation lock remains untested.

### Remaining checks

Check cancellation. Verify long labels inside the player, retry button contrast, VoiceOver order and Reduce Motion. Test system orientation lock on hardware. No uncoached viewer has tried this path yet. Record the first wrong turn during the alpha walkthrough.
