# Apple TV playback controls

**Review open · #42** · tvOS remote interaction. The touch, desktop and CarPlay interfaces use separate navigation or system controls.

## Before implementation

Start at 05 with controls hidden. Select once to reveal 06 and focus Play/Pause. Verify pause, resume, ten seconds either way and reopening after fade (26–28). The direct track button opens 14. More opens 07, includes Episodes and lets the viewer opt into the finish clock (15). Back from a choice restores its launcher. The initial capture shows AVKit paused with no highlighted playback button. Use SwiftUI glass circles over the picture, with native focus and a separate progress line. Use the same positions across video engines. Keep channel switching available.

Open the local editable `design/TV Remote and Home.figcraft` in Present. Enter represents Select, Escape represents Back and the arrow keys move between illustrated states. N advances, F simulates failure and E shows empty results where linked. The first Home draft highlighted two actions. Only the active one remains highlighted. Four scripted Present walks covered all 30 frames in 70 steps with 210 saved links checked. Key paths model focus and time. The native app owns menu layout, network requests and actual playback.

The local libraries contain no tvOS kit. The drawings use original controls and the fictional still from the [Seeufer study](TV-EPISODE-ACTIONS.md#walkthrough). Keep the editable file local. See [design sources and limits](README.md#design-sources-and-limits).

| Before · simulator | FigCraft · 06 |
| --- | --- |
| ![Starting point](native/tv-transport-before.jpg) | ![Proposed state](previews/tv-transport.jpg) |

## Native review

Select on an unmarked picture revealed the controls with Play/Pause focused and playback continuing. A second press paused. The centre has no black plate and the bottom gradient runs to the edges. Earlier experiments highlighted the invisible picture button and left the first More row unfocused. A clear focusable surface and explicit initial focus fixed those problems. The running clock is isolated from the list. The captured selection stayed on Episodes beyond the four-second fade, then moved down and up. Inspect high-frame-rate flicker and the physical clickpad separately. XCTest reports focus on the list cell containing the button. The regression test now queries that cell. Back from Episodes initially returned to Close or Play/Pause. Moving the default focus to the entire player restored More. The simulated remote paused and stepped from 15.65 seconds to 25.65 and back. It opened Audio & Subtitles and enabled then disabled the finish time. The large-text test exposed a clipped German sheet title and an untranslated Off option. The sheet now uses Tracks and localizes the Off row. Playback Settings contains the episode options. The audio button remains visible. The finish clock starts off.

[Select](native/tv-transport-1.jpg) · [More](native/tv-transport-2.jpg) · [After five seconds](native/tv-transport-3.jpg) · [Next choice](native/tv-transport-4.jpg) · [Back from Episodes](native/tv-transport-5.jpg) · [Pause](native/tv-transport-6.jpg) · [Clock on](native/tv-transport-7.jpg) · [Tracks](native/tv-transport-8.jpg)

| FigCraft | Simulator |
| --- | --- |
| ![Design](previews/tv-transport.jpg) | ![Native](native/tv-transport-1.jpg) |

The AVPlayer debug build for the tvOS 27.2 simulator used `SWIFT_EMIT_LOC_STRINGS=YES`. Standalone localization check · 1176 entries, 136 dynamic keys, 805 compiler keys. The combined walkthrough used a disposable Apple TV 4K simulator, a local XCUITest harness and fictional loopback sources. App language and system language were set to opposite English and German values. Artwork and provider titles are fixture data.

The combined Swift run included 269 core and 8 playback tests with 21 fixture skips covering catalogue and server round trips, HTTP limits, session recovery, local playback, live relay and mpv. Documentation and catalogue checks passed. The simulator captures demonstrate individual steps. The system appearance, text size and contrast simulator commands reported unsupported on this TV runtime. The app uses a dark stage. The physical remote, mpv playback on a TV, bright scenes at viewing distance, VoiceOver order, system text size, contrast, reduced motion and an uncoached walkthrough remain open. No participant observation or distribution build is claimed.
