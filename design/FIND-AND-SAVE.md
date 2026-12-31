# Find a title and save it on this device

**Design review open · [#188](https://github.com/SebastianKater-Wegscheider/Kater/issues/188).** This study asks whether a listener can find an album among four items with the same title, save it privately and return to it later. The ordinary flow uses the active profile’s connected libraries. There is no request service, external catalogue or account prompt on that path.

## Discover and Saved for Later

| Discover | Album detail | Saved for Later | Remove |
| --- | --- | --- | --- |
| ![Music and unwatched film from the library](previews/find-save-discover.png) | ![Separate Play and Save for Later actions](previews/find-save-album.png) | ![A saved album on this device](previews/find-save-saved.png) | ![German confirmation explaining that the album stays in the library](previews/find-save-remove.png) |

Start in Discover. Choose the studio album *Harbour Lights* by Mara Vale, then Save for Later. Go back and open Saved for Later. Select the album to play it. Go back again, choose Remove from Saved and cancel. Check that the entry is still present. Repeat and confirm. The list should now be empty. Find the album again in Discover.

Keep the entry private to this profile and device. Store the library reference and check availability before opening it. Saving must never download media, edit a server favourite, change a playlist, sync a watchlist or send a request. Deleting the reference leaves library media alone. The illustration covers one album. Check a song, multiple saved entries, unavailable media and profile removal separately in the app.

## Returning to a private list across media

For [#198](https://github.com/SebastianKater-Wegscheider/Kater/issues/198), open the local editable `Private Saves.figcraft`. The English and German starts are S000/S021 on iPhone, S042/S063 on iPad, S084/S105 on Mac and S126/S147 on Apple TV. Start one frame later for Library. The [existing mixed search](MEDIA-SEARCH.md) and [album flow](#discover-and-saved-for-later) give the starting comparison.

Open a film, episode, recording, artist, playlist or station. Save it, return to Discover or Library and open Saved for Later. Check the programme time before tuning. Switch to a different profile and verify the previous profile's titles are absent. Return, cancel removal, then remove the reference. The media should remain in the library. Keep an unavailable reference removable without showing the old title or image. Keep the normal search field clearable and discard its text on profile changes. There is no stored query log.

In Present, all 536 links reached their intended frames. The drawings compress the existing media browsing screens and use one example for playback. Keep native menus for video and channels, the usual controls in book and music details, and one removal action per saved row. Preserve TV Back and Mac keyboard navigation. The list belongs to this profile on this device. A guest has a separate list. There is no transfer to a favourite, a playlist, a watchlist or a request service.

## New books and next episodes

Use the local editable `Discover Shelves.figcraft` to review the two additional sections in Discover, also available before entering a phone search. Start at D000/D011 on iPhone, D022/D033 on iPad, D044/D055 on Mac and D066/D077 on Apple TV. Open *The Glass Ferry*, start listening and return to the same shelf. Choose the next *Night Pier* episode and go back. Reuse the app's native book covers and episode cards with their normal captions and remote focus. Keep the existing type and source filters when searching.

The study isolates the two rows. With no dated books, no next episode or neither, omit each missing row and its heading. Start four, six or nine frames later to try these states. Present followed all 112 links, including each return. An explicit catalogue selection replaces these local rows. There is no catalogue request to populate them.

## Search a connected library

| Kater · current iPhone | FigCraft · four distinct results | One library offline |
| --- | --- | --- |
| ![Current German Search with filters and an unavailable source](native/iphone-search-order.png) | ![Song, album, film and book with the same title](previews/find-save-results.png) | ![German result list after the music library goes offline](previews/find-save-offline.png) |

Keep the system search field and the type and source menus from [Search order](SEARCH-ORDER.md). The compact result rows test whether people can distinguish a song, album, film and book by their secondary labels. Compare these with the current artwork grid. Retain the existing [search and guide continuity](SEARCH-CONTINUITY.md) when programme data changes. Keep unrelated results in place if one provider is offline.

1. Choose Search, then select the field to simulate entering *Harbour Lights*. Select the loading text to advance the response. Open each result, choose Play and go back twice. Each return should keep the query, result kind and selection. Check that the song opens *Harbour Lights* and the album starts with *Red Ferry*.
2. Select All to simulate choosing Music. Repeat with All Sources and Studio. Opening an item and returning should keep the scope. Choose the same menu again to reset it. These links show the result of a menu selection.
3. Choose the Library heading to simulate losing the music service. The movie and audiobook should stay accessible. Try Again restores the original result set. Select the field to simulate an unmatched query, then correct it. Clear returns to an empty field.
4. Save the album from its search result and return to the list. All four items remain visible. Choose Discover to find the saved album. Confirm that only this profile sees it.

| iPad | Mac | Apple TV |
| --- | --- | --- |
| ![German iPad Search](previews/find-save-pad.png) | ![Mac result list](previews/find-save-mac.png) | ![German TV search with the first result focused](previews/find-save-tv.png) |

On iPad compare the sidebar with a compact window. On Mac compare the list with the [existing grid](native/mac-search-order-en.png) using keyboard navigation in both directions. On TV compare [current keyboard and results](native/tv-search-order.png) with the result layout after entry. The TV examples illustrate initial row focus only. Verify focus restoration on a later result with the remote. Preserve query and position across playback. Reject a design that clears the list on a late reply, displays stale artwork from another profile or requires a wider catalogue to be useful.

## Separate request status examples

Start directly at [Request Status](previews/find-save-status.png) in Present. This separate group has no link from ordinary Discover, Search or Saved for Later. It illustrates an existing personal status with fictional local data. No request creation, identifier lookup, submission, polling or external availability check takes place. Keep unverified integrations outside the app under [#187](https://github.com/SebastianKater-Wegscheider/Kater/issues/187).

Select an example. Choose the Pending heading to simulate a decline and go back. Choose Refresh to advance to approval while the paired library still has no match. Refresh again for a near match. The item must remain unavailable. Check Again illustrates a later library scan with access to the exact edition. Only then show [View in Library](previews/find-save-available.png). Open it and return to the same status. Use Back to return to the list. The links compress time and alternative outcomes.

| Example | Why it still waits |
| --- | --- |
| [DroppedNeedle song](previews/find-save-song.png) | The available recording is live. The listener selected the studio song. |
| [DroppedNeedle album](previews/find-save-edition.png) | A later remaster does not establish access to the selected 2026 studio release. |
| [Seerr film](previews/find-save-film.png) | The library lists a different version. |
| [Seerr season](previews/find-save-season.png) | One episode cannot establish that the complete second season is accessible. |
| [ReadMeABook audiobook](previews/find-save-book.png) | The listener selected Lena Voss in German. An edition narrated by Nell Ward remains a separate recording. |

A shared catalogue indicator alone cannot establish that a request belongs to this profile. An approval alone cannot establish that the selected library can play it. Keep permission checks, account ownership and versioned service evidence separate from these examples.

## Walkthrough and evidence

Open the editable local `design/Find and Save.figcraft`. The table gives English and German starts. Original fictional previews follow the [design resource rules](previews/README.md).

| Platform | Discover | Search | Results | Status examples |
| --- | --- | --- | --- | --- |
| iPhone | F000 / F085 | F004 / F089 | F008 / F093 | F054 / F139 |
| iPad | F170 / F255 | F174 / F259 | F178 / F263 | F224 / F309 |
| Mac | F340 / F425 | F344 / F429 | F348 / F433 | F394 / F479 |
| Apple TV | F510 / F595 | F514 / F599 | F518 / F603 | F564 / F649 |

In Present, 184 scripted paths visited all 680 frames. The 1,280 simulated actions exercised 1,200 distinct links. The other 376 passed individual destination checks. A field in the saved results originally returned to the same frame. After fixing it, all eight layout and language combinations passed the clear and repeat search path. A separate reachability check verified that each layout’s 54 ordinary frames and 31 request status frames are disconnected.

These checks used simulated pointer input. The mock-ups have no database, audio, server calls or live keyboard. Native text entry, debounce, cancellation, error recovery, device-only storage, playback, accessibility, large type, light and dark appearance, contrast, reduced motion and physical remote checks remain open. Repeat in English and German with the opposite system language and record the first uncoached wrong turn. CarPlay has a [separate scope](https://github.com/SebastianKater-Wegscheider/Kater/issues/207).
