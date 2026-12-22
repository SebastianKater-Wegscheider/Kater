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

Repeat [the iPhone test](../docs/SIMULATORS.md#measure-startup-and-try-the-controls) and compare the frames above with the running app. Check list scrolling, selection across rapid taps, a failed stream, retry and cancellation, favourites, swipe and lock. Check the same paused stream through both orientation buttons, switching in landscape, closing directly from landscape and normal device rotation. Verify English and German against the opposite device language, long labels, compact and wide layouts, light and dark appearance, larger Dynamic Type, increased contrast, VoiceOver order and Reduce Motion. Test system orientation lock on hardware. No uncoached viewer has tried this path yet. Record the first wrong turn during the alpha walkthrough.
