# Resume after changing tracks on Apple TV

[Issue #98](https://github.com/SebastianKater-Wegscheider/Kater/issues/98) concerns the tvOS focus path. A viewer has paused *North Lake* and wants to choose a language, then resume with the directional pad and Select. The iPhone, iPad, Mac and CarPlay interfaces use different controls and are unchanged.

## Before the change

On main at `51f7343`, a tvOS 27.3 Simulator played the generated bilingual episode. After Back from Audio & Subtitles, Down moved from the far right of the top row to Forward 10 seconds. A second Down left focus there. AVPlayer alone showed a native timeline during pause. It could disappear after dismissing the sheet, leaving no visible Play button. The two captures below show the first Down.

| Automatic with mpv | AVPlayer only |
| --- | --- |
| ![Forward highlighted](native/track-before-mpv.jpg) | ![No Play button](native/track-before-av.jpg) |

## FigCraft review

The editable local files are `design/TV Track Return.figcraft` for the mpv strip and `design/TV Native Track Return.figcraft` for AVPlayer. These are original tvOS studies using a fictional title. The private Apple kits target other platforms. Open EN 07 or DE 07 in Present. Pause, go up to Audio & Subtitles, choose a track or go Back, then press Down. Select should resume the current episode without changing the saved time. Repeat in both languages.

| State | Start with original audio | After changing audio | With subtitles | Both changes |
| --- | --- | --- | --- | --- |
| Play focused | 00 | 08 | 16 | 24 |
| Track control focused | 01 | 09 | 17 | 25 |
| Audio, subtitles and Done | 02–06 | 10–14 | 18–22 | 26–30 |
| Playing | 07 | 15 | 23 | 31 |

Keep the system sheet. A dismissed sheet returns to the track control so the viewer can confirm or revise a choice. Direct Down to Play without seeking, and keep both horizontal skip actions available on the mpv strip. Use one native Play button while AVPlayer is paused, above its timeline. Keep the system timeline and the hardware playback command available. No loading, destructive or account action is introduced.

Both walkthroughs passed in FigCraft 0.18.1 Present before implementation. Each of the two files has 64 editable frames, with 328 tested transitions across English and German using both hotspots and keyboard input. Back and Done return to the launcher. Each selected track combination retains a path to Play. A simulated remote in the running app checks the actual focus engine separately.

| Expected mpv focus | Expected AVPlayer focus |
| --- | --- |
| ![Play in the transport](previews/track-play-mpv.png) | ![Play above the timeline](previews/track-play-av.png) |

## What changed during the simulator review

The first experiment handled the Down command alone. On mpv, the focus engine could move directly to Forward before the command reached the player. The transport now also recognises a move from Audio & Subtitles to either skip button and redirects it to Play while paused. A horizontal move from Play still reaches each skip button. The first successful pass exposed a white Play icon against the light focus highlight. Let tvOS choose the button foreground and keep white only on the time bar.

On AVPlayer, a visible Play button alone still left focus on the underlying video after Down. Keep AVKit out of directional navigation only while the paused track button has focus. This leaves the native timeline available from Play. An audio switch that replaces the player item also rebuilt the top row with Close focused. Remember which paused title opened the sheet and restore its track button once the sheet is closed and the player is ready. Avoid overriding VoiceOver focus.

This review uses the existing controls. The proposed replacement in [#52](https://github.com/SebastianKater-Wegscheider/Kater/pull/52) has a different layout and its own focus handling.

## Direct subtitle shortcut

The first successful round trip via the sheet exposed the same problem on its neighbouring subtitle shortcut. After turning subtitles on and off, a single Down still missed Play on both players. The left capture shows the AVKit case. The right shows mpv focusing Forward.

| Before on AVPlayer | Before on mpv |
| --- | --- |
| ![Play visible without focus](native/track-shortcut-before-av.jpg) | ![Forward focused after the shortcut](native/track-shortcut-before-mpv.jpg) |

Before extending the change, I walked the local editable `design/TV Caption Shortcut.figcraft` in Present. Start at frame 0 in either language for each player. Go left past the scrub control to 2. Select toggles between 2 and 9. Down should put Play in focus in 3 or 10, with the subtitle choice intact. Select resumes in 4 or 11. Up from Play and Right through Episodes and More returns to the shortcut. Both hotspot and keyboard paths passed, covering 272 transitions across 56 frames. Apply the same Down rule to the shortcut as to the sheet launcher. Keep the existing horizontal order.

![Shortcut on the paused strip, DE mpv 2](previews/track-shortcut.png)

## Simulator comparison

To repeat the check, use a hybrid build and the generated episode from the [simulator guide](../docs/SIMULATORS.md). Start with North Lake S1 E1 as the only resumable episode. Run `python3 scripts/check-simulator.py tv --only testRemoteTrackFocus` separately and inspect the focus and video clock in the result attachments.

| Player and app language | FigCraft | Down on the paused episode | After Select |
| --- | --- | --- | --- |
| AVPlayer, English | ![Centre Play](previews/track-play-av.png) | ![Play focused after changing audio at 1126](native/track-play-av.jpg) | ![Video clock at 1129](native/track-resumed-av.jpg) |
| mpv, German | ![Play between the skip controls](previews/track-play-mpv.png) | ![Play focused with a subtitle at 1132](native/track-play-mpv.jpg) | ![Pause in focus at 1135](native/track-resumed-mpv.jpg) |

With the system language opposite to the app language, the automated remote opened the sheet five times per player. It dismissed with Back, chose the other audio track, enabled subtitles, selected Off and checked the saved selections on reopening. Each time Down reached Play. The mpv test also reached each skip button and returned to Play horizontally without seeking. The English text in the German player belongs to the fictional subtitle track.

| Direct subtitle shortcut | Down after enabling | Down after disabling |
| --- | --- | --- |
| AVPlayer | ![Caption visible with Play focused](native/track-cc-on-av.jpg) | ![Caption hidden with Play focused](native/track-cc-off-av.jpg) |
| mpv | ![Play focused at 18:52 with a caption](native/track-cc-on-mpv.jpg) | ![Play focused at 18:52 without a caption](native/track-cc-off-mpv.jpg) |

The final Xcode test on the tvOS 27.3 Simulator passed all seven trips per player in 179 seconds. It moved down directly from the shortcut after each toggle. The number in the picture is the generated video clock in seconds. It stayed at 1126 for AVPlayer and 1132 for mpv through the subtitle changes. Select resumed the same episode, advancing the clocks to 1129 and 1135. Back returned to the starting screen. The entire test used directions, Select and Back. The fixture used built-in subtitles. A downloaded subtitle file was not part of this test.

The tvOS simulator build used compiler string extraction. The catalogue check covered 1,174 entries, 136 dynamic keys and 806 compiler keys.

The focused transport audit showed a missing description for [More](https://github.com/SebastianKater-Wegscheider/Kater/issues/108) and a hit region warning on the read-only mpv progress indicator. The automatic audit did not exercise spoken VoiceOver. The simulator did not support changing appearance, contrast or text size with `simctl ui`. Keep manual accessibility checks, reduced motion, physical input and viewing distance open. These are simulator observations only.
