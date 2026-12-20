# Switching channels during live TV

**Review open.** See the [limits on Apple template content](README.md#design-sources-and-limits). Keep it inside eligible Apple UI mock-ups. The working file and UI kits stay local.

## Viewer task

Start in Live TV on Field One. Find Alpine Cup, see how far it has progressed and what follows it. Pass a slow station, reverse direction, try a channel without listings and recover from an unavailable stream. Close playback and find the selected station in the same list. Repeat from Favourites. The viewer should be able to do this with one hand and without reopening the guide between stations.

The existing preview disappears when the player starts opening a stream. The next and previous buttons disappear with it. The player can end up showing a spinner without a destination. In landscape the same pending station can also appear twice. Keep one place for the station throughout the change.

## Acceptance

- Show the destination immediately. Keep the current picture during a short burst of presses. An immediate reversal to the playing stream leaves it running. Stay inside the original list, wrap at both ends and leave the step controls out for a single station.
- Keep the same buttons available during tuning. Show programme progress and what follows when available. Skip missing data and give a replay its own title. Distinguish connecting from programme progress. Hide transient controls after playback settles.
- On Apple TV, try Up and Down with the controls hidden, then Select for controls. Keep the focused step button available for repeated Select. Preserve navigation in the controls, guide and audio timing panel. Back leaves the player.
- On iPhone and iPad, swipe up for the next channel or down for the previous one in the centre of the video. Keep touch alternatives visible with the transport. Leave the edges to brightness and volume, preserve lock and keep portrait controls outside the picture.
- On Mac use the existing configurable Up, Down and Last Channel shortcuts or click. Check reduced window width and keyboard repeat. Escape closes playback.
- A failed tune offers Back, explicit retry and a way to step past it. Closing cancels outstanding work. Only a successful tune enters history. Never prefetch another stream. The guide should return to the last committed selection.
- CarPlay keeps its existing system controls and audio handoff. No new gesture or view belongs on the car display. Shared transport changes also need a check with system media commands.

## FigCraft review before implementation

Open the local `design/Channel surfing.figcraft`. Choose **Present** from **00 Field One** on each of the iPhone, iPad, Mac and TV pages. The iPhone and iPad pages use the local iOS and iPadOS 27 kit. The Mac uses the macOS 27 window and toolbar resources. TV focus is drawn for this review. The match, scenery and schedule are fictional.

| Frames | Walkthrough and decision |
| --- | --- |
| 00 → 01 → 00 | Next, then Previous before tuning starts. Keep the match and its position. The preview replaces the existing station title so the old and new programme never compete. |
| 01 → 02 → 03 → 08 | Advance the simulated clock with Return. Keep the selected step on the right, with a second line for the current programme and one compact row for progress and the following show. Escape returns to Alpine. |
| 02 → 12 → 04 → 09 | Move on before Alpine loads. City News has no guide data. Keep the station, omit progress and restore that row on close. |
| 04 → 05 → 06 → 11 → 10 | Try Lakeside. Back returns to its row. Retry leads to a simulated recovery. Next skips the failed channel and wraps to Field One. |
| 13 → 14 → 15 ↔ 16 | H simulates controls fading. Up and Down represent the TV remote. Select the picture to reveal controls. The short station summary leaves transport and subtitles clear. |
| 17 ↔ 18 | S from 00 opens a single favourite. Only this station plays. No next or previous action. A returns to all channels. |

The headless Present pass opened every destination on each path and checked the links between steps. All 76 frames have a path to and from their start. The first handoff drawing used an ellipsis where Pause usually sits. It looked like another menu. The revised touch frames show a spinner in the same footprint during loading. The only additional input surfaces are the middle of the picture for a vertical swipe and the unfocused live picture for directional remote commands. Keep standard buttons for focus and assistive technology. Use the existing playback timers and respect Reduce Motion.

The pre-change Mac capture used the actual player in an offscreen window with a delayed local HLS response. Simulator checks use a separate copy of the pre-change sources. The headless pass checks frame entry and the navigation graph. It cannot verify system focus, timing or video.

## What changed in the player

The [old preview on Apple TV](native/tv-preview-before.png) put the new name above a second station title. When the request began, both disappeared. Now the destination takes over the same title as soon as the viewer steps. The channel mark, programme and progress change together. With no listings, [City News](native/tv-no-listings.png) keeps just its own mark and name. The programme bar measures elapsed airtime. The spinner belongs to the stream.

The first press starts a 220 ms interval. Each additional step restarts it. Going back within that interval preserves the original player item. Once a connection starts, another step cancels it. Choosing a specific channel or replay in the guide bypasses the delay. Playback uses a single stream. There can still be a gap in the picture while the new station opens.

The TV walkthrough exposed a focus problem when the native video controller was replaced. The picture now has its own focus target while the controls are hidden. The timeline keeps directional navigation when it is on screen. Select brings the controls back. Upper subtitles leave room for the station summary. The focused channel buttons stay at the right edge through loading.

## Comparing the same switch

The captures use a fictional local HLS fixture. Alpine responds slowly, City News has no guide data and Lakeside returns a missing stream. The drawings show the controls used for this task. The running app retains its existing system routes, channel browser and menus. The TV playback indicator comes from AVKit. Mac captures show SwiftUI content from an offscreen window, which omits video and some system materials.

| Player | Before | FigCraft 02 | During tuning |
| --- | --- | --- | --- |
| Apple TV | ![Cancel alone](native/tv-tuning-before.png) | ![TV design](previews/tv-tuning.png) | ![Next stays focused](native/tv-tuning.png) |
| Mac | ![Cancel alone](native/mac-tuning-before.png) | ![Mac design](previews/mac-tuning.png) | ![Alpine with connection status](native/mac-tuning.png) |
| iPad | ![Field One before stepping](native/ipad-surfing-before.png) | ![iPad design](previews/ipad-tuning.png) | ![Alpine without moving the controls](native/ipad-tuning.png) |
| iPhone | ![Step buttons missing](native/iphone-tuning-before.png) | ![Phone design](previews/iphone-tuning.png) | ![Step buttons during loading](native/iphone-tuning.png) |

The Mac playback check used German at 1050 × 660 and [English at 680 × 470](native/mac-surfing-narrow.png). An immediate reversal preserved the same AVPlayerItem. A slow station and a failed station stayed out of Last Channel. Skipping the failure wrapped to Field One. Closing during a pending switch cancelled it.

The iPad baseline captured Field One in landscape. The tap missed the handoff so the before image only documents the original title and controls. The new player kept the step buttons through Alpine, [City News without listings](native/iphone-no-listings.png) and the return to Alpine. The guide selected the same station on [iPad](native/ipad-surfing-return.png) and [iPhone](native/iphone-surfing-return.png).

The second Present pass kept the same 76 frames and 372 connections. It used the native placement of the phone title, removed the touch menu when the stream is loading and included the TV system spinner. The [long German title in landscape](native/ipad-surfing-wide.png) fits above the bottom inset.

| Recovery in FigCraft 05 | iPhone with larger text | Long labels in portrait | The same labels in landscape |
| --- | --- | --- | --- |
| ![Retry or skip](previews/iphone-channel-failure.png) | ![Unavailable channel](native/iphone-channel-failure.png) | ![Truncated title](native/iphone-surfing-large.png) | ![Full title](native/iphone-surfing-wide.png) |

The simulator initially described a missing playlist as a format error. The live player now reports the channel as unavailable for missing or unrecognised streams. Specific sign-in, connection limit and audio errors retain their own messages. The German phone run issued two requests for the failed station, one on the first attempt and one on Retry. Next returned to Field One. Closing during a subsequent slow tune returned to the guide and stayed there.

The test on a cold iPad initially missed a swipe. A second check matched a channel name in the covered guide while Field One was still playing. We moved the gesture onto the picture around the controls and changed the test to check the player title directly. Large German titles shorten at the end in portrait. The loading state and direction buttons stay legible. The iPhone rotation and reverse step check passed with larger text, increased contrast and dark appearance.

| Quick change in FigCraft 15 | TV simulator after Up | Unavailable station | Back in the list |
| --- | --- | --- | --- |
| ![Quick change design](previews/tv-quick-change.png) | ![Only one station summary](native/tv-quick-change.png) | ![Skip Lakeside](native/tv-channel-failure.png) | ![Alpine focused](native/tv-surfing-return.png) |

On the TV simulator the first pass missed a direction during the transition from AVKit. Giving the picture focus and keeping the replacement controller from taking that focus fixed the repeat pass. Down, Down, Up, Select and Back reached Alpine, City News, Alpine, the transport and then the focused Alpine row. The visible controls also retained focus through repeated Select, Left and Select. The German run reached Lakeside, skipped it, then cancelled a slow tune. All three checks passed. AVKit briefly shows its own timeline for the finite test clip.

## Time to first picture

The [Mac playback check](../scripts/check-starts.swift) now accepts `--live-only`. It includes the 220 ms delay and checks that the new item continues to advance. On the local provider using AVPlayer, the median of the first five switches after initial playback was **0.770 s for Xtream HLS** and **2.736 s for HD MPEG-TS**. Initial starts were 2.986 s and 2.276 s respectively. Ten transport switches plus the initial start opened eleven streams in total, with a peak of one and no busy responses. All closed. Reversing after 120 ms preserved the same item. Five quick presses in a two-station list opened the other station once.

An earlier run during heavy simulator load timed out on MPEG-TS. These numbers come from the isolated repeat. They measure this Mac, its AVPlayer relay and the local fixture. No comparison against a real provider or the optional mpv decoder was made.

## Verification and outstanding checks

The UI runs used a disposable copy with a delayed local HLS provider and four fictional channels. English app runs requested German as the system language and German runs requested English. The provider supplied the programme titles. Light and dark simulator configurations were used on iOS and iPadOS. The player itself uses a dark appearance. The phone and tablet checks with larger type also enabled increased contrast.

The KaterMac, KaterMobile and KaterTV AVPlayer builds also passed without fixture injection, with `SWIFT_EMIT_LOC_STRINGS=YES`. The localization check over the Xcode intermediates passed with 971 entries, 125 dynamic keys and 788 compiler keys. [Simulator instructions](../docs/SIMULATORS.md) include `--only testChannelSurfing` for repeating the basic steps against the regular local provider.

| Surface | Observed result |
| --- | --- |
| iPhone simulator | English step buttons, return, German up and down swipes, missing stream, retry, skip, close during loading and landscape step passed. The separate English swipe test missed the first step on cold startup. After adding a wait for the transport to accept input, XCTest failed to attach at launch. On a fresh simulator the test runner aborted during preparation before it issued a playback request. Repeat this English case. |
| iPad simulator | English button flow, the revised swipe and selection test and German failure, retry, skip and cancellation passed. The controls initially faded during rotation. Visible controls now restart their timer when the player width changes. The repeat passed and [Previous returned to Field One](native/ipad-surfing-previous.png) without an extra tap. |
| Apple TV simulator | The three remote checks passed with the revised focus handling. Try the physical clickpad at viewing distance, including rapid repeats, Back and transitions into the guide, timeline and audio timing panel. |
| Mac | Native player and transport actions exercised programmatically. Check key repeat, remapped shortcuts, mouse buttons, Escape, mini player and a detached window interactively. |
| Swift tests | `scripts/test.sh --jobs 2 --disable-automatic-resolution` reported 222 tests, 184 passed and 38 skipped, including optional decoder and fixture tests. The new swipe checks cover both directions, screen edges, short strokes, diagonals and zero width. |

Keep the review open for VoiceOver reading order on device, Reduce Motion, physical brightness and volume gestures, lock, single and multiple favourites, replay, system media controls and CarPlay handoff. No uncoached viewer session has taken place. Record the first wrong turn when a viewer tries this task. Simulator and prototype observations do not count as viewer evidence.
