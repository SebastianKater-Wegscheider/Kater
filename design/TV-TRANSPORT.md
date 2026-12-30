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

## Select while controls fade

The viewer wants to see the elapsed time without interrupting the episode. Start with a playing episode and no transport. Select should reveal the controls with Pause focused. A deliberate second Select should pause, and another should resume. The first press should work the same way when the outgoing controls have just started to fade. A German simulator run showed Play at 19:49 before opening More. The next fresh run advanced from 19:54 to 19:55 in German and from 20:01 to 20:02 in English before the deliberate pause.

Open the editable local `design/TV First Select.figcraft` in FigCraft 0.18.1. Start at EN 00 Picture or DE 00 Film. Enter or a click at the centre models Select. Space or the upper edge advances the fade. Present covered 56 transitions across 12 frames with the keyboard and pointer. At 03, Select returns to 05 with Pause focused. Waiting instead returns to the picture. The times illustrate the intended order. The running app and remote determine the actual timing.

On the tvOS 27.3 simulator, a timing probe sent Select as soon as the transport left the accessibility hierarchy. The outgoing Play/Pause button still received six presses early in the 180 ms transition. The clock stopped on each attempt. A later press was lost entirely. Moving focus to the clear surface as soon as it appears keeps the existing visual fade while taking the old button out of the input path. In a repeat run all eight presses, measured roughly 33 to 464 ms after controls began disappearing, reached the picture and left playback running. These timings describe one synthetic episode in a simulator.

| First Select before the fix | FigCraft · DE 05 | First Select after the fix |
| --- | --- | --- |
| ![Play focused on an unexpectedly paused episode](native/tv-select-before.png) | ![Pause focused while the episode plays](previews/tv-select.png) | ![The centre button shows Pause](native/tv-select.png) |

The separate runs start at different positions in the generated episode. The [reveal check](../docs/SIMULATORS.md#discovery-playback-and-scale) compares two clock readings after the first Select within each launch. It then presses Select again and checks that the clock stops. The native controls keep the system symbols, focus highlight and transparency over the moving picture.

The uninstrumented simulator check passed on two consecutive launches of the same installed AVPlayer build. With the app in German and the system language in English, the first Select revealed Pause at 18:47. The next Select paused at 18:49. After returning Home, the English launch with a German system language revealed Pause at 18:55 and paused at 18:56. Each stopped clock stayed still for the next 1.5 seconds.

## Sleep Timer in More

The viewer wants to find the sleep timer during an episode, inspect its options and leave without changing the schedule. Start with More focused. Select opens the list. Move down to Sleep Timer, select it and press Back twice. The first Back should restore focus to the timer. The second should return to More with the episode still playing.

The [existing simulator capture](native/tv-transport-2.jpg) shows the title in the list. In earlier accessibility queries the button's label was empty and only its child named the action. The button should expose the same title as the screen, “Sleep Timer” in English and “Einschlaftimer” in German, even when the system uses the other language. Keep the native menu, focus order and timer choices. This review covers the Apple TV remote. Other platforms use separate playback controls.

Open the editable local `design/TV Sleep Timer.figcraft` in FigCraft 0.18.1. Start at EN 00 More or DE 00 Mehr. The initial prototype used the earlier episode without subtitles. The tvOS 27.3 baseline exposed an extra subtitle action and put the native menu just above the timer. The revised prototype includes both details. In both languages the baseline button returned an empty label with the correct title on its child.

Present covered 56 transitions across 20 frames using both clickable rows and keyboard controls. After correcting the arrow triggers, Up and Down moved focus in both directions. Enter opened the list and the timer. Escape returned from [09](previews/tv-sleep-choices.png) to [07](previews/tv-sleep.png) and from 07 to 00. The picture to the left also acts as Back in the walkthrough. The test stops at inspecting and cancelling the menu. The native app owns playback and scheduling.

| Before in Simulator | FigCraft | After in Simulator |
| --- | --- | --- |
| ![Timer focus before the label change](native/tv-sleep-before.png) | ![Focus on the timer](previews/tv-sleep.png) | ![Focus with an accessible title](native/tv-sleep.png) |
| The native choices are unchanged. | ![Timer menu with Off focused](previews/tv-sleep-choices.png) | ![Open menu above the timer](native/tv-sleep-choices.png) |

The button now exposes its localised name directly. The [Sleep Timer check](../docs/SIMULATORS.md#discovery-playback-and-scale) passed on a fresh Apple TV 4K simulator with tvOS 27.3 at 1080p. The app ran in German with an English system language and then in English with German. Both titles fit. Back returned focus first to the timer and then to More. The final walkthrough uses the white highlight seen after the native menu settles. The AVPlayer build passed the compiler localisation check with 805 keys. These checks cover the accessibility hierarchy and remote focus. VoiceOver speech, viewing distance, a physical remote and the other accessibility checks above remain open.
