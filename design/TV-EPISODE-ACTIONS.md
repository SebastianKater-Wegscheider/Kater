# Episode controls on Apple TV

**Implementation review open · 20 December 2026.** A viewer could not find a way to skip the recap or intro and move to the next episode when the credits started. This study covers the Siri Remote and the full-screen tvOS player. The phone, tablet and Mac have different input and transport controls. CarPlay uses system playback surfaces. Keep the existing preferences on all platforms.

[Compare the four screens](previews/tv-episodes.jpg) · [Design sources and limits](README.md#design-sources-and-limits)

**Selected for tvOS · [A, the single button](previews/tv-episode-next.jpg).** The viewer chose this version for the next design pass. Keep B as a comparison only. Show “Nächste Folge” as soon as the final credits are confirmed and there is a following episode. Keep the existing transport fallback when the timing is unknown.

Before implementing A, we replayed the nine Present paths below, including loading, Back and retry, and checked the existing simulator captures. Use one native button in a stable position through the transition from manual advance to countdown. Keep Cancel beside it only during autoplay. A queue entry that is a movie uses “Play Next”. With no marker, show the manual action only in the transport.

## Starting point

- **Settings → Playback → Episodes** offers Off, Manual and Automatic separately for the intro, recap and credits. Manual is the default, with migration for the earlier automatic intro setting. The player’s More menu also includes these choices. See [settings](../Sources/MediaPlayer/Watching.swift) and the [guide](../docs/GUIDE.md#episode-playback).
- [Playback](../Sources/MediaPlayer/Playback.swift) needs valid timings for the selected version. Jellyfin can supply Intro, Recap and Outro. A bounded Intro or Opening Credits chapter and a suitable final credits chapter can fill gaps. Recap needs its own segment. Optional community lookups request missing intro and outro timings only and always require confirmation. See [marker rules](../Sources/MediaCore/Discovery.swift).
- [The player](../Sources/MediaPlayer/NowPlaying.swift) moves the skip button from the upper controls into the lower right as controls fade. With a successor, the upper controls can show an icon for Next Episode during a marked outro or in the last 30 seconds of a title longer than 30 seconds. That icon disappears with the controls. With autoplay enabled, a countdown can replace it during terminal credits. Manual credits count down near the end, normally in the last ten seconds at normal speed. Automatic credits start the countdown at the final marker. Without a qualifying marker, autoplay waits for the end card.

## Task and acceptance criteria

Start in episode 1 of the fictional series *Seeufer* with the controls hidden. Skip the recap, watch the new scene before the theme, skip the theme and start episode 2 as soon as the final credits begin. Repeat while choosing to watch the credits. Return to the episode list with the current episode focused.

| Current simulator | Proposed FigCraft study | Acceptance |
| --- | --- | --- |
| [Recap](native/tv-episode-recap.png) · [Intro](native/tv-episode-intro.png) | [Recap with captions](previews/tv-episode-recap.jpg) · [Intro](previews/tv-episode-intro.jpg) | One Select jumps to the end of just that segment and continues playing. Keep the action clear of captions. Never skip the new scene between the two markers. |
| [No marker, controls hidden](native/tv-episode-hidden.png) · [Paused with 17 seconds left](native/tv-episode-no-marker.png) | [Controls in the final 30 seconds](previews/tv-episode-controls.jpg) | Show a labelled manual action when the viewer opens the controls. Avoid guessing where dialogue ends. No early countdown. |
| [Final credits](native/tv-episode-outro.png) · [Controls shown](native/tv-episode-outro-controls.png) | [A · Button](previews/tv-episode-next.jpg) · [B · Title](previews/tv-episode-title.jpg) | Show A even with autoplay off. Keep the video full size and avoid revealing the next title. |
| An outro with more footage | [Skip to the extra scene](previews/tv-episode-scene.jpg) | Offer only Skip Credits until the scene has played. A finale with no successor offers no next episode. |
| Autoplay enabled | [Countdown and cancellation](previews/tv-episode-autoplay.jpg) | Keep the existing clock and limits. Back or Cancel stops this transition. Pausing pauses the clock. No countdown with VoiceOver. |

Use the native focused button appearance. Only request focus over an otherwise idle picture. Preserve the active focus in the timeline, track menu or another control. Play/Pause remains independent. Back first dismisses a visible prompt for the current segment, then returns to the launching selection. On failure, Retry and Back must preserve the outgoing episode and position. Only a successful handoff from confirmed terminal credits should finish it. Keep an explicit queue ahead of series order and label it for its actual destination. Retain all Off settings. The unmarked fallback remains available through the transport.

## Checking a Jellyfin source

Use a season of the same edition for the first check. [Jellyfin media segments](https://jellyfin.org/docs/general/server/metadata/media-segments/) store typed ranges independently of the files. If the chapters are only numbered, try [Intro Skipper](https://github.com/intro-skipper/intro-skipper/wiki/Installation). Compare recurring theme audio across episodes and inspect credits boundaries. Check the [season timestamps](https://github.com/intro-skipper/intro-skipper/wiki/Settings-%E2%80%90-Timestamps) for a recap separately. A gap between the recap and theme must remain playable. Check an episode with more footage after the credits before enabling automatic actions.

Compare the saved ranges with the response from `GET /MediaSegments/{itemId}` for the same episode and the actual player position. Missing data, a different edition and a visible button without focus require different fixes. The [TheIntroDB server plugin](https://github.com/TheIntroDB/jellyfin-plugin) can supply community recap ranges. Direct Kater community lookups currently cover intro and outro only. Start with manual actions when testing third-party timings.

## Walkthrough

Open the local editable `design/TV Episode Actions.figcraft` in FigCraft 0.20.0 and choose **Present**. The local companion `design/.local/TV-Episode-Actions.html` lets reviewers click the same frames, compare A and B, and inspect simulator captures. Enter stands in for Select, Escape for Back, and N advances the fictional timeline. No streaming or server connection is needed. The timer is a fixed example. The additional keys below are review shortcuts.

| Start | Try |
| --- | --- |
| 00 Rückblick | Follow 01 → 02 → 03 → 04. Try Escape at 00 and 02 for uninterrupted playback in 23 and 24. |
| 04 Abspann A or 19 Abspann B | Compare A and B. Select → 05 → 06, then Back → 09. Move between episodes with Up and Down. Dismiss the prompt into 07 and reopen controls at 20. |
| 11 Keine Zeitmarken | Open 12, then return to 11. Compare with 13 → 14, where the credits end before the last scene. Try Back at 13 and continue via 25. |
| 15 Serienfinale | Finish at 22 with episode 2 selected. |
| 16 Autoplay | Move left to 17, right to 16. Cancel to 18 or let the clock expire with N. |
| 10 Verbindung getrennt | Move right to 21, back left to Retry. At 05 use F to simulate a failure, cancel to 07 or allow loading to finish. |

The local libraries contain iOS, iPadOS and macOS resources. The TV examples use original focus drawings and fictional stills. The built-in image generator produced a diptych of an Austrian lakeside village and a fictional ferry operator. The original and prompt stay in the local workspace. The FigCraft file embeds them. The text, controls and interaction targets remain editable. Keep the working file local.

## Evidence and limits

- FigCraft CLI Present opened all 26 frames. A graph check verified 113 interaction destinations, reachability and a route back from each frame. Nine scripted walkthroughs opened 67 frame states, checking each transition against the saved links. The first review found insufficient icon spacing, two missing click targets for episode 1 and a Back path that could bypass the extra scene. All three are revised. These checks simulate focus and time.
- Nine focused Swift tests passed covering segment bounds, chapters, one-shot skips, preferences, community data and countdown policy. The tvOS Debug build used `SWIFT_EMIT_LOC_STRINGS=YES`. The localization check found 1,010 catalog entries, 125 dynamic keys and 690 compiler keys.
- **Simulator, current player.** A disposable Apple TV 4K simulator running tvOS 27.2 used English system settings and German app copy. A local harness seeded two episodes and opened a muted 90-second AVPlayer clip via a loopback Jellyfin fixture. The app’s playback and control files were unchanged. The first setup lacked a playback journal. After adding it to the fixture, two XCUITest runs recorded the current states. Solid colours identify portions of the test video.
- **Remote observations.** The [recap](native/tv-episode-recap.png) received focus. One Select near a marker boundary left the player paused at 00:25. The repeat during the recap succeeded and playback continued through the [intro](native/tv-episode-intro.png). At the sampled times the intro and [credits](native/tv-episode-outro.png) actions were visible but lacked focus. [Pause during the credits](native/tv-episode-outro-controls.png) showed both the skip label and the next icon. The accessibility query later returned “Nächste Folge in 10” without focus. The concurrent screenshot still showed the prior frame, so the visual countdown remains unverified. With markers removed, Pause exposed the next icon with 17 seconds left. The hidden controls exposed neither action. These observations explain a discovery risk. They cannot establish the cause on a particular server, file or physical TV.
- **Prototype only.** An isolated Chromium run exercised the keyboard and click paths in the German review page, including cancellation, switching A/B, the extra scene and recovery.

## Review of A in Kater

The tvOS player now uses a native glass button, the system focus effect and SF Symbols. The picture stays full size. The native button fits its label, so “Nächste Folge” is slightly narrower than the fixed width in frame 04. Its trailing and bottom edges line up with the prototype. The control moves above the timeline when it is open and reserves more space when captions are selected. No custom focus drawing is used. Kater requests focus when the controls have faded and VoiceOver is off.

| Before | FigCraft | Simulator with A |
| --- | --- | --- |
| [Recap](native/tv-episode-recap.png) | [00](previews/tv-episode-recap.jpg) | [Recap](native/tv-episode-recap-after.png) |
| [Intro](native/tv-episode-intro.png) | [02](previews/tv-episode-intro.jpg) | [Intro](native/tv-episode-intro-after.png) |
| [Credits](native/tv-episode-outro.png) | [04](previews/tv-episode-next.jpg) | [Next Episode](native/tv-episode-outro-after.png) · [Reopened controls](native/tv-episode-reopen-after.png) |
| [Unmarked](native/tv-episode-no-marker.png) | [12](previews/tv-episode-controls.jpg) | [English transport](native/tv-episode-missing-after.png) |
| [Earlier controls](native/tv-episode-outro-controls.png) | [16](previews/tv-episode-autoplay.jpg) | [Paused countdown](native/tv-episode-paused-after.png) |

The same fictional clip ran with the changed player in a disposable tvOS 27.2 Apple TV 4K simulator. XCUITest launched German with English system language arguments and English with German system language arguments. On the first pass the remote focused all three actions with autoplay off. One Select per marker sought to 00:23 and 00:51, preserving the intervening scene. The fixture received a single stop at 01:30 after opening the successor, then a play at 00:00. With no markers, “Next Episode” appeared in the transport and disappeared when the controls faded. The second pass checked dismissal, reopening and a paused countdown. Its short extra-scene marker ended while XCUITest was waiting for focus. The fixture was revised to give the remote more time.

Eleven focused Swift tests passed, including a marker truncated to whole milliseconds, no successor, an extra scene, the 30-second fallback and the existing preference and autoplay tests. The tvOS Debug AVPlayer build used `SWIFT_EMIT_LOC_STRINGS=YES`. The localization check found 1,018 entries, 125 dynamic keys and 691 compiler keys. Kater applies the server skip preferences to markers delivered by Jellyfin, including timings obtained through a server plugin. Check third-party timings against the edition in Manual mode first.

**Open checks.** The revised run lost the UI test runner before it connected. On a separate simulator, a retry without rebuilding reached playback setup but XCTest lost the app process during launch. The extra scene has policy coverage only. The failed handoff and return path still need a native walkthrough. Back dismissed the timer, but focus on the separate Cancel button was inconclusive. Verify both focus directions, repeated Select, scrubbing, track focus, return to the launching selection, queue order, retry, a cancelled load and server-side progress reconciliation. Compare AVPlayer and mpv on hardware, including an actual stream, long captions, bright scenes, large text, increased contrast, VoiceOver and reduced motion. No uncoached viewer walkthrough has taken place. Record the first wrong turn when a viewer tries A from the sofa.
