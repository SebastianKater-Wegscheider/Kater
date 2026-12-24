# Settings on Apple TV

**Review open · #50** · tvOS. Mobile, desktop and CarPlay have separate system surfaces, settings or listening controls.

## Before implementation

Start at 00. Follow Playback, Home & Search (01), Language, Profiles, optional iCloud, Services & Privacy and Playback Report. Open Sources (16), distinguish saved connections from available providers, choose a connection and return. Include loading, cancel and retry (22, 23, 27). Restore focus to the launcher. Keep existing sign-in, privacy and destructive confirmations inside their destinations. The original columns mixed connection and preference types and repeated the page title. Use a single column of rows grouped by task and a native list for sources.

Open the local editable `design/TV Shelf Audio and Settings.figcraft` in Present. Three linked walks cover the 28 frames. Select opens a choice and Escape models Back. Arrows, scenario keys and clickable rows model alternative states. The app supplies real focus, playback, connections and system requests. The local libraries contain no tvOS kit. The drawings are original and reuse the fictional [Seeufer study](TV-EPISODE-ACTIONS.md#walkthrough). Keep the editable file local. See [design sources and limits](README.md#design-sources-and-limits).

| Before · simulator | FigCraft · 00 |
| --- | --- |
| ![Starting point](native/tv-settings-before.jpg) | ![Proposed state](previews/tv-settings.jpg) |

## Native review

The single column groups playback, Home and language together. Profiles and sources share a section with optional iCloud. Privacy and the playback report follow. The native source list separates media servers, live providers, audiobooks and folders. Saved connections retain their status. The report button now uses the same width as the other settings rows.

The standalone German simulator check used the fictional channel lineup, opened Home & Search and Sources, and returned to their buttons with Back. The combined check also reached the English settings layout. Verify the optional iCloud row with an entitled account and check the remaining sign-in, failure and report paths on hardware.

[Settings](native/tv-settings-1.jpg) · [Sources](native/tv-settings-2.jpg) · [English](native/tv-settings-3.jpg) · [Support](native/tv-settings-4.jpg)

| FigCraft | Simulator |
| --- | --- |
| ![Design](previews/tv-settings.jpg) | ![Native](native/tv-settings-1.jpg) |

FigCraft Present covered 65 steps across 28 frames. Checked 171 links. The standalone tvOS 27.2 AVPlayer build for testing used `SWIFT_EMIT_LOC_STRINGS=YES` and passed localization checks (1179 entries, 136 dynamic keys, 805 compiler keys). Combined tests on a disposable Apple TV 4K simulator used a local XCUITest harness and fictional loopback sources. English and German app languages ran against the other system language. The combined Swift suites reported 270 core and 8 playback tests with 21 fixture skips covering catalogue and server round trips, HTTP limits, session recovery, local playback, live relay and mpv. Documentation and catalogue checks passed.

The app uses a dark stage. The simulator reported unsupported for system appearance, text size and contrast overrides. Larger system text, contrast, reduced motion, VoiceOver order, physical remote operation, viewing distance and an uncoached walkthrough remain open. No signed release or upload.
