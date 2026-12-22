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
