# Controlling a live station outside Kater

**Review open for [#64](https://github.com/SebastianKater-Wegscheider/Kater/issues/64).** A physical iPhone played video and sound without a station card. The earlier simulator check saw valid metadata and a moving clock in the background. The viewer wants to pause the match and change stations from the system controls without reopening the app.

## Before implementation

Start on **00 Field One** in the local, editable `design/Live controls.figcraft`. The [control sketch](previews/iphone-live-controls.png) uses original artwork and fictional labels. See the [preview restrictions](README.md#design-sources-and-limits). The Present walkthrough covered 25 transitions. This is a schematic of system behaviour. iOS determines the actual layout, gestures and available controls.

- **00 → 01 ↔ 02**. Open Control Center from Field One. Show a safe station and programme name. Pause and resume the same connection. Never show a provider address.
- **01 → 03 → 04 ↔ 08**. Step in guide order. Wait for the new station before publishing its title. Use Live when there are no listings. Go back to Field One with Previous.
- **04 ↔ 05 → 06 → 00**. Return to the player, close it and confirm the system releases the station. Reopen from the guide.
- **03 → 07 → 03** or **07 → 00**. After failure, retry or cancel in Kater. Keep failed items out of the system card.

The affected path is live transport audio on iPhone and iPad. Check both the transport and HLS routes. Keep on-demand playback, audiobooks, CarPlay and macOS and tvOS controls unchanged. The system owns Lock Screen and Control Center presentation. No custom transport UI is added.

## Native comparison

The first check on the original code failed while the transport picture was moving. The AudioUnit output had made the shared playback session mixable. The driver now requests exclusive audio on iOS live transport only. A second check caught a stale zero rate just after tuning. Refreshing Now Playing when the live rate changes keeps the existing progress reporting schedule.

On an iPhone simulator with iOS 27.3, the continuity run covered the first station, pause and resume without a new connection, five seconds in the background (5.13 seconds of media), Next to Alpine, Previous to Field One, HLS and cleanup on stop. All three transport requests closed with a peak of one. The app supplied each title, live flag and a positive rate while playing on mpv and AVPlayer. The paused episode, seeking, return pictures and recovery checks also passed.

The simulator rendered an empty Control Center surface in both captures. The checks above observe the audio session, system metadata and app command handlers. Verify the actual card, hardware commands, interruptions, Lock Screen, spoken order, appearance, large text and both app languages on devices before closing the review. No personal stream or system screenshot is included.

### Returning from Picture in Picture on iPad

On the first iPad run, Next after returning from Settings caused a crash while AVKit released the final PiP surface and MPVUI tried to clean it up twice. Kater now retains the live player through the stop callback, with a three-second limit. In the PiP retest, both station changes, HLS and cleanup completed. The automatic image comparison failed because the picture was in the corner. Visual inspection confirmed the synthetic bars in the PiP window and back in the player after switching stations.

The simulator continuity flag already kept AVPlayer inline. Apply it to mpv too so the same central colour-bar comparison checks both engines. Device builds keep PiP. The separate English audiobook UI test passed on the phone simulator.

The final inline iPadOS 27.3 simulator run passed, including both image comparisons, the two station changes, HLS and teardown. Check the PiP handoff on hardware as well.

### Hardware follow-up on build 48

A viewer confirmed an MPV station card on an iPhone. The middle action was Stop. Play afterwards went to another app. This follows the teardown path in **06** and breaks the intended **01 ↔ 02** pause and resume path. Keep Close in Kater as the way to end the session. For live TV offer the system Play, Pause and Toggle commands and disable Stop. Keep Stop available for on-demand video and audiobooks. Repeat on the phone because iOS chooses the controls it presents.

The phone simulator retest passed. Stop was enabled for the episode and disabled during live playback. Pause, Play and two Toggles kept the same connection. Next, Previous, HLS and cleanup also passed.
