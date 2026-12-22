# Listening on Apple TV Home

**Review open · #45** · tvOS remote interaction. The touch, desktop and CarPlay interfaces use separate navigation or system controls.

## Before implementation

Start at 02. Resume the recording (04) or move right to All Audiobooks (03). Back returns to the row. Preserve the playing position. Compare [the old Home row](native/tv-listening-home.png) and the listening-only launch below. Reserve a square for a cover or headphones. Keep series, episode title and time left together, with one focus target for playback. Try 19–21 and 24 for missing artwork, no progress, retry and loading. Reuse the TV row style so progress, labels and symbols change contrast together.

Open the local editable `design/TV Remote and Home.figcraft` in Present. Enter represents Select, Escape represents Back and the arrow keys move between illustrated states. N advances, F simulates failure and E shows empty results where linked. The first Home draft highlighted two actions. Only the active one remains highlighted. Four scripted Present walks covered all 30 frames in 70 steps with 210 saved links checked. Key paths model focus and time. The native app owns menu layout, network requests and actual playback.

The local libraries contain no tvOS kit. The drawings use original controls and the fictional still from the [Seeufer study](TV-EPISODE-ACTIONS.md#walkthrough). Keep the editable file local. See [design sources and limits](README.md#design-sources-and-limits).

| Before · simulator | FigCraft · 02 |
| --- | --- |
| ![Starting point](native/tv-listening-card-before.jpg) | ![Proposed state](previews/tv-listening-card.jpg) |

## Native review

The new row uses the TV shelf heading, a 184-point square, a prominent episode title and the remaining time. A solid square is the fixture artwork. The series had over 200 episodes. Right focused All Audiobooks and Left returned to the cover card. Selecting All Audiobooks opened the shelf. Back restored the collection link. Selecting the recording resumed at the saved position and Back restored its focus. The combined launch test includes the Home focus change. The row can also be reached by choosing Home in the existing navigation.

[Listening](native/tv-listening-card-1.jpg) · [All Audiobooks](native/tv-listening-card-2.jpg) · [Shelf](native/tv-listening-card-3.jpg) · [Return](native/tv-listening-card-4.jpg) · [German](native/tv-listening-card-5.jpg) · [Resume](native/tv-listening-card-6.jpg) · [Back](native/tv-listening-card-7.jpg)

| FigCraft | Simulator |
| --- | --- |
| ![Design](previews/tv-listening-card.jpg) | ![Native](native/tv-listening-card-1.jpg) |

The AVPlayer debug build for the tvOS 27.2 simulator used `SWIFT_EMIT_LOC_STRINGS=YES`. Standalone localization check · 1174 entries, 136 dynamic keys, 803 compiler keys. The combined walkthrough used a disposable Apple TV 4K simulator, a local XCUITest harness and fictional loopback sources. App language and system language were set to opposite English and German values. Artwork and provider titles are fixture data.

The combined Swift run included 269 core and 8 playback tests with 21 fixture skips. Documentation and catalogue checks passed. The simulator captures demonstrate individual steps. The physical remote, mpv playback on a TV, bright scenes at viewing distance, VoiceOver order, large text, contrast, reduced motion and an uncoached walkthrough remain open. No participant observation or distribution build is claimed.
