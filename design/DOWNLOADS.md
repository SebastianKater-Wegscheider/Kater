# Taking media on a trip

## Before implementation

A viewer saves a specific movie, episode or book, leaves home and reopens Kater. The primary action should resume the matching copy immediately, with a way back to the same selection. One unavailable server must leave other sources usable. Only complete, authorized items count as playable. Pausing keeps the saved data. Removal requires confirmation.

The local editable file is `design/Downloads unterwegs.figcraft`. The iPhone, iPad and Mac pages cover the clients with local storage. Apple TV has no managed downloads. This review does not change CarPlay navigation. In Present, start at 00, 01 and 02 for full, partial and unavailable service. Check the return path after each title. Use Escape to return. The walkthrough uses fictional titles. The 144 frames and 735 connections were checked with FigCraft Present before the interface changes.

## Primary playback · #10

[Offline Home](previews/travel-phone-home.png) · [Selected episode](previews/travel-pad-episode.png) · [Film](previews/travel-mac-film.png)

From 02 open the saved episode in 17 or movie in 18. Compare the reachable stream in 19 from 01. From 24 and 25 compare a server selection with a completed transfer in 28 and 29. The primary action keeps the title identity, playback controls and queue. A deliberate server version selection still requests that version. A missing next episode should end the session if its server is unavailable.

On the original Mac build, two independent fixture servers supplied different videos with the same item number. With one listener closed, Continue failed while the local file opened at 18:42. Both videos opened from Downloads with both listeners closed after restoring the library. These checks used SwiftUI hosting views, Kater playback and AVPlayer. They did not exercise a production service.

The revised Mac fixture run opened the original through ordinary playback with one source down. After restoring with both sources down the film resumed at 02:12 and the episode at 18:42. Local playback, pause, a seek and re-opening reached 02:58 and 19:28. A unit test checks edition and account mismatches.

## Open review

Hardware airplane mode, extended hybrid playback, interruption by calls, accessibility with assistive technology and an uncoached trip remain separate checks. No viewer wrong turn has been recorded. Keep the review open until those checks are available.
