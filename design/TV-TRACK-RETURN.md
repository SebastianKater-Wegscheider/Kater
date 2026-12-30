# Resuming after choosing tracks on Apple TV

**Review open · #98 on the #52 transport.** The player in #42 has a centred transport and an upper button for Audio & Subtitles. The existing player on main uses a different arrangement. This review covers the Apple TV remote in #52. The other platforms use touch, pointer or system controls.

## Starting point and task

Pause with Select, move up to Audio & Subtitles, open it and press Back. In the [German baseline](native/tv-tracks-down-before.png) with English system language, the episode remained paused at 18:50. Down left the upper button highlighted at capture time. Play never received focus during the next four seconds. The viewer should be able to resume without a dedicated Play/Pause button.

After Back, Done or a track selection, keep the launcher available. Down should put focus on Play in one step and leave time and selections intact. Select should resume the same episode. Repeat with the other audio track, subtitles on and subtitles off. Keep the adjacent seek buttons reachable with Left and Right.

## Walkthrough before implementation

Open the editable local `design/TV Resume after Tracks.figcraft` in FigCraft 0.18.1. Start at EN 07 Pause or DE 07 Pause. Enter pauses at 00. Up reaches [01](previews/tv-track-return.png), Enter opens [02](previews/tv-track-choice.png), Escape returns to 01 and Down reaches [00](previews/tv-track-play.png). Enter resumes. Selecting the second audio track at 03 returns to 09. Selecting subtitles at 13 returns to 25, and Off at 28 returns to 09. The four groups of eight frames preserve each combination of audio and subtitles when the viewer reopens the menu.

The Present review covered 328 transitions in English and German using both pointer and keys. The walkthrough uses original drawings and a fictional episode. The menu models selection, cancellation and playback focus. The simulator must verify the clock, the native sheet and the actual highlighted button after it closes.

## Integration review for #42

On the proposed transport, Back returned to Audio & Subtitles. Selecting the second audio track in the same paused film or episode rebuilt the AVPlayer controls and moved focus straight to Play. The integrated transport must retain the existing #98 behaviour. Reuse the reviewed EN and DE paths from 07 through 01, 02, 03 and 09 above. After a selection, keep the same paused title and return to the upper button. Down moves to Play, then Select resumes. A different title starts with Play/Pause. Leave VoiceOver focus to the system.

In the Live TV check, the new timeline displaced the existing mpv controls on a channel without a film ticket. Keep the existing channel controls from the [More review](TV-MORE-MENU.md) in EN Live TV 1–3. The remote must still pause, open More and return to it without changing station or playback state.

## Simulator comparison

| Before in Simulator | FigCraft · 00 | Down in Simulator |
| --- | --- | --- |
| ![Focus remains on Audio & Subtitles](native/tv-tracks-down-before.png) | ![Focus returns to Play](previews/tv-track-play.png) | ![Play focused at 19:07](native/tv-tracks-down.png) |

With the on-screen controls paused, Down now moves from Audio & Subtitles to Play. The app handles this direction only when playback is ready and the sheet is closed. Native VoiceOver navigation stays independent. The fix leaves the transport layout unchanged.

The [track return check](../docs/SIMULATORS.md#discovery-playback-and-scale) passed on a new tvOS 27.3 Apple TV 4K simulator at 1080p. A German run with English system language and an English run with German system language each covered Back, changing to the other audio track, enabling subtitles, turning them off and Back again. The controls stayed visible through a five-second pause. Each Down left the time unchanged. Select resumed and the clock advanced. Reopening the sheet confirmed the saved choices.

One native detail improved the route. Changing audio reloaded this AVPlayer item and focused [Play directly](native/tv-track-audio.png). The revised prototype shows 03 going to 08. Up reaches 09 and Down returns to 08, as in the simulator. The revised Present walkthrough passed 344 transitions across 64 frames. The native controls keep the full track titles supplied by the generated source. The storyboard shortens them to show the focus states.

A repeat run included the checkmark contrast change in #104. After the second dismissal, Left reached Back 10 seconds, Right returned to Play, Right reached Forward 10 seconds and Left returned to Play. Only Select restarted the clock. Both languages passed. The separate [track selection issue](https://github.com/SebastianKater-Wegscheider/Kater/issues/104) covers the nearly white checkmark on a focused white row.

## Subtitle shortcut in More

The same task has a second entry point. While paused, open More, toggle subtitles, restore the original choice and press Back. In the [starting capture](native/tv-tracks-more-before.png), focus stayed on More after pressing Down at 18:48. Allow one Down to return to Play from either upper button while paused.

Open the editable local `design/TV More to Play.figcraft` in Present. Start at EN 05 Pause or DE 05 Pause. Press Enter, Up, Right, Enter and Down. Enter at 04 enables subtitles. The [shortcut at 10](previews/tv-tracks-more.png) now offers to disable them. Escape at 10 returns to More at 08. Down reaches Play at 06 and Enter resumes. Toggling back at 10 before leaving restores the original choice. Before implementation, 124 transitions across 24 frames covered the two languages and both subtitle states by keyboard and pointer.

The [shortcut check](../docs/SIMULATORS.md#discovery-playback-and-scale) tests each direction separately. After changing subtitles and pressing Back, Down should reach Play. Reopen More while still paused. Confirm the new choice, toggle it back, press Back and move Down to Play a second time. Select should be the only step that restarts the clock.

| Before in Simulator | FigCraft · DE 10 | After in Simulator |
| --- | --- | --- |
| ![Down remains on More](native/tv-tracks-more-before.png) | ![The enabled subtitle can be turned off in More](previews/tv-tracks-more.png) | ![Down focuses Play after leaving More](native/tv-tracks-more.png) |

Both round trips passed in German with an English system language and in English with German. The button title reflected the new choice on reopening. Down left the paused time intact in both directions. Select resumed the same episode and the clock advanced. This check covers the built-in subtitle shortcut with Episodes above it. Downloaded subtitles and a movie without an Episodes row still need a separate check.

The walkthrough uses generated media and simulated remote input. The hybrid engine, a physical remote, VoiceOver speech, viewing distance, system text sizes, increased contrast, reduced motion and an uncoached walkthrough remain open in this review.
