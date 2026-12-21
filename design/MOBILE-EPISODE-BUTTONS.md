# Steady episode controls on iPhone and iPad

**Open review · 21 December 2026.** A viewer playing an episode on iOS saw the other controls jump when the skip button appeared. The aim is to let someone keep a finger over Pause or the time slider while deciding whether to skip. The primary action jumps to the end of the marked section. Watching through it should require no interaction. Close returns to the episode.

## Starting point and acceptance checks

The [earlier portrait capture](native/iphone-portrait.png) shows the stacked transport on a live channel. The local film capture from the build 39 review and the build 43 [mobile player](../Sources/MediaPlayer/MobilePlayer.swift) were inspected before changing the layout. With an episode, the original portrait row contained an empty spacer between markers and gained a button during a marker. Its parent centres the whole stack. In landscape the title shared the available space with that button, which was recreated when the controls faded. The viewer reported movement on iOS. The original simulator launch with the new Jellyfin query produced a black screen. The comparison below replays both versions of the player using the same fictional episode.

- Hold the coordinates of the time slider, back, pause, forward and volume controls constant across a recap, the gap, the intro, the credits and the end of a marker. Keep title width independent of the action on wide screens.
- Fade the action in and out over about 0.22 seconds. With Reduce Motion, replace it immediately. Hidden actions must not accept touches or appear to VoiceOver.
- Keep the picture and controls usable with no markers, during seeking, with locked controls and on an unsuccessful load. Preserve the existing manual and automatic modes, the next item and progress. Check clips with an extra scene.
- Only iPhone and iPad use this touch layout. Mac, Apple TV and CarPlay have separate controls. The Jellyfin request fix is independent of this review.

## FigCraft walkthrough before implementation

Open the private editable **Mobile Episode Buttons.figcraft** in FigCraft. Start at **00 Episode** on iPhone, Landscape or iPad. The local Apple kit supplies glass and system elements. The fictional series is *Seeufer*. Keep [Apple design resource restrictions](README.md#design-sources-and-limits) with these mock-ups.

| Task | Frames and observations |
| --- | --- |
| Start, skip a recap and keep watching | 00 → 01 → 02, R → 03, tap Skip → 04, I → 05, tap Skip → 06. The gap retains the same space. T simulates watching through a marker. |
| Seek and hide controls | Scrub to 15 and skip to 04. Tap the picture in 03 to see 13 and tap again to return. From 02 use L for 14, then unlock. |
| Finish the episode | From 06 press C for 07. Go to 08 with Next. A in 07 opens 09, where Cancel returns to 07. E in 06 shows credits followed by a scene in 11. Skip returns to 06. |
| Recover and return | M in 02 simulates absent markers in 12. T continues playback. F in 01 or 07 shows 10. Retry returns to loading and Close returns to the start. |

FigCraft opened 99 Present steps across three starting points. The link check found 48 reachable frames, 372 valid connections and a path back from every frame. The position and size checks for the five transport elements matched through all marked and unmarked playback frames. These are simulated states. Native timing, interruption and accessibility still need verification.

[Manual credits](previews/iphone-skip-credits.png) · [Landscape](previews/iphone-skip-landscape.png) · [Picture with controls hidden](previews/iphone-skip-picture.png)

Use a stable trailing area for native glass buttons. Keep the primary controls in their existing order. An icon can shorten the next action when two labels compete for space. The native action keeps its spoken name. The fade belongs to the buttons, never to the slider or its tracking position.

## Native verification

The native layout reserves 56 points for the action above the timeline. Only the buttons in that area change. On wide screens the trailing area stays the same width when actions disappear. The skip action remains available after the other controls fade, except while locked. The next episode uses a symbol beside Skip Credits and keeps its accessible name. The existing playback logic still decides when skipping, the next item and the countdown are available.

The simulator comparison used the original and revised SwiftUI players with an in-memory episode, fixed markers and no stream. Each pass sampled 0:01, a recap at 0:06, the gap at 1:16, an intro at 1:32, 1:49, credits at 32:10, the paused countdown at 35:34 and a return to the recap at 1:00. The black background is intentional. The clock reflects the simulated finish time.

The first iPhone run reproduced a 17.17 pt vertical change for Pause when the recap appeared. Its full vertical range including the countdown was 31.17 pt. Reserving space removed the vertical movement. The first revision still let the timeline move sideways by 7.67 pt when a minute digit moved from remaining time to elapsed time. Each label now reserves the width of the full duration, matching the fixed time columns in FigCraft. Hidden controls also leave room for bottom captions.

| Comparison | Before the recap | During the recap | After the recap |
| --- | --- | --- | --- |
| Original player | ![Before](native/iphone-skip-old-before.png) | ![Recap moved the controls](native/iphone-skip-old-recap.png) | The controls moved back to the first position. |
| FigCraft | ![Watching](previews/iphone-skip-before.png) | ![Recap](previews/iphone-skip-recap.png) | ![Gap](previews/iphone-skip-gap.png) |
| Revised player | ![Before](native/iphone-skip-before.png) | ![Recap](native/iphone-skip-recap.png) | ![Gap](native/iphone-skip-gap.png) |

On iPhone 17 Pro Simulator the timeline, back, play/pause, forward and volume frames had a maximum difference of **0 pt** within each settled orientation. The first frame during each rotation still had portrait dimensions, so the landscape comparison starts with the recap. Both languages ran in portrait with default and increased text sizes and in landscape at default size. The larger setting uses the existing player cap of XX Large. The volume measurement in landscape covers the outer frame of the rotated slider.

The app and launch languages were German/English and English/German. The German run used dark appearance. The English run used light appearance and requested increased contrast. Both kept the native player's dark colour scheme. The fictional provider title stayed in German. The [English intro](native/iphone-skip-intro-en.png), [large German credits](native/iphone-skip-credits.png) and [countdown](native/iphone-skip-countdown.png) fit. Compare [landscape credits](native/iphone-skip-landscape.png) and [the intro with captions and hidden controls](native/iphone-skip-hidden.png).

Intermediate [fade-in](native/iphone-skip-fade-in.png) and [fade-out](native/iphone-skip-fade-out.png) samples showed partial opacity. During the first default-size credits transition the simulator recorded button frames before the buttons became visible in the screenshot. The subsequent large-text and landscape captures show both buttons. Simulator scheduling under load makes these samples unsuitable for verifying a precise duration. Check the first appearance on hardware.

On iPad Pro 11-inch (M4) Simulator at 834 × 1210 pt the original timeline moved horizontally by 7.5 pt across the test sequence. The revised player kept all five measured frames fixed at standard and larger text sizes in German and English. As on iPhone, some snapshots captured the start of the transition before the label was legible. The rotation request left the iPad in portrait. The wide iPhone run verifies the landscape phone layout only.

| FigCraft iPad | Native iPad, intro | Native iPad, credits |
| --- | --- | --- |
| ![Intro study](previews/ipad-skip-intro.png) | ![Skip intro](native/ipad-skip-intro.png) | ![Skip credits and next](native/ipad-skip-credits.png) |

### Build and installation

The iOS hybrid Release build used the same build 43 sources as the earlier local Jellyfin update, with only the mobile player changed. The in-memory fixture was confined to Simulator. Eight targeted Swift tests passed, including marker bounds, skip modes, preference migration, credits, autoplay and extra scenes. The localisation checker passed with string extraction enabled, covering 1,018 entries, 125 dynamic keys and 782 compiler keys. No new strings were needed.

Installation of **Kater** build 43 was confirmed on iPhone 16. The playback observations above come from Simulator.

## iPhone volume alignment

**Review open · 21 December 2026.** A viewer adjusting the volume while watching in portrait saw both speakers below the slider. The private 393 × 852 pt iPhone 16 capture shows the speakers centred at y = 764.17 pt and the track and thumb at y = 751 pt. The first layout check measured the SwiftUI frame only. It missed the position of the native slider inside that frame. Keep the hardware capture private.

The viewer should be able to change volume in either direction and keep watching the same scene. Align the two icons, track and thumb to within one point. Preserve the 44 pt row, a single adjustable accessibility element and the positions of the playback controls. Closing returns to the episode. Only iPhone portrait has these two speakers. Landscape and iPad use a rotated slider. Mac, Apple TV and CarPlay use separate controls.

Before implementation, the linked local **iPhone Volume.figcraft** walkthrough started at **00 Episode**. Open 01 and then 02 Watching. B opens 18 Before alignment and T returns. Use the right half of the slider to reach 16 Volume higher and the left half to reach 17 Volume lower. T returns to 02. Each volume frame keeps the episode at 1:22. Close returns to 00. Present covered 38 steps including skip, lock, missing markers, retry and return. All 19 frames were reachable with 158 valid links. Both icons, the track and the thumb shared the same centre at 764 pt across the revised playback frames. Keep the [Apple resource restrictions](README.md#design-sources-and-limits) with these mock-ups.

| Before | Aligned | Higher volume |
| --- | --- | --- |
| ![Original offset](previews/iphone-volume-before.png) | ![Centred row](previews/iphone-volume-centred.png) | ![Adjusted volume](previews/iphone-volume-higher.png) |

**Native comparison.** The player keeps the native volume control. After UIKit lays it out, the portrait view measures the slider track in the surrounding view's coordinates and centres it vertically. This avoids a device-specific adjustment. The icons remain decorative and the adjustable slider keeps its localised label.

The iPhone 16 Simulator ran the earlier and revised player in German and English with the opposite launch language, enlarged type and an increased-contrast run. Both icons and the volume container stayed at 764 pt before, during and after the intro. The play button remained at 681 pt and the timeline at 606 pt. The simulator provided no system volume track. These measurements alone cannot confirm the correction on a phone.

The [native row comparison](native/iphone-volume-alignment.png) reproduces the observed offset with a UIKit test slider in place of the unavailable system volume view. It runs the original and revised row code at the iPhone 16 width, with larger text and with a narrower row. At 0%, 18%, 50% and 100% the revised track and thumb shared the same centre as the 44 pt row. All 16 hit tests passed, including the original row. At 18% the rendered speakers were within 0.17 pt of the revised track, compared with 13.17 pt before. The test slider never changes system volume.

The signed iOS Release build passed localisation checks and was installed on iPhone 16. The test slider was confined to Simulator. A fresh capture on the physical phone and checks of actual volume changes and VoiceOver with the system slider are still open.

## Playback checks still open

The simulator sequence sets playback positions directly. Test real playback, tapping and rapid scrubbing, autoplay cancellation, locking and unlocking, failure and retry, closing back to the episode, VoiceOver order and Reduce Motion on hardware. Check iPad landscape and a resizable iPad window and confirm the result with a viewer.
