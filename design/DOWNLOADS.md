# Taking media on a trip

## Before implementation

A viewer saves a specific movie, episode or book, leaves home and reopens Kater. The primary action should resume the matching copy immediately, with a way back to the same selection. One unavailable server must leave other sources usable. Only complete, authorized items count as playable. Pausing keeps the saved data. Removal requires confirmation.

The local editable file is `design/Downloads unterwegs.figcraft`. The iPhone, iPad and Mac pages cover the clients with local storage. Apple TV has no managed downloads. This review does not change CarPlay navigation. In Present, start at 00, 01 and 02 for full, partial and unavailable service. Check the return path after each title. Use Escape to return. The walkthrough uses fictional titles. The 144 frames and 735 connections were checked with FigCraft Present before the interface changes.

## Primary playback · #10

[Offline Home](previews/travel-phone-home.png) · [Selected episode](previews/travel-pad-episode.png) · [Film](previews/travel-mac-film.png)

From 02 open the saved episode in 17 or movie in 18. Compare the reachable stream in 19 from 01. From 24 and 25 compare a server selection with a completed transfer in 28 and 29. The primary action keeps the title identity, playback controls and queue. A deliberate server version selection still requests that version. A missing next episode should end the session if its server is unavailable.

On the original Mac build, two independent fixture servers supplied different videos with the same item number. With one listener closed, Continue failed while the local file opened at 18:42. Both videos opened from Downloads with both listeners closed after restoring the library. These checks used SwiftUI hosting views, Kater playback and AVPlayer. They did not exercise a production service.

The revised Mac fixture run opened the original through ordinary playback with one source down. After restoring with both sources down the film resumed at 02:12 and the episode at 18:42. Local playback, pause, a seek and re-opening reached 02:58 and 19:28. A unit test checks edition and account mismatches.

## Availability · #12

[FigCraft recovery](previews/travel-mac-check.png) · [Mac fixture after truncation](native/travel-mac-check.png)

Start at 03, press D for 30, then check 37 and 38. The native list keeps an unavailable item outside the playable count. The check action validates the local file. Removal uses the existing destructive confirmation before a new download. This keeps the original and pending position intact. The catalogue and local file are separate checks. An outage alone preserves the known catalogue. A successful empty response leaves a cleanup row. A rejected login hides the account.

Tested local completion, a paused transfer, a 512-byte truncated copy, removal, lost access and an empty refresh on Mac. Opening the list, restoring and returning to the app check the saved verification marker, regular file and length. Full byte verification happens during download. The app does not reread every full movie at launch.

## Downloading an audiobook · #13

[FigCraft book](previews/travel-phone-book.png) · [Mac offer](native/travel-mac-offer.png) · [Saved book](native/travel-mac-saved.png) · [Downloads](native/travel-mac-booklist.png)

From 04 open 05, check the size at 06 and confirm. Follow 07, 39 and 08 to 16. Check the chapter in 09 and the return to 22. Inspect 13 for storage, 14 for deletion and 15 for cancellation. We used the native confirmation dialog and kept the size with the secondary action. The main listening action stays in the same position. The local player uses the book clock for progress and chapter jumps.

The Mac fixture saved two silent files and three chapters. After relaunch with a failing server, playback continued at 01:37, crossed 02:00 and reached the third chapter at 02:30. Reopening kept 02:30 and the server received the position after reconnecting. An interrupted book with one saved file resumed after relaunch. Hiding the source hid the book. A refused download never counted as playable. A separate single-file M4B without chapters opened as a 240-second session. The transfer requires the app to stay open. Series batches and background scheduling are outside this change.

### Revision of the saved row

[Mac list design](previews/travel-mac-books.png) · [Menu on iPhone](previews/travel-phone-menu.png) · [Revised Mac list](native/travel-mac-booklist.png)

The first Mac list placed playback, availability and deletion on separate lines. The first viewer objection was the detached delete button. In Present, the revised local file has 156 frames and 845 checked connections. Review 03 → 48 → 49, cancel back to 03 or remove to 50. For a saved detail page, follow 08 → 51 → 14. The cover and title lead to the book. Play has a separate target on the trailing edge. Only the native menu offers removal and a confirmation follows. Retain the progress bar and a separate pause or resume action during transfer. The compact layout may move the controls below the title when text grows.

The revised Mac row and detail use native borderless controls. The Mac fixture repeated the cross-file seek and later sync with the new row. The profile storage test saved two copies of the same book concurrently with different completion states. Truncation invalidated one copy. Disconnecting that profile left the other intact. The first simulator runs stalled during startup. The later touch checks below used one disposable simulator at a time.

## Home and saved titles · #14

Start at 00 and 01. Check the first locally playable recording in 02, an empty device at 12 and a partial transfer at 31. Follow 03 → 52 or 53 to review video options, then 54 or 55 for confirmation. Cancel back to the list or remove to 56 or 57. Inspect 58 for pending positions. The revised file has 177 reachable frames and 1,090 checked connections in Present. Use the same trailing Play and More controls across saved items. Keep pending positions accessible without repeating every offline warning above the usable sources. Genuine conflicts must remain visible.

[Phone list](previews/travel-phone-list.png) · [Partial outage](previews/travel-phone-mixed.png) · [Offline Home](previews/travel-phone-home.png)

The initial fixture had separate controls under each video. The revised list aligns artwork, metadata, playback and the native options menu. Home keeps a compact list of direct play actions rather than featuring one title over the others. While a source check is unresolved the app leaves normal browsing available. No public internet probe is involved. A successful response restores normal browsing in place. A failure only affects that source.

The hosted Mac walkthrough used two local Jellyfin fixtures sharing an item ID and a separate Audiobookshelf fixture. The app moved from normal to partial availability, then to local playback with two videos and one book. A cold launch returned the same three usable copies. Reconnecting just one host restored partial browsing. Retrying the remaining two restored regular Home. A paused episode counted as zero. Check the per-source login prompt under Library for a revoked account.

| Task | Native comparison |
| --- | --- |
| 04 → 08 → 51 | [iPhone before](native/travel-phone-offer.png) · [saved](native/travel-phone-saved.png) · [menu](native/travel-phone-menu.png) |
| 03 → 48 → 49 | [iPhone list](native/travel-phone-downloads.png) · [iPad list](native/travel-pad-downloads.png) · [iPad confirmation](native/travel-pad-remove.png) |
| 00 → 01 → 02 | [Mac with one reachable server](native/travel-mac-mixed.png) · [Mac local playback](native/travel-mac-home.png) |
| 03 and 31 | [Combined list](native/travel-mac-ready.png) · [Paused transfer](native/travel-mac-pause-home.png) |
| 24 and 29 | [Episode action](native/travel-mac-episode.png) · [Saved film](native/travel-mac-movie-en.png) |

On the iPhone simulator the app used German with English system settings. On the iPad simulator the app used English with German system settings. Both sessions used a test-only loopback sign-in shortcut in a separate build directory. The UI tests opened the book, confirmed its size, waited for completion, cancelled removal on the detail page, returned to the library, opened Downloads and confirmed removal there. The final combined list puts the author and size under the book because the section already indicates availability. The Mac fixture also checked the list at narrow width and an accessibility text size.

The original confirmation on iPhone displayed only its first text view. A single localized message now includes the title, size and [instruction to keep the app open](native/travel-phone-confirm.png). A second iPhone run exercised the new regression helper in `AudiobookUITests.testBookDownload` after fixture sign-in and verified the corrected presentation. The automated test used the shortcut for sign-in, so this run does not cover the initial account setup.

Debug builds for iOS, macOS and tvOS passed with compiler string extraction. The Swift run reported 254 core and eight player tests, including 45 conditionally skipped fixture checks. The dedicated file checks ran 17 tests and a separate single test. Tests against personal servers, a full hardware flight and background scheduling are outside those results.

## Open review

Hardware airplane mode, extended hybrid playback, interruption by calls, accessibility with assistive technology and an uncoached trip remain separate checks. No viewer wrong turn has been recorded. Keep the review open until those checks are available.
