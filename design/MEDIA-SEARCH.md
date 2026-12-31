# Search by media type on iPhone

31 December 2026 · [#198](https://github.com/SebastianKater-Wegscheider/Kater/issues/198)

## Before implementation

From the magnifier, search the connected libraries for a film called *Harbour Lights*. Also try a series, an episode, a book and two different albums with the same name. The first wrong turn in the baseline was a long list of songs under a provider name. The matching movie and series were below the fold under the same general heading. Searching for only a film could still leave a music service and its empty state at the top.

| Before in the simulator | Video | Further down | Music |
| --- | --- | --- | --- |
| ![Provider and tracks first](native/search-media-before.png) | ![Movies and TV shows](previews/search-media-top.png) | ![Episodes and audiobooks](previews/search-media-lower.png) | ![Artists, albums and songs](previews/search-media-music.png) |

Open the local editable **Media Search.figcraft** at R000 (English) or R044 (German). The linked Present walkthrough covered all 392 hotspots across 88 frames. Offsets 1–4 show the same results at successive scroll positions. Use the poster, book, artist or album to open that specific edition and go back. Choose an episode, song or live match to use its existing playback action. The service and media menus lead to a filtered view. Offsets 5–11 cover a single group, filters, partial failure, retry, cancellation, a miss and larger text. At 12–14 choose Catalogue and submit separately, then return to the local results. The search field and scrolling are represented by linked states. Native search has its own keyboard and clear button.

- Put one horizontal shelf under each populated heading. Keep cinema artwork at 16 by 9, book jackets and albums square and artist portraits round. Use system controls, regular section gaps and the existing item actions. Neither an unconfigured service nor an empty category should have a heading or message.
- Keep results in a stable media order, even when music answers first. Retain the identity of each edition and account. A partial failure belongs below the available matches. Only a wholly empty, completed search has a single empty state. A new search or a change of source invalidates the old answer.
- The compact mixed and music search is iPhone only. The existing iPad, Mac and Apple TV search and focus paths are unchanged. The older mobile target and CarPlay have separate entry points. External discovery is opt-in. The local search must not submit a catalogue request.

## Refinement before the second pass

The running selector could narrow by movie, series or music while audiobooks had no equivalent. The revised Present task adds [a book-only result](previews/search-media-books.png) and music choice from either the type menu or source selection (offsets 6, 7, 42 and 43). Reset brings back the same mixed query. In mixed search an episode needs a matching title, original name or number. Searching specifically for episodes still accepts the series name.

## Running comparison

| Mixed results | Lower shelves | Songs and albums |
| --- | --- | --- |
| ![Video and shows first](native/media-rows-top.png) | ![Episode and book results](native/media-rows-lower.png) | ![Two album editions and individual songs](native/media-rows-songs.png) |
| ![One film, no other heading](native/media-rows-film.png) | ![Book metadata and chapters](native/media-rows-book.png) | ![Partial outage with a matching series](native/media-rows-outage.png) |

[Large English text with increased contrast](native/media-rows-large.png) shows the first two video shelves at compact width. The native filters use menus and the system supplies the clear button, keyboard and back button. A query keeps its local spelling and result context when closing a film, album or book. A type without a configured source is omitted from the compact type menu. Music appears in fixed source order within each type. Tapping a song builds a queue from that account alone.

- The iPhone simulator exercised German in a light English environment and English in a dark German environment at an accessibility size. The mixed test checks the order, absence of service headings, book-only and music-source selection, opening a book and finding its chapters, opening the album, returning, a movie-only result, one global miss, a delayed music search, switching filters and retrying an outage. The initial local book fixture served covers alone. Adding chapter and file metadata made it possible to assert the actual detail instead of accepting an error screen.
- The wide iPad regression and native Mac build cover the shared code. Both catalogues and emitted keys were checked. The storage-enabled test run reported 357 core and 13 application cases across the two suites, including 27 environment-dependent skips. The search test checks the difference between an episode title and the series name. Simulator data and artwork are fictional.
- The screenshots are simulator observations. Spoken VoiceOver, an independent viewer walkthrough, physical devices, profile restrictions, a private saved list and explicit book catalogue expansion are outside this result. The broader review in #198 stays open.
