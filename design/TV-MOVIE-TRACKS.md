# Reach Audio & Subtitles from a paused movie

[Issue #98](https://github.com/SebastianKater-Wegscheider/Kater/issues/98) also affects the route **into** the track picker. A viewer has paused *Evening Ferry*. They need to get from the Apple TV timeline to the app's full track list, choose an audio or subtitle option or cancel, then move Down to Play and press Select. Preserve both the current position and the native timeline. This case has no Episodes button. The issue is specific to the Apple TV directional controls. It leaves the phone, tablet, desktop and CarPlay interfaces unchanged.

## Before

With the [episode fix](TV-TRACK-FOCUS.md) applied, I paused a generated bilingual movie with Select on the tvOS 27.3 Simulator. AVPlayer in the German app put focus on its own subtitle control on the first Up. The second Up stayed there. Right moved to the system audio control. The equivalent episode had an explicit way up to Episodes.

The system menu itself worked. Select opened it, Back dismissed it, Down returned to the native timeline and Select resumed. The video clock went from 1127 to 1131. Keep that route available. The missed destination is the upper **Ton und Untertitel** button.

## Walkthrough

Start in EN 07 or DE 07 of the editable local `design/TV Movie Tracks.figcraft`. The prototype uses original shapes and fictional content. The local Apple kits cover other platforms. Press Select to pause on the timeline in 32. Move up to 01. Down from the launcher reaches Play in 00. A second Down reaches the native subtitle control in 33. Right and Left move between the two native options in 33 and 34. Down returns to the timeline. Up from the native row also reaches the full track list launcher in 01.

Follow 02–06 to choose a language, switch subtitles or return with Back. Down from the launcher should focus Play in 00. Select resumes. The other three combinations of audio and captions use 08–15, 16–23 and 24–31, with corresponding timeline groups 35–37, 38–40 and 41–43. The unchanged sheet and direct shortcut are described in the [track review](TV-TRACK-FOCUS.md). No loading, error or destructive action is added.

The 88 frames passed 544 Present transitions across both languages with hotspots and keyboard input in FigCraft 0.18.1 before implementation. Keep the system's normal spatial moves. Handle an otherwise unused Up for a paused movie when no episode browser is available. Avoid overriding VoiceOver or directing the focus out of an open sheet. Check the actual focus engine in the running app.

| Second Up before the change | Expected upper destination in DE 01 |
| --- | --- |
| ![Native subtitle control still focused](native/movie-tracks-before.jpg) | ![Ton und Untertitel focused](previews/movie-tracks.png) |

## Repeat the check

Use the [loopback simulator setup](../docs/SIMULATORS.md) with generated samples. For this test, before the first library scan, link the multilingual clip as a movie too.

```sh
ln .local/media/episode.mkv '.local/jf/Movies/Evening Ferry (2026).mkv'
```

Set *Evening Ferry* as the only resumable item, around 18:42. On a hybrid build, run the existing remote test in movie mode. The test verifies the absence of Episodes.

```sh
TEST_RUNNER_KATER_TRACK_MOVIE=1 python3 scripts/check-simulator.py tv --only testRemoteTrackFocus
```

For the companion episode check, make *North Lake* S1 E1 the only resumable item, then run `python3 scripts/check-simulator.py tv --only testRemoteTrackFocus`. Both tests use disposable simulators and skip the dedicated Play/Pause command.

## Simulator comparison

On the Apple TV 4K Simulator at 1080p with tvOS 27.3, the first Up from AVPlayer reached the app's track launcher. After dismissing the sheet, the highlight returned to the same launcher shown in DE 01. The episode path still targets Episodes when available. The mpv movie uses the existing top row and skips the missing Episodes button.

| Launcher after Back | Down after choosing audio | Select after the last subtitle check |
| --- | --- | --- |
| ![Ton und Untertitel focused in AVPlayer](native/movie-tracks-up.jpg) | ![AVPlayer paused at 1126](native/movie-tracks-play-av.jpg) | ![AVPlayer running at 1129](native/movie-tracks-resumed-av.jpg) |
| English mpv with the German system language | ![mpv paused at 1132](native/movie-tracks-play-mpv.jpg) | ![mpv running at 1135](native/movie-tracks-resumed-mpv.jpg) |

The 158-second movie run used German for AVPlayer and English for mpv, with the opposite system language in each case. Both players passed seven returns to Play. Back, an audio switch, subtitle selection, Off, checking the saved selections and both states of the subtitle shortcut each took a single Down. The mpv clock stayed still while paused and Left and Right still reached both skip controls. Select advanced the generated video clock by three seconds on each player. Back returned to the starting screen.

The original design expected the first Up to stop on the native row. In a separate simulator pass, Up went directly to the app launcher. Down moved to Play and a second Down reached the system subtitle button. Right and Left reached audio and subtitles, then Up returned to the app. This gives direct access to the full list and keeps both native buttons within reach. I updated the prototype to reflect that shorter path and verified 676 transitions in Present across both languages with hotspots and keyboard input. AVKit used the system language for its own controls.

| Revised DE 33 | Second Down in the simulator |
| --- | --- |
| ![Native subtitle control below Play](previews/movie-native-row.png) | ![Focus on the native subtitle control](native/movie-tracks-below.jpg) |

The hybrid build extracted 806 compiler keys and validated 136 dynamic keys against 1,174 catalogue entries. No new strings were introduced. The simulator does not establish spoken VoiceOver behaviour, physical remote response or viewing distance. The same accessibility and display checks remain open as in the [episode review](TV-TRACK-FOCUS.md).
