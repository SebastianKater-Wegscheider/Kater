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

The revised Mac row and detail use native borderless controls. The Mac fixture repeated the cross-file seek and later sync with the new row. The profile storage test saved two copies of the same book concurrently with different completion states. Truncation invalidated one copy. Disconnecting that profile left the other intact. The first mobile simulator runs stalled during startup. The mobile runtime review remains open.

## Open review

Hardware airplane mode, extended hybrid playback, interruption by calls, accessibility with assistive technology and an uncoached trip remain separate checks. No viewer wrong turn has been recorded. Keep the review open until those checks are available.
