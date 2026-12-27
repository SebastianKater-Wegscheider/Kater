# Apple TV episode sidebar

**Review open · #43** · tvOS remote interaction. The touch, desktop and CarPlay interfaces use separate navigation or system controls.

## Before implementation

Start at 08 after opening Episodes. The old centred sheet hides the action. Keep the playing row visibly marked while moving to 10 or choosing a season (09 and 25). Back closes the panel with time intact. Confirm another episode to reach load, cancel, failure and retry (11–13). Missing artwork needs no reserved thumbnail. Empty results (22) retain an exit. Use a trailing panel for the Siri Remote, with native buttons and one target per row. Keep the channel list unchanged.

Open the local editable `design/TV Remote and Home.figcraft` in Present. Enter represents Select, Escape represents Back and the arrow keys move between illustrated states. N advances, F simulates failure and E shows empty results where linked. The first Home draft highlighted two actions. Only the active one remains highlighted. Four scripted Present walks covered all 30 frames in 70 steps with 210 saved links checked. Key paths model focus and time. The native app owns menu layout, network requests and actual playback.

The local libraries contain no tvOS kit. The drawings use original controls and the fictional still from the [Seeufer study](TV-EPISODE-ACTIONS.md#walkthrough). Keep the editable file local. See [design sources and limits](README.md#design-sources-and-limits).

| Before · simulator | FigCraft · 08 |
| --- | --- |
| ![Starting point](native/tv-episode-sidebar-before.jpg) | ![Proposed state](previews/tv-episode-sidebar.jpg) |

## Season menu

The viewer wants to find a different season without switching the episode in progress. Start with the playing episode focused, move up to the season, inspect its choices and cancel. Reopen the menu, select Season 2, inspect its first episode, then switch back to Season 1. Back should dismiss the sidebar and restore the player. Keep the playing row marked and preserve progress. The menu button itself should expose the current season in the app language. The earlier capture of [Season 2](native/tv-episode-sidebar-3.jpg) shows why the choice needs to follow the selected season, even when playback belongs to another season.

Open the editable local `design/TV Season Menu.figcraft` in FigCraft 0.18.1. Start at EN 00 or DE 00 North Lake. In Present, click the controls or use Up, Down, Enter and Escape. The first version highlighted two transport controls on return. After limiting focus to Episodes, 64 transitions across 18 frames covered the two menus (02–03 and 06–07), cancellation, both season changes and Back to 08. The picture to the left also acts as Back. This walkthrough isolates the tvOS menu. The native player owns the actual duration and progress.

On the [German simulator before the change](native/tv-season-before.png), the button showed “Staffel 1” but exposed an empty name. Only a child in the accessibility hierarchy supplied the title. The button should name the selected season, preserve the native [menu choices](previews/tv-season-choices.png) and retain the distinction between the [current episode](previews/tv-season.png) and an episode the viewer finished earlier.

The first native pass with the button label restored exposed a second problem. With S1 E1 playing, Xcode reported both S1 E1 and the watched S1 E2 as selected. On switching to Season 2, the watched S2 E1 also reported selected even though the same video kept playing. The intended distinction is that only the episode in progress reports selection. A completed episode should say “Watched” or “Gesehen” and keep its checkmark. Moving focus or choosing a season should change neither status.

I repeated the same prebuilt simulator test with different watch histories on the generated Jellyfin server. The first row stayed focused and selected. S1 E2 reported selected when watched, unselected when marked unwatched, then selected again when marked watched. Its visible checkmark was the only change to its row. One later menu selection timed out in the last run, so the revised test waits for the actual season choice to appear and disappear. The row now exposes watch history through its accessibility value. The checkmark stays visible and has no separate accessibility role.

| FigCraft · German | Apple TV simulator · German |
| --- | --- |
| ![Season button](previews/tv-season.png) | ![Staffel 1 focused beside the playing and watched episodes](native/tv-season.png) |
| ![Season choices](previews/tv-season-choices.png) | ![Staffel 1 selected in the native menu](native/tv-season-choices.png) |

On tvOS 27.3, the native menu uses the system material. The [English second season](native/tv-season-second.png) shows how the checkmark changes contrast with focus. The playing symbol, progress bar and watch history come from the player. The test video uses generated colour bars.

`testRemoteSeason` passed on a fresh 1080p Apple TV 4K simulator with AVPlayer, first in German and then in English, each with the opposite system language. The button exposed both season names correctly. Back cancelled the first choice. Selecting Season 2 moved the list to S2 E1. Both completed episodes reported “Gesehen” or “Watched” without selection. Returning to Season 1 restored focus and selection to S1 E1. Back closed the sidebar. Xcode checked the accessibility properties, with spoken VoiceOver still pending.

The [simulator guide](../docs/SIMULATORS.md#discovery-playback-and-scale) also covers a failed episode change. In an earlier run of `testRemoteEpisodeRecovery`, Back restored the original episode within one percentage point of its saved progress. Try Again opened the second episode and the sidebar focused it. The failure is injected only in debug simulator builds with local fixtures. Both checks use a separate run and a single resumable episode. The tvOS 27.3 compiler check covered 1174 entries, 136 dynamic keys and 804 compiler keys.

## Native review

The simulated remote opened the trailing panel on the playing episode, moved to the next row and returned. Back returned to More with playback advancing. Selecting the second season, moving down and pressing Select started the first episode there. The playing symbol and elapsed bar remain independent of focus. Five full episodes and part of the next fit with the season menu, including a wrapped title. The revised transport hides behind the panel when tested together. Without the transport revision the list button is the entry point. The sidebar reuses the TV row style to coordinate the playing symbol and progress contrast. A failed manual switch initially closed the video on Back. Reusing the existing pending transition restored playback at 19.49 seconds in the simulator. The original episode was left unfinished. Verify retry and cancellation on hardware before closing the review.

[Current episode](native/tv-episode-sidebar-1.jpg) · [Next row](native/tv-episode-sidebar-2.jpg) · [Season](native/tv-episode-sidebar-3.jpg) · [Return to More](native/tv-episode-sidebar-4.jpg) · [New episode](native/tv-episode-sidebar-5.jpg) · [Failure](native/tv-episode-sidebar-6.jpg) · [Restored playback](native/tv-episode-sidebar-7.jpg)

| FigCraft | Simulator |
| --- | --- |
| ![Design](previews/tv-episode-sidebar.jpg) | ![Native](native/tv-episode-sidebar-1.jpg) |

The AVPlayer debug build for the tvOS 27.2 simulator used `SWIFT_EMIT_LOC_STRINGS=YES`. Standalone localization check · 1174 entries, 136 dynamic keys, 804 compiler keys. The combined walkthrough used a disposable Apple TV 4K simulator, a local XCUITest harness and fictional loopback sources. App language and system language were set to opposite English and German values. Artwork and provider titles are fixture data.

The combined Swift run included 269 core and 8 playback tests with 21 fixture skips covering catalogue and server round trips, HTTP limits, session recovery, local playback, live relay and mpv. Documentation and catalogue checks passed. The simulator captures demonstrate individual steps. The system appearance, text size and contrast simulator commands reported unsupported on this TV runtime. The app uses a dark stage. The physical remote, mpv playback on a TV, bright scenes at viewing distance, VoiceOver order, system text size, contrast, reduced motion and an uncoached walkthrough remain open. No participant observation or distribution build is claimed.
