# Artwork and recommendations on mixed Home

31 December 2026 · [#236](https://github.com/SebastianKater-Wegscheider/Kater/issues/236) · iPhone

## Before implementation

A viewer coming back to Home wants to continue something or find a different title to watch tonight. In a short library with music connected, the previous page could end after a single resume item and the current book. The first wrong turn in the baseline was leaving Home just to see new additions. Keep continuation predictable, show a distinct library choice below it and return from details to the same shelf.

| Previous simulator | Mixed Home | Without taste history | Large text |
| --- | --- | --- | --- |
| ![Resume items only](native/home-personal-before.png) | ![Resume, book and a choice](previews/home-personal-mixed.png) | ![A recent addition](previews/home-personal-short.png) | ![Long title below the backdrop](previews/home-personal-large.png) |

Start **Personal Home.figcraft** locally at R000 (English) or R056 (German). The linked Present walkthrough covered 258 hotspots on 112 frames. Offsets 0–2 are the same Home scrolled down. Offset 3 adds albums, artists and playlists. Offsets 4–9 cover sparse activity, a fresh start, missing artwork, accessibility size, offline playback and retry or cancellation. Open an image, return to its row, then try the active book, all audiobooks, live station, a music collection and a title removed during browsing. The prototype uses linked positions to simulate scrolling.

- Keep Continue Watching at 16 by 9. Keep the larger jacket, remaining time, separate progress track and full-book link. When available, recent music or new albums follow. Leave out empty shelves and account prompts.
- Follow the viewer's saved row order. Show locally derived For You choices with a large, still backdrop. In a library with little history give the first row of new videos the same treatment under its own heading. Prevent the same work appearing repeatedly. New posters and favourite channels remain quick to scan.
- A preview opens details. Playback needs an explicit action. Use native scrolling and links, no timed rotation. The title over a darkened picture is the one custom treatment. At larger sizes place the title and metadata below the artwork. A missing image retains a readable label.
- This task affects the compact mixed iPhone destinations. Music-only, video-only, iPad, Mac, Apple TV and the older mobile app retain their respective entry points. CarPlay has no mixed video Home.

## Second pass before revising accessibility sizes

The running app hid the active jacket at accessibility sizes. Offsets 49 and 52 check a separate line for remaining time, a full-width progress track, the persistent jacket and a new-book row for a listener with no bookmark. Keep the jacket beside the title and let the text grow vertically. The playback symbol sits on the time line at large sizes.

| Large active book | No current book |
| --- | --- |
| ![Cover and two independent lines](previews/home-personal-jacket.png) | ![New book covers](previews/home-personal-newbooks.png) |

## Running comparison

| Return to Home | Browse further | A selected title |
| --- | --- | --- |
| ![Active video, current book and For You](native/personal-mixed.png) | ![New series and next episode](native/personal-lower.png) | ![The chosen title opens in detail](native/personal-details.png) |
| ![Large text, active jacket and remaining time](native/personal-jacket.png) | ![New books and albums before the first listen](native/personal-fresh.png) | [Large type proposal](previews/home-personal-jacket.png) |

- On the iPhone simulator the German interface on an English system showed the current book, a single choice for the recommended film and more titles below. The English interface on a German system used dark appearance, increased contrast and an accessibility text size. For an empty music library, the next populated heading starts within 48 points of the book control. Opening the backdrop, checking the selected title and returning kept the same choice. The short case also checks that a missing recommendation does not remove new films.
- After the second pass the jacket remains visible at large sizes and a distinct progress track follows the time. A fresh library without a bookmark starts with dated jackets and local albums. The empty-music regression exercises missing art and the other tabs. No search of an external catalogue, request or playback starts on arrival. A local ranking test checks duplicate series and selected copies. Another covers undated metadata.
- These captures use fictional data. Hardware, spoken VoiceOver, an independent viewer walkthrough and long-running playback were not tested by this simulated comparison. The native layout uses static imagery and the standard horizontal scroll behaviour. Focus and playback in the wider #188 review remain separate.

## Integrated check

The storage-enabled suites reported 360 core cases and 13 application cases, with 27 optional fixture skips. The German mixed Home, the first visit without a bookmark, browsing additions and searching by media type passed together. The catalogue test also opened the correct artist and album on a separate fictional account. The wide iPad regression and native Mac compile passed. Both languages passed string and compiler-key checks. A local Xcode post-test diagnostics step could not locate simctl on one run. The test runner recorded all four results and screenshots before that warning.

Separately, Kater Test 0.1.3 (53) was installed and opened on an iPhone. The first screen showed the wide resume shelf, active audiobook with remaining time and unobstructed progress, the full audiobook link and a populated For You shelf. This is a layout observation only. Private hardware captures stay out of version control.
