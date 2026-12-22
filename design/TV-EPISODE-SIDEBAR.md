# Apple TV episode sidebar

**Review open · #43** · tvOS remote interaction. The touch, desktop and CarPlay interfaces use separate navigation or system controls.

## Before implementation

Start at 08 after opening Episodes. The old centred sheet hides the action. Keep the playing row visibly marked while moving to 10 or choosing a season (09 and 25). Back closes the panel with time intact. Confirm another episode to reach load, cancel, failure and retry (11–13). Missing artwork needs no reserved thumbnail. Empty results (22) retain an exit. Use a trailing panel for the Siri Remote, with native buttons and one target per row. Keep the channel list unchanged.

Open the local editable `design/TV Remote and Home.figcraft` in Present. Enter represents Select, Escape represents Back and the arrow keys move between illustrated states. N advances, F simulates failure and E shows empty results where linked. The first Home draft highlighted two actions. Only the active one remains highlighted. Four scripted Present walks covered all 30 frames in 70 steps with 210 saved links checked. Key paths model focus and time. The native app owns menu layout, network requests and actual playback.

The local libraries contain no tvOS kit. The drawings use original controls and the fictional still from the [Seeufer study](TV-EPISODE-ACTIONS.md#walkthrough). Keep the editable file local. See [design sources and limits](README.md#design-sources-and-limits).

| Before · simulator | FigCraft · 08 |
| --- | --- |
| ![Starting point](native/tv-episode-sidebar-before.jpg) | ![Proposed state](previews/tv-episode-sidebar.jpg) |

## Native review

The simulated remote opened the trailing panel on the playing episode, moved to the next row and returned. Back returned to More with playback advancing. Selecting the second season, moving down and pressing Select started the first episode there. The playing symbol and elapsed bar remain independent of focus. Five full episodes and part of the next fit with the season menu, including a wrapped title. The revised transport hides behind the panel when tested together. Without the transport revision the list button is the entry point. The sidebar reuses the TV row style to coordinate the playing symbol and progress contrast. A failed manual switch initially closed the video on Back. Reusing the existing pending transition restored playback at 19.49 seconds in the simulator. The original episode was left unfinished. Verify retry and cancellation on hardware before closing the review.

[Current episode](native/tv-episode-sidebar-1.jpg) · [Next row](native/tv-episode-sidebar-2.jpg) · [Season](native/tv-episode-sidebar-3.jpg) · [Return to More](native/tv-episode-sidebar-4.jpg) · [New episode](native/tv-episode-sidebar-5.jpg) · [Failure](native/tv-episode-sidebar-6.jpg) · [Restored playback](native/tv-episode-sidebar-7.jpg)

| FigCraft | Simulator |
| --- | --- |
| ![Design](previews/tv-episode-sidebar.jpg) | ![Native](native/tv-episode-sidebar-1.jpg) |

The AVPlayer debug build for the tvOS 27.2 simulator used `SWIFT_EMIT_LOC_STRINGS=YES`. Standalone localization check · 1174 entries, 136 dynamic keys, 804 compiler keys. The combined walkthrough used a disposable Apple TV 4K simulator, a local XCUITest harness and fictional loopback sources. App language and system language were set to opposite English and German values. Artwork and provider titles are fixture data.

The combined Swift run included 269 core and 8 playback tests with 21 fixture skips covering catalogue and server round trips, HTTP limits, session recovery, local playback, live relay and mpv. Documentation and catalogue checks passed. The simulator captures demonstrate individual steps. The system appearance, text size and contrast simulator commands reported unsupported on this TV runtime. The app uses a dark stage. The physical remote, mpv playback on a TV, bright scenes at viewing distance, VoiceOver order, system text size, contrast, reduced motion and an uncoached walkthrough remain open. No participant observation or distribution build is claimed.
