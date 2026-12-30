# Apple TV launch focus

**Review open · #44** · tvOS remote interaction. The touch, desktop and CarPlay interfaces use separate navigation or system controls.

## Before implementation

Start at 00. The initial capture shows navigation open above a working Play action. Focus the Home content once, allow Back to reveal 01, then return to 00. Check 23 for empty content, listening alone at 02, nested Back and explicit launch destinations. Keep the system sidebar and first-run source choices.

Open the local editable `design/TV Remote and Home.figcraft` in Present. Enter represents Select, Escape represents Back and the arrow keys move between illustrated states. N advances, F simulates failure and E shows empty results where linked. The first Home draft highlighted two actions. Only the active one remains highlighted. Four scripted Present walks covered all 30 frames in 70 steps with 210 saved links checked. Key paths model focus and time. The native app owns menu layout, network requests and actual playback.

The local libraries contain no tvOS kit. The drawings use original controls and the fictional still from the [Seeufer study](TV-EPISODE-ACTIONS.md#walkthrough). Keep the editable file local. See [design sources and limits](README.md#design-sources-and-limits).

| Before · simulator | FigCraft · 00 |
| --- | --- |
| ![Starting point](native/tv-start-before.jpg) | ![Proposed state](previews/tv-start.jpg) |

## Native review

A cold launch with a saved catalogue focused Play, including when a refresh failed. Opening Details and pressing Back restored the details button. Another Back showed the system sidebar, then Right focused Play. A listening-only profile reached the recording. Back from All Audiobooks returned to that link and another Back opened navigation.

An empty Home with a failed refresh initially let Back return to the system. The Navigation button gives the remote a target when the profile has no Home content. A first-connection test encountered an existing listening account on the shared test simulator. With isolated app storage the six source forms, privacy and both focus directions passed. The simulator tests for launch without favourites, moving to settings and back and explicitly opening Live TV passed on this branch.

The first SwiftUI focus request and a toolbar visibility change both left the sidebar active. The revised app presents Home in a native navigation stack first, then mounts the system tabs on the first Back from the root. This can reset the initial Home scroll position when the sidebar first opens. Subsequent navigation uses the system tabs. The setup path and explicit Live TV launch use their own routes.

[Home](native/tv-start-1.jpg) · [Details](native/tv-start-2.jpg) · [Return](native/tv-start-3.jpg) · [Navigation](native/tv-start-4.jpg) · [Home again](native/tv-start-5.jpg) · [Listening only](native/tv-start-6.jpg) · [Empty source](native/tv-start-7.jpg) · [Back when offline](native/tv-start-8.jpg) · [No favourites](native/tv-start-9.jpg)

| FigCraft | Simulator |
| --- | --- |
| ![Design](previews/tv-start.jpg) | ![Native](native/tv-start-1.jpg) |

The AVPlayer debug build for the tvOS 27.2 simulator used `SWIFT_EMIT_LOC_STRINGS=YES`. Standalone localization check · 1175 entries, 136 dynamic keys, 805 compiler keys. The combined walkthrough used a disposable Apple TV 4K simulator, a local XCUITest harness and fictional loopback sources. App language and system language were set to opposite English and German values. Artwork and provider titles are fixture data.

The combined Swift run included 269 core and 8 playback tests with 21 fixture skips covering catalogue and server round trips, HTTP limits, session recovery, local playback, live relay and mpv. Documentation and catalogue checks passed. The simulator captures demonstrate individual steps. The system appearance, text size and contrast simulator commands reported unsupported on this TV runtime. The app uses a dark stage. The physical remote, mpv playback on a TV, bright scenes at viewing distance, VoiceOver order, system text size, contrast, reduced motion and an uncoached walkthrough remain open. No participant observation or distribution build is claimed.
