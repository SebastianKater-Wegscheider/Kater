# Intro and credits on Apple TV

**Review open · #41** · tvOS remote interaction. The touch, desktop and CarPlay interfaces use separate navigation or system controls.

## Before implementation

Start at 16, skip a marked intro and reach 17. On a finale, let Select finish confirmed credits even with no successor. Back dismisses the prompt. With a successor keep Next Episode. Compare the [original prompt walkthrough](TV-EPISODE-ACTIONS.md), especially frames 02, 04, 11–15 and 16. The original 26 frames passed another 67 Present steps on nine paths. Keep gaps, extra scenes, disabled preferences and missing markers separate. A confirmed terminal skip replaces the earlier no-action finale. The baseline shows a valid recap. The original provider response is unknown.

Open the local editable `design/TV Remote and Home.figcraft` in Present. Enter represents Select, Escape represents Back and the arrow keys move between illustrated states. N advances, F simulates failure and E shows empty results where linked. The first Home draft highlighted two actions. Only the active one remains highlighted. Four scripted Present walks covered all 30 frames in 70 steps with 210 saved links checked. Key paths model focus and time. The native app owns menu layout, network requests and actual playback.

The local libraries contain no tvOS kit. The drawings use original controls and the fictional still from the [Seeufer study](TV-EPISODE-ACTIONS.md#walkthrough). Keep the editable file local. See [design sources and limits](README.md#design-sources-and-limits).

| Before · simulator | FigCraft · 17 |
| --- | --- |
| ![Starting point](native/tv-markers-before.jpg) | ![Proposed state](previews/tv-markers.jpg) |

## Native review

A fictional Jellyfin finale had an incomplete recap between two valid ranges. The remote selected Skip Intro, resumed at 00:53 and then selected Skip Credits. The server received the final stop at 01:30. English and German both showed the two prompts. A second check sent a recap for a different item and returned only the matching intro and credits from the connected server's older Intro Skipper endpoint. The app does not infer a recap from chapters or the plugin fallback. It checks supplied item IDs. A server may still misclassify footage on the correct item. The original episode's metadata was unavailable.

The shared decoder and chapter matching apply to other clients of MediaCore too. The new plugin request and terminal action are TV-specific. See the [10.10 response](https://github.com/intro-skipper/intro-skipper/blob/10.10/IntroSkipper/Data/Intro.cs) and [10.11 response](https://github.com/intro-skipper/intro-skipper/blob/10.11/IntroSkipper/Data/Segment.cs). The fallback contacts only the connected Jellyfin source, uses seconds, fills missing enabled types and rejects overlaps. A separate service still requires opt-in.

[Intro](native/tv-markers-1.jpg) · [Final credits](native/tv-markers-2.jpg) · [Plugin intro](native/tv-markers-3.jpg) · [Plugin credits](native/tv-markers-4.jpg)

| FigCraft | Simulator |
| --- | --- |
| ![Design](previews/tv-markers.jpg) | ![Native](native/tv-markers-1.jpg) |

The AVPlayer debug build for the tvOS 27.2 simulator used `SWIFT_EMIT_LOC_STRINGS=YES`. Standalone localization check · 1174 entries, 136 dynamic keys, 803 compiler keys. The combined walkthrough used a disposable Apple TV 4K simulator, a local XCUITest harness and fictional loopback sources. App language and system language were set to opposite English and German values. Artwork and provider titles are fixture data.

The combined Swift run included 269 core and 8 playback tests with 21 fixture skips. Documentation and catalogue checks passed. The simulator captures demonstrate individual steps. The physical remote, mpv playback on a TV, bright scenes at viewing distance, VoiceOver order, large text, contrast, reduced motion and an uncoached walkthrough remain open. No participant observation or distribution build is claimed.
