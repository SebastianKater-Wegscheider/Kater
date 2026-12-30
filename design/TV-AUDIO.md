# Background listening on Apple TV

**Review open · #49** · tvOS. Mobile, desktop and CarPlay have separate system surfaces, settings or listening controls.

## Before implementation

Start at the full player (09). Press Back to browse (10), focus the compact control (11), reopen the book, pause (26) and stop explicitly (12). Compare the position after leaving the app (15). Include startup, cancellation and retry (13–14). The previous Back path stopped audio. Keep playback independent of presentation. Retain the native full-screen controls and reuse remote Play/Pause while browsing. No history is sent to Top Shelf.

Open the local editable `design/TV Shelf Audio and Settings.figcraft` in Present. Three linked walks cover the 28 frames. Select opens a choice and Escape models Back. Arrows, scenario keys and clickable rows model alternative states. The app supplies real focus, playback, connections and system requests. The local libraries contain no tvOS kit. The drawings are original and reuse the fictional [Seeufer study](TV-EPISODE-ACTIONS.md#walkthrough). Keep the editable file local. See [design sources and limits](README.md#design-sources-and-limits).

| Before · simulator | FigCraft · 11 |
| --- | --- |
| ![Starting point](native/tv-audio-before.jpg) | ![Proposed state](previews/tv-audio.jpg) |

## Native review

Back previously stopped the session in two places. It now minimises to a compact player with a cover, title, elapsed time, play or pause and stop. The active book stays with the current profile. Starting a video or changing profiles still ends the session. The development target uses a TV property list with the audio background mode. The simulator app bundle contained that mode. The distribution target keeps its existing property list. The background check below applies only to the development app. Signing and deployment are unchanged.

The simulator opened a fictional series, minimised it and advanced from 1:38 while browsing. Down focused the compact row. Select reopened the same recording at 1:49. The remote paused and resumed playback. Leaving the app for seven seconds and returning advanced the position from 1:51 to 2:01 including transition time. The fixture received progress in the same session until explicit Stop at 2:04. The revised bar also exposes pause and stop directly to avoid a detour through the full player. Verify sound output, interruptions, sleep, route changes and other apps taking over the audio session on hardware.

[Minimised](native/tv-audio-1.jpg) · [Full player](native/tv-audio-2.jpg) · [Reopened](native/tv-audio-3.jpg) · [Paused](native/tv-audio-4.jpg) · [Resumed](native/tv-audio-5.jpg) · [After Home](native/tv-audio-6.jpg) · [Stop](native/tv-audio-7.jpg) · [Stopped](native/tv-audio-8.jpg)

| FigCraft | Simulator |
| --- | --- |
| ![Design](previews/tv-audio.jpg) | ![Native](native/tv-audio-1.jpg) |

FigCraft Present covered 65 steps across 28 frames. Checked 171 links. The standalone tvOS 27.2 AVPlayer build for testing used `SWIFT_EMIT_LOC_STRINGS=YES` and passed localization checks (1174 entries, 136 dynamic keys, 803 compiler keys). Combined tests on a disposable Apple TV 4K simulator used a local XCUITest harness and fictional loopback sources. English and German app languages ran against the other system language. The combined Swift suites reported 270 core and 8 playback tests with 21 fixture skips covering catalogue and server round trips, HTTP limits, session recovery, local playback, live relay and mpv. Documentation and catalogue checks passed.

The app uses a dark stage. The simulator reported unsupported for system appearance, text size and contrast overrides. Larger system text, contrast, reduced motion, VoiceOver order, physical remote operation, viewing distance and an uncoached walkthrough remain open. No signed release or upload.
