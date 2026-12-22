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

Review open. Simulator, hardware and viewer observations are recorded separately.
