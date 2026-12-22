# Switching apps during a download

A listener wants to save all of *Die letzte Fähre* for a trip and use another app while it transfers. The [previous phone confirmation](native/travel-phone-confirm.png) asked them to stay in Kater. Keep the title, size and single confirmation. Let people switch apps and return to the same selection with updated progress. Only offer offline playback once all required files pass verification. A deliberate pause must survive switching apps.

## Before implementation

The local editable file `design/Background downloads.figcraft` extends the [travel walkthrough](DOWNLOADS.md) for iPhone and iPad. In FigCraft Present, start at 04 for the book, 24 for an episode or 25 for a film. Both pages use the local iOS and iPadOS kit. The headless Present walk covered the endpoints of 728 links across 136 reachable frames. Every frame has a path back to a start.

- Confirm at 05, cancel back to 04 or press F for storage recovery at 13. At 06 press B to simulate switching apps. Return from 61 to 64 and check the same listening position with more bytes saved. Pause at 66, keep or discard the partial copy at 67, or resume to 64. Enter advances through verification at 39 to 08. Press 2 for offline detail, play and return.
- At 61 press F for a lost connection at 65. Retry or cancel. Compare an empty library at 12 and a partial transfer at 31.
- Confirm the original at 59 or 60. Keep the embedded-track limit. From 26 or 27 press B, then return from 62 or 63 to the saved video at 28 or 29. Escape goes back.

Frames 61–63 illustrate elapsed time outside Kater. There is no new in-app screen or custom control. The first draft lost progress when pausing after the switch and reused the book cover for video. Separate paused states and the matching artwork correct those paths. Mac retains its foreground transfer, Apple TV has no local downloads and CarPlay has no affected controls.

[Book confirmation](previews/background-book.png) · [Return to the book](previews/background-return.png) · [Film confirmation](previews/background-film.png)

## Native verification

The simulator checks for switching apps and locking the screen passed. Hardware and viewer observations remain open.

### iPhone 17e simulator, iOS 27.2

| Step | FigCraft | German app on English system |
| --- | --- | --- |
| Confirm a book | [05](previews/background-book.png) | [Before](native/travel-phone-confirm.png) · [after](native/background-phone-confirm.png) |
| Pause before switching apps | 07 | [Paused](native/background-phone-paused.png) |
| Return after completion | 61 → 64 → 39 → 08 | [Available offline](native/background-phone-saved.png) |

With a fresh library and no audio playing, the test signed into the slow local Audiobookshelf fixture, opened the book, confirmed the size, paused and resumed. It pressed Home about one second after both requests started. The two files (1,920,044 bytes each) reached their full sizes on disk about 41 and 42 seconds after Home. The server received the final book revision check before reactivation about 71 seconds after Home. Returning showed the same title, chapter selection and listening position with the saved indicator. No second transfer or manual restart was needed.

The native popover combines size and explanation in a single message. The German text wrapped without truncation at the default size. The system controls use the existing positions and the missing cover uses the standard placeholder. The subsequent test step to dismiss the deletion popover timed out after the saved state was verified. The test now waits for the button to become hittable and targets the system dismissal area.

The [iPhone 17e UI test](https://github.com/SebastianKater-Wegscheider/Kater/actions/runs/51025044102/job/157534414210) then passed the full sequence, including cancellation, return to [Downloads](native/background-phone-downloads.png) and removal. The external wake command failed in that job. The separate lock check below measured the simulator state directly.

### iPad simulator, iPadOS 27.2

| Step | FigCraft | English app with German system language requested |
| --- | --- | --- |
| Confirm a book | [05](previews/background-book.png) | [Confirmation](native/background-pad-confirm.png) |
| Return after switching apps | 61 → 64 → 39 → 08 | [Available offline](native/background-pad-saved.png) |
| Find the saved book | 03 → 48 | [Downloads](native/background-pad-downloads.png) |

The [iPad walkthrough](https://github.com/SebastianKater-Wegscheider/Kater/actions/runs/51015765215/job/157503042772) passed on a fresh simulator. The confirmation kept the file size and complete instruction visible. The English text wrapped inside the native popover. After pausing and resuming, the test pressed Home for 62 seconds. “Available Offline” appeared on return with “Nebelbank” still selected. Cancelling removal kept the book available. Confirming removal from Downloads left the empty list. This run supersedes a local runner abort before launch.

The first [iPad mini lock run](https://github.com/SebastianKater-Wegscheider/Kater/actions/runs/51018831391/job/157513354871) measured zero complete WAV files before locking, two complete files of 1,920,044 bytes each before wake, and the same saved book afterward. Both server responses finished before wake. The lock and unlock commands took 77 seconds together, overlapping the original one-minute wait. The later check for the removal dialog failed. A two-minute interval now separates the system gestures from the app interaction.

An exploratory run on the dual-screen iPhone simulator could not establish that pressing Home had put the app in the background. It stopped before testing the download result. The single-screen iPhone 17e and iPad mini use the standard iOS runtime.

### Direct lock checks

These checks used the same player and download sources with a local test entry point in a separate simulator container. It signed into a fictional Audiobookshelf library, started the normal listening download and recorded scene state and availability. No playback or debugger kept the app active. The test sampled the SpringBoard lock state, file sizes and fixture responses. The test entry point and simulated button controls are absent from the shipped app.

On iPhone 17e the two WAV tracks were 11,520,044 bytes each. The lock state changed from 0 to 1 while no track was complete. The first track was saved 86 seconds after the lock. The request for the second track started 34 seconds later. The system retried the second transfer. While the screen was still locked, the first file and both staged ranges of the second file matched the source byte for byte. The two ranges were 8,388,608 and 3,131,436 bytes.

After about seven minutes locked, the same process returned to the [library with one download](native/background-phone-return.png). Kater assembled the remaining ranges and reported the book available within a second of becoming active. Both final files matched the source. There were no further requests for audio after unlocking. The system can defer final assembly until the app wakes.

On iPad mini, the device locked less than 30 seconds into the two transfers. Both 1,920,044-byte tracks arrived while SpringBoard reported a locked screen. The staged data matched the fixture. After unlocking, the same process returned to the [library with one download](native/background-pad-return.png). The saved copy was available in under two seconds. Both final files matched the source, with exactly two audio requests over the full run.

To repeat the UI walkthrough, run `scripts/audiobookshelf-fixture.py --slow-downloads` and `AudiobookUITests/testBackgroundBookDownload` on a fresh simulator. For the lock check, press the simulator lock button during the transfer, verify the lock state while measuring the files and unlock before the two-minute return. The longer isolated iPhone check used 48 kHz mono 16-bit PCM and 99,000-byte writes every half second. The iPad check used 8 kHz PCM and 9,200-byte writes at the same interval. Keep scheduling observations separate from transfer correctness.

### Checks and remaining coverage

The iOS simulator build passed with localisation extraction (805 compiler keys, 131 dynamic keys). The Swift run on GitHub reported 257 core and eight player tests with 46 conditional skips. The dedicated loopback run exercised 18 core and one player test, including multi-range assembly, a server ignoring Range, following tracks, denial and cancellation. Loopback tests use an ephemeral session. The phone exercised the system background session.

Physical screen lock and provider checks are tracked in [#40](https://github.com/SebastianKater-Wegscheider/Kater/issues/40). Termination under memory pressure, hardware VoiceOver, an uncoached viewer and extended network interruption remain open. The new video wording shares the native dialog, but its rendering and an end-to-end Jellyfin transfer still need device comparison.
