# Connecting a large Xtream lineup

[Issue #73](https://github.com/SebastianKater-Wegscheider/Kater/issues/73) · [Preview restrictions](previews/README.md)

A viewer has filled in Xtream Codes and chooses **Connect**. They want to know whether the app is still working, how many channels it found and when they can browse. On Mac the original form leaves the fields above a spinner and a single connection message through the whole import. The first lineup and its TV guide are separate requests. A valid list can survive a missing guide.

## Walkthrough plan

- Start in the connection form on iPhone, iPad, Mac and Apple TV. Make the active step, elapsed time and Cancel visible together at the top, even in a short window. Return to the filled form on cancellation or failure. Back leaves setup.
- Show a count only after checking and deduplicating the lineup. Keep the timer running across steps. Change the status when the guide finishes and Kater prepares Live TV. Keep other providers and a usable cached lineup available.
- On success, close the form and open Live TV from the existing destination. When a saved account has no channels yet, explain the same work in the empty Live TV view. Leave the existing refresh and retry actions in place. Check guide failure, empty responses, and a wait longer than a minute.
- Use native controls, system typography and no extra motion. Check that Cancel stays reachable and that VoiceOver can read the operation without continuous timer announcements. No destructive operation or new navigation is involved. CarPlay has no connection form or empty Live TV browser.

## FigCraft review before implementation

Start at **00 Connect** on each of the iPhone, iPad, Mac and TV pages in the local `design/Xtream loading.figcraft`. A scripted FigCraft Present walkthrough followed the frame links on all four pages (140 steps, 56 frames, 180 valid links, both local Apple libraries resolved). The clock and network replies are simulated. This is a review of a revised setup flow, with no uncoached participant observations.

- Advance the status area from 01 sign-in through 02 groups, 03 channels, 04 guide and 05 preparation. In the app these transitions are automatic. The count first appears at 04. Return from 06 Home through 07 Live TV. Use M on 04 for 08 without a guide.
- Cancel on 04 returns to 00 with the details preserved. Back reaches 12 Sources. F on 01 and E on 03 show the existing recovery forms at 09 and 10. Connect restarts the timer. S from 06 opens 11 for an empty saved connection. F there reaches 13, where Refresh starts another attempt.
- Keeping the fields above the spinner risked hiding the status and Cancel on compact displays. Show only the active task in the form while connecting. Keep Cancel in the same focus position between steps, with no focusable timer. Preserve native navigation, dismissal and focus controls. For saved accounts, retain the current screen and navigation while refreshing. Leave other lineups usable.

## Mac comparison

| Original form | Proposed guide step | Native guide step after a minute |
| --- | --- | --- |
| ![The spinner below the account fields gives no step information](native/xtream-before.png) | ![Elapsed time, count and Cancel in frame 04](previews/xtream-Mac.png) | ![German guide step showing 12,480 channels at 1 minute 7 seconds](native/xtream-guide.png) |

An offscreen Mac harness rendered the actual 520 × 570 SwiftUI form with synthetic fields. The fixture supplied 12,480 unique channels and streamed a guide for 70 seconds. At 1 minute 7 seconds the German form still showed the guide step, the count and Cancel. Compare the [light English form](native/xtream-english.png), [empty lineup](native/xtream-empty.png) and [unreachable provider](native/xtream-retry.png). Both errors restored the entered values and Connect. With an empty guide, the fixture established the connection. In the native grouped form the standard Mac button stays left aligned under the message. There is no custom progress control or estimated finish time.

## Regression coverage

The [loopback checks](../scripts/check-files.py) passed 20 tests. The new [Xtream test](../Tests/MediaCoreTests/GuideCacheTests.swift) observes the ordered steps, counts only valid unique channels, keeps the count on guide failure, and checks that cancellation and empty results stop the sequence. Its short scripted replies are distinct from the separate 70-second native check. The serial Swift run with storage fixtures passed 251 tests and skipped 22 gated tests, including the loopback tests run separately.

The AVPlayer debug harnesses built for macOS, iOS Simulator and tvOS Simulator. The English and German check passed across the three builds with 1,182 entries, 136 dynamic keys and 939 compiler keys. The legacy iOS 15 compatibility app has a separate form outside this review.

## Platform comparisons

| Simulator | Original form | FigCraft frame 04 | Native progress |
| --- | --- | --- | --- |
| iPhone | ![Spinner below the account fields in the original compact form](native/xtream-phone-before.png) | ![Compact guide step and elapsed time](previews/xtream-iPhone.png) | ![The guide step and Cancel still visible after 63 seconds](native/xtream-phone-minute.png) |
| Apple TV | ![Connection details and spinner in the old Apple TV form](native/xtream-tv-before.png) | ![TV proposal with a channel count](previews/xtream-TV.png) | ![German guide step showing 12,480 channels with Cancel focused](native/xtream-tv-guide.png) |
| iPad | ![Previous iPad connection message below the fields](native/xtream-pad-before.png) | ![iPad proposal for the guide step](previews/xtream-iPad.png) | ![German channel step before a count is available](native/xtream-pad-channels.png) |

The simulator harness opened the native form directly with fictional details and a loopback provider. The German TV capture shows Cancel with initial focus and the guide step at ten seconds. An [English provider error](native/xtream-tv-retry.png) restored the form, including Connect and the entered values. On iPad the German form was still fetching channels at ten seconds. The earlier step has no count. The [English iPad capture](native/xtream-pad-contrast.png) shows the hint, clock and Cancel in dark appearance with increased contrast and an accessibility text size. The app and simulator used opposite language settings. Captures that only showed app launch or the system home screen were excluded.

After two simulator timeouts, a fresh iPhone 17e simulator reached the guide step. Compare the German form [at 18 seconds](native/xtream-phone-guide.png) and at 1 minute 3 seconds. The clock advanced in place while the 12,480 channel count, explanation and Cancel remained visible.

With [larger English text and increased contrast](native/xtream-phone-large.png), the hint wrapped to three lines without pushing Cancel off the screen. A [failed request](native/xtream-phone-fail.png) and an [empty lineup with German UI](native/xtream-phone-empty.png) restored the values and the Connect button. The end of the footer fell below the visible form at this size. The empty response produces the existing generic format error. There is no dedicated empty-lineup message.

The flattened previews use Apple template elements that must stay inside eligible Apple UI mock-ups. See the [design source rules](README.md#design-sources-and-limits).

## Open checks

The review remains open for saved-account refresh and replacement during a load, the full return path after cancellation and retry, keyboard and remote focus movement, reduced motion, VoiceOver order, and checks on physical devices. The prototype and synthetic harnesses cannot establish those results.
