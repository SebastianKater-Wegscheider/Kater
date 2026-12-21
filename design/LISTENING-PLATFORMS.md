# Listening on iPad, Mac and Apple TV

> Implementation review open. Keep Apple UI kit components inside eligible Apple platform mock-ups. See [preview limits](previews/README.md).

## Task and criteria

Alex has heard the beginning of *Die letzte Fähre* on the phone. On another device, connect the same Audiobookshelf account, check the collection and resume from Home. Find *Morgenrot* in the library and by narrator. Change chapters, set a timer, return to browsing, then resume on a different device. Hide the books and confirm that the video filters are still there. Cancel a removal before testing confirmed removal in a disposable profile.

- Offer Audiobookshelf on first launch and in source management. No books, listening history, scan or empty category before explicit opt-in on each device and profile. Empty libraries, failures, HTTP warnings and cancellation must leave the existing profile usable.
- Show a single resume action and a way to open the full collection on Home. Make it reorderable. Without progress, show only the collection link. Books-only profiles start in the collection. Mixed profiles retain video selection and filters. Include books in unfiltered search.
- Keep the chapter, speed and sleep controls. Reconcile conflicting positions before playback. Stopping, starting video or changing profiles ends listening and checkpoints it. Retrying never changes the selected recording. No personal device name in the request.
- iPad uses the phone's adaptive sheet and tab accessory, including narrow windows. Mac keeps its sidebar and uses a sheet with a bottom accessory in the main window so that the sidebar and toolbar remain available. Space operates the player when it owns the sheet. Escape minimises it. Apple TV uses focusable rows and a full-screen player. Play/Pause toggles audio. Back saves and stops, returning to the initiating row. Keep the system Top Shelf free of books. The in-app Home row follows the new request across devices, superseding the earlier TV study.
- iPhone retains the [existing setup, transport](AUDIOBOOKS.md) and [Home interaction](COMPACT-HOME.md). CarPlay has no new dashboard or navigation.

The starting points are [iPad Library](native/ipad-entry-library.png), [Mac Home](native/mac-compact-home.png), [Apple TV first launch](native/tv-first-run.png) and [Apple TV Home](native/tv-home-43.png). The earlier [iPhone study](AUDIOBOOKS.md#present-walkthrough) compares library selection and transport on each screen. At the start of this review, only the phone offered and restored the connection.

## FigCraft review before implementation

Start on **20 First launch** or **05 Home** on the iPad, Mac and TV pages in the local editable `design/Listening across devices.figcraft`. The two local Apple libraries resolved. TV uses illustrated focus with high contrast. Walked the linked frames with the FigCraft CLI in Present mode, with every transition in the walk checked against the saved links. The first pass had 84 frames. It sent the second book to the first recording and mixed setup failure with playback retry. The revision splits these paths, including a return to the selected library item. The second pass covered all 96 frames, 555 valid links and 195 presentation steps.

- 20 or 00 → 01 → 02 → 03 → 04 checks the server and confirms the book count. H tries HTTP. F and E during checking exercise retry and an empty result without saving. 15 → 17 checks hiding. 15 → 16 checks cancelling or confirming removal.
- 05 → 22 → 06 resumes. Use Enter for load completion, Space for pause and Escape for Back. 08–10 show chapters, speed and timer. 26 is the minimised player on Mac and iPad. On TV return to the initiating row and leave focus movement to the system. 31 represents a return from Library. The actual controls will use scalable system styles and existing TVRowStyle focus contrast.
- 18 → 11 → 30 checks search and a book without artwork or chapters. C and F at 22 exercise conflicting positions and offline retry. 27 covers an unsuccessful progress write. The walkthrough simulates playback states and selection. Check timestamps with a running player.

| Device | Sign in | Library | Home | Player |
| --- | --- | --- | --- | --- |
| iPad | [01](previews/ipad-listening-1.png) | [04](previews/ipad-listening-4.png) | [05](previews/ipad-listening-5.png) | [06](previews/ipad-listening-6.png) |
| Mac | [01](previews/mac-listening-1.png) | [04](previews/mac-listening-4.png) | [05](previews/mac-listening-5.png) | [06](previews/mac-listening-6.png) |
| Apple TV | [01](previews/tv-listening-1.png) | [04](previews/tv-listening-4.png) | [05](previews/tv-listening-5.png) | [06](previews/tv-listening-6.png) |

## Native review

The Xcode 27.2 Debug builds use the AVPlayer configuration from `testflight.yml` in a separate local source copy. No personal server, credentials or profile data were used.

### Mac

A local AppKit harness linked the Mac target's Debug objects and displayed the SwiftUI screens offscreen. Each run used a new, disposable Keychain service, preferences suite and a loopback server with silent audio. The captures use explicit SwiftUI locales and omit the parent window's toolbar. The inactive window mutes the accent colour. The first pass revealed a low-contrast native speed menu and English controls inside a German sheet.

| Task | FigCraft | Running SwiftUI views |
| --- | --- | --- |
| Connect a source | [01](previews/mac-listening-1.png) | [Empty sign-in form](native/mac-listening-signin.png) |
| Browse the collection without video | [04](previews/mac-listening-4.png) | [German](native/mac-listening-books.png) · [Narrow English, dark](native/mac-listening-en-books.png) |
| Continue and minimise | [05](previews/mac-listening-5.png) | [Home](native/mac-listening-home.png) · [Paused mini player](native/mac-listening-mini.png) |
| Operate the player sheet | [06](previews/mac-listening-6.png) | [German player](native/mac-listening-player.png) |

Passing the app locale into the sheet and using borderless Mac menus fixed the player copy and contrast in a second capture. The offscreen bitmap omits system glass in the bottom toolbar. The attached sheet handled Space twice to resume and pause, and Escape returned to the mini player. These were key equivalents sent directly to that test window.

The harness logged in, enabled five playable books, matched a narrator, resumed at 97 seconds, verified playback advanced in chapter two, paused, skipped across a file boundary, set speed and chapter sleep, minimised and stopped. A separate login read back the reported 127.24 seconds. Hiding cleared search and playback. Re-enabling and restoring loaded the saved books. Removal cleared the connection. A separate check exercised the production row order code for old, duplicate, hidden and reordered rows.

The MediaCore suite ran with the rotating loopback fixture enabled. Xcode's summary counted 205 passed, 40 skipped and zero failed. The revised round trip syncs at 132 seconds, rewinds and closes at 105 seconds. A new login found 105 seconds in both the Home candidate and the opened session.

### Apple TV

The Apple TV 4K 1080p simulator ran tvOS 27.2 in English with German selected in Kater. The playback run used an isolated copy with a temporary loopback login during restoration. The sign-in form and first source were exercised separately. No test login is part of the production sources.

| Task | FigCraft | Simulator |
| --- | --- | --- |
| Choose a source and return | [01](previews/tv-listening-1.png) | [First launch](native/tv-listening-setup.png) · [Login](native/tv-listening-signin.png) |
| Find and resume a recording | [04](previews/tv-listening-4.png) | [Focused Library action](native/tv-listening-library.png) |
| Pause and return | [06](previews/tv-listening-6.png) | [Player](native/tv-listening-player.png) · [Paused](native/tv-listening-pause.png) · [Return](native/tv-listening-return.png) |
| Move from Home to the complete collection | [05](previews/tv-listening-5.png) | [Home](native/tv-listening-home.png) · [All books](native/tv-listening-all.png) |

First the test moved Down in the open system sidebar. Selecting Library first reached the action. The next run reached playback, where rewind started with focus and Stop extended below the first viewport. The revision focuses Play/Pause on the first successful load, reserves less space for the cover and removes the extra title. The focused Home progress indicator now uses the primary colour. The next simulator run passed. The remote paused, Back closed the session at the paused position and focus returned to Continue Listening. Selecting Home, opening All Audiobooks and returning worked. The test server recorded a sync and close at 99.22 seconds.

The revised local prototype reflects the central transport focus and the single playable Home row in place of a redundant second action. Repeated 195 Present steps across 96 reachable frames and checked 548 links. The native Mac and iPad heading places the collection link alongside the title when it fits.

The initial system sheet truncated the provider name and Close in German. A full-screen form kept both the address and Back visible, but allowed the welcome page to show through. The final form has an opaque background. Repeated `testFirstConnectionChoices` with the unmodified test build, moving down through all six source choices, entering each form and returning, then moving back up. The test passed. The simulator used the remote for navigation and a temporary automatic login for playback. Entering credentials with the TV keyboard remains open.

### iPad

The [German welcome screen](native/ipad-listening-setup.png) in the iPad simulator shows Audiobookshelf directly between Plex and Live TV, as planned for frame 20. The screenshot was taken during launch. The automated test stalled while launching Kater. After more than 15 minutes and with less than 400 MB of disk space left, the run was stopped and the temporary simulator removed. The [sign-in form](previews/ipad-listening-1.png), [collection](previews/ipad-listening-4.png), [resume action](previews/ipad-listening-5.png) and [player](previews/ipad-listening-6.png) still need a native comparison. This run provides no evidence of playback or progress transfer on iPad.

### Coverage and remaining checks

KaterMac built in Debug. KaterMobile and KaterTV built for simulator testing. All three builds used `SWIFT_EMIT_LOC_STRINGS=YES`. Running `python3 scripts/check-localizations.py` against the collected compiler output passed with 1,021 entries, 126 dynamic keys and 837 compiler keys.

Keep the review open for the full iPad walkthrough, the iPhone regression run after the shared code changes, a regular Mac window, TV keyboard entry and a handoff between physical devices. Repeat with opposite app and device languages, resized windows, long names, both appearances, larger text, increased contrast, VoiceOver and reduced motion. Check offline recovery, retry, conflicting progress and profile changes in the running apps. No hardware or [uncoached viewer session](../ALPHA.md#1-design-that-evening-in-figcraft) was part of this review. A viewer's first wrong turn is still unknown.
