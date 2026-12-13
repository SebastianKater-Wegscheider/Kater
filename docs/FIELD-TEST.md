# A first evening with Player

Use this sheet for one tester and one build. Keep the notes private. Use only a library and channels you have permission to play. A test account keeps the exercise out of a personal watch history. If a single stream is already in use, leave it alone. Use the [isolated provider](PLAYBACK.md) for deliberate outages and busy-stream tests.

## Start with a new viewer

Give the viewer the tasks below without pointing out controls. Ask them to say what they expect before acting. Record the first place they hesitate or go the wrong way. Count the actions from a selected Home item until playback starts. Include any hints they needed.

1. Connect the library. Start an episode in its original language with English captions. Pause at 18:42 and close playback.
2. On the second device with the same account, continue the episode. Write down the first position, the language you hear and the subtitle you see. Change tracks, pause and repeat in reverse. If progress is pending, record what happens before retrying.
3. Connect live TV. Find out what follows a programme, star the channel and play it from Home. Switch channels ten times. Close playback and check which station is selected.
4. Watch one channel for 30 minutes. Check a voice against visible speech near the beginning, halfway through and near the end. Note the audio route and any growing delay. Check that captions remain readable while controls appear and the picture returns to full brightness after they fade.
5. On a test setup, make only the library unavailable. Play a favourite, restore the library and resume without restarting. Try the reverse with live TV unavailable. Check that removing an account clears its listings on relaunch.

## Repeat with the controls on each device

On iPhone, try a movie or episode you know has distinct German and English soundtracks. Compare what you hear with the checkmark in Audio & Subtitles at the start, after a seek, on return from the background and after resuming. Change just the subtitles, then just the audio. Check that the other choice and the playback position stay put. Try an episode with the tracks in a different order. Note the title, timestamp, language labels, playback method and audio route privately if a mismatch occurs. Keep signed stream URLs out of reports.

In portrait and landscape, tap the video once. Check that Close, the track picker and transport controls appear and disappear as a group. With captions on, try Picture in Picture and AirPlay on supported devices. Confirm the picture, audio and user controls return when leaving either mode.

Use the Mac keyboard, the TV remote and touch. Try two iPad window widths and write down both sizes. Enable VoiceOver, Reduce Motion and Reduce Transparency one at a time. Confirm that names, progress, selected tracks, control focus and error recovery are understandable. Note any clipping, incorrect focus return, accidental playback or unreachable controls.

Measure first picture from the action to visible video. Record one initial selection and five warm starts for direct playback, then one initial channel and five changes. Use a separate line for transcoding. Count active provider connections only when that information is actually available. Keep unknown measurements blank.

| Record | Observation |
| --- | --- |
| Build, revision, device, OS, physical or simulated | |
| Private test setup, source type, network and playback method | |
| First wrong turn, assistance and actions to playback | |
| First picture, five warm timings, median and worst in seconds | |
| Pause and resume both ways, original audio and subtitles | |
| Channel changes, maximum concurrent streams and 30-minute result | |
| Guide, outages, sign-out and relaunch | |
| Accessibility, window sizes and audio route | |
| Expected result, actual result and steps to repeat | |

For a local summary, choose **Help → Playback Report** on Mac. On iPhone, iPad or Apple TV, use **Manage Sources → Playback Report** or open the report on the failure screen before leaving playback. Record the details manually on Apple TV. Never include sign-in information, server names, media titles, playlist links, screenshots with account details or raw logs. Stop testing a build if it loses a saved position, leaks private information, interrupts another viewer or crashes. Keep the previous app available and record the failure before trying again.

## Background audio and CarPlay

1. On a test phone, play an episode, lock the screen and listen. Check the system title, timeline and ten-second skips. Pause from the Lock Screen, unlock and verify the time. Close playback and check that the title clears. Repeat with live TV and the channel buttons.
2. Select a test AirPlay receiver. Listen for interruptions, check the video, subtitle placement and lip sync, then change the route back. Repeat with a relayed channel. Record the route and provider stream count if available.
3. With the appropriate entitlement and a test display, open Player before opening it on the phone. Check that it waits for a selection. Check short lists, reconnects and a rejected library account with a working live provider.
4. Use a stationary test setup and CarPlay Simulator to change video availability. Watch a match, withdraw video permission, listen for continuous commentary, then restore permission and check sync. Repeat with an audio-only configuration. Record the entitlement, simulator and vehicle results separately.
