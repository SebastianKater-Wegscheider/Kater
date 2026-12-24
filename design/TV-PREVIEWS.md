# Movie and series previews on Apple TV

**Review open · #48** · tvOS. Mobile, desktop and CarPlay have separate system surfaces, settings or listening controls.

## Before implementation

Open Settings, Home & Search (02). Opt in with an eligible profile. Read the local result in 03, leave the app, highlight it in the first row (04), open a suggested title (05) or play it (06) and go Back. Try an empty catalogue (08), a protected profile (07) and unavailable storage (25). Turn it off again. The initial setting cannot distinguish no suggestions from a failed publication. Do not expose private titles by default. The system controls placement and refresh.

Open the local editable `design/TV Shelf Audio and Settings.figcraft` in Present. Three linked walks cover the 28 frames. Select opens a choice and Escape models Back. Arrows, scenario keys and clickable rows model alternative states. The app supplies real focus, playback, connections and system requests. The local libraries contain no tvOS kit. The drawings are original and reuse the fictional [Seeufer study](TV-EPISODE-ACTIONS.md#walkthrough). Keep the editable file local. See [design sources and limits](README.md#design-sources-and-limits).

| Before · simulator | FigCraft · 03 |
| --- | --- |
| ![Starting point](native/tv-previews-before.jpg) | ![Proposed state](previews/tv-previews.jpg) |

## Native review

Kater keeps Home Screen sharing off by default. The setting now reports the state of the saved preview, including profile restrictions, no eligible titles and storage failures. Previously an undated catalogue without recommendations or history could produce nothing. After the preferred rows, Kater considers movies and series in turn, retaining the existing account, profile and duplicate checks.

A simulator with one fictional saved source and no history, recommendations or addition dates published both a movie and a series in the app group with two nonempty JPEGs. Turning previews off removed the snapshot. In the combined simulator build, opening the saved movie link reached the details screen and the play link started playback. These checks used the links directly and did not exercise the system shelf itself. The large image in frame 04 is a placement sketch. The system owns the actual presentation. A published snapshot cannot guarantee visibility on a particular TV. Verify placement and refresh on hardware.

[Preview status](native/tv-previews-1.jpg) · [German](native/tv-previews-2.jpg) · [Details](native/tv-previews-3.jpg) · [Playback](native/tv-previews-4.jpg)

| FigCraft | Simulator |
| --- | --- |
| ![Design](previews/tv-previews.jpg) | ![Native](native/tv-previews-1.jpg) |

FigCraft Present covered 65 steps across 28 frames. Checked 171 links. The standalone tvOS 27.2 AVPlayer build for testing used `SWIFT_EMIT_LOC_STRINGS=YES` and passed localization checks (1180 entries, 136 dynamic keys, 808 compiler keys). Combined tests on a disposable Apple TV 4K simulator used a local XCUITest harness and fictional loopback sources. English and German app languages ran against the other system language. The combined Swift suites reported 270 core and 8 playback tests with 21 fixture skips covering catalogue and server round trips, HTTP limits, session recovery, local playback, live relay and mpv. Documentation and catalogue checks passed.

The app uses a dark stage. The simulator reported unsupported for system appearance, text size and contrast overrides. Larger system text, contrast, reduced motion, VoiceOver order, physical remote operation, viewing distance and an uncoached walkthrough remain open. No signed release or upload.
