# A first evening with Kater

Use this sheet for one tester and one build. Keep the notes private. Use only an authorised library and channels cleared for playback. A test account keeps the exercise out of a personal watch history. If a single stream is already in use, leave it alone. Use the [isolated provider](PLAYBACK.md) for deliberate outages and busy-stream tests.

## Start with a new viewer

Give the viewer the tasks below without pointing out controls. Ask them to say what they expect before acting. Record the first place they hesitate or go the wrong way. Count the actions from a selected Home item until playback starts. Include any hints they needed.

1. Connect the library. Start an episode in its original language with English captions. Pause at 18:42 and close playback.
2. On the second device with the same account, continue the episode. Write down the first position, the audible language and displayed subtitle. Change tracks, pause and repeat in reverse. If progress is pending, record what happens before retrying.
3. Connect live TV. Find out what follows a programme, star the channel and play it from Home. Switch channels ten times. Close playback and check which station is selected.
4. Watch one channel for 30 minutes. Check a voice against visible speech near the beginning, halfway through and near the end. Note the audio route and any growing delay. Check that captions remain readable while controls appear and the picture returns to full brightness after they fade.
5. On a test setup, make only the library unavailable. Play a favourite, restore the library and resume without restarting. Try the reverse with live TV unavailable. Check that removing an account clears its listings on relaunch.

## Repeat with the controls on each device

On iPhone, try a movie or episode with distinct German and English soundtracks. Compare the audible language with the checkmark in Audio & Subtitles at the start, after a seek, on return from the background and after resuming. Change just the subtitles, then just the audio. Check that the other choice and the playback position stay put. Try an episode with the tracks in a different order. Note the title, timestamp, language labels, playback method and audio route privately if a mismatch occurs. Keep signed stream URLs out of reports.

On iPhone in portrait, check that the title and controls remain outside the picture during playback. Rotate to landscape and tap the video once. Check that Close, the track picker and transport controls appear and disappear as a group. With captions on, try Picture in Picture and AirPlay on supported devices. Confirm the picture, audio and user controls return when leaving either mode.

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
3. With the appropriate entitlement and a test display, open Kater before opening it on the phone. Check that it waits for a selection. Check short lists, reconnects and a rejected library account with a working live provider.
4. Use a stationary test setup and CarPlay Simulator to change video availability. Watch a match, withdraw video permission, listen for continuous commentary, then restore permission and check sync. Repeat with an audio-only configuration. Record the entitlement, simulator and vehicle results separately.

## Build 35 on iPhone

A [physical iPhone 16](BUILD-35.md#physical-iphone-playback) on iOS 26.6.2 passed four muted file checks, a local resume with an SRT cue and ten live switches across HLS and continuous MPEG-TS. The unmodified Release build launched after the checks. An independent session with audible playback, real touch input, a remote provider, a second device and network interruptions is still needed.

## Build 32 engineering observations

These [local results](BUILD-32.md) use synthetic media. Physical-device entries and an independent tester remain open.

| Setup | Observation | Repeat on hardware |
| --- | --- | --- |
| Mac, AVPlayer MP4 and HLS | Distinct test tones survived track changes and seeking. HLS kept playing while a Jellyfin login was revoked. | Speakers, headphones, external route changes and recovery from sleep |
| Mac, hybrid MKV | Selected audio and subtitles reopened at the saved position. Timing offsets survived seek and subtitle changes. | Embedded bitmap subtitles, dialogue intelligibility and external receivers |
| Mac, MPEG-TS | A full repeat passed after one timeout at the final HD opening. Repeated drops produced a visible error and stopping during a retry cancelled it. | Weak network, physical remote and sustained HD sport |
| Apple TV to iPhone, Simulator 27.2 | Episode position and selected tracks matched at 18:42. The iPhone live switch later reported offline. | Repeat the complete switch sequence and reverse direction on iPhone, iPad and Apple TV |
| Mac, two HLS tiles | The selected tile alone had audio. Closing the tile and closing the session released their players. | Thermal behaviour, provider counters and Back on Siri Remote |

## Build 37 engineering observations

The [build 37 report](BUILD-37.md) records the local upgrade, direct-play, timing, recovery and memory measurements. The iPhone to Apple TV and Apple TV to iPad Simulator handoffs preserved position and track selection. iPhone and TV each passed ten channel changes with a peak of one provider connection. The iPad run reached Home after 106.217 s and a stream with missing guide data became ready after 29.666 s. Separate login, main-thread work and time to the first video frame when repeating those cases.

Hardware acceptance remains open. Include sleep and wake on a NAS, denied LAN access, interruptions during seeks, a 30-minute continuous live session, route changes, remote controls and memory pressure on each supported device family. The 30-minute media timing fixture and shorter Mac playback runs cover separate engineering checks.
## Builds 38 and 39 · Live TV

Use a saved test playlist that contains a repeated group prefix, a decorative heading, duplicate quality variants and a channel without listings. Keep provider addresses and credentials out of screenshots and reports.

1. Open Live TV on iPhone at the default text size. Count full channel rows. Target eight. Confirm the group selector and Guide action remain accessible with large text.
2. Pin a group. Switch to another, then return to the pin in two taps on iPhone. On Apple TV check movement between the rail, channels and guide with the Siri Remote. Check the Mac split view at minimum and maximum window widths.
3. Scroll inside a group, tune a station, change channels, close playback and check the returned row. Relaunch the app, switch profiles and switch back. Verify the last group, recent list and favourites stay in the correct profile.
4. Save an alias, hide another group, reorder two groups, refresh and check the result. Toggle Original playlist and back. Verify the hidden rows reappear only in the expected views. Confirm a decorative separator is excluded from normal stepping.
5. Combine quality variants, change the preferred quality, choose a manual alternative and refresh after removing the preferred stream. Check the provider connection count during browsing and playback. Compare the badge against playback details.
6. Measure first usable rows, search response, memory during fast scrolling and a refresh with a large real schedule. Repeat after a network interruption. Record device type, OS, channel count and group count.

## Build 40 engineering observations

18 December 2026 · The [Mac probe](../Sources/PlaybackProbe/) used AVPlayer with the local synthetic [IPTV provider](../scripts/provider.py). Seconds to the first decoded frame in each of five consecutive rounds are below. The first round is included. This measures a local decoder path. The field target concerns the first visible frame on a real device.

| Input | Samples (s) | Median (s) | Worst (s) |
| --- | --- | --- | --- |
| MP4 | 1.310, 0.124, 0.110, 0.107, 0.249 | 0.124 | 1.310 |
| HLS | 0.076, 0.031, 0.028, 0.044, 0.056 | 0.044 | 0.076 |
| MPEG-TS | 2.353, 2.238, 2.667, 2.532, 2.304 | 2.353 | 2.667 |

A separate first attempt at the endurance test stopped with a format error on the initial tune. Its cause is unresolved. The repeat used a fresh local provider. The initial tune and ten channel changes took 3.050, 2.123, 2.056, 2.054, 2.063, 2.224, 2.063, 2.064, 2.077, 2.036 and 2.062 seconds to decode a frame. Median 2.063 seconds, worst 3.050 seconds.

During the 30-minute repeat, 1,797.790 seconds of media elapsed. The longest interval between sampled video frames was 3.023 seconds. The last reported peak resident size was 38 MiB. AVPlayer reported no item error at the end. The probe failed its existing requirements of at least 1,799 seconds of advancement and a maximum interval below one second. Simulator boots and compilation overlapped this run. The data cannot establish the cause. The updated [probe](../Sources/PlaybackProbe/Probe.swift) distinguishes startup, playback stalls and timing failures and also records the longest polling interval. The limits are unchanged.
