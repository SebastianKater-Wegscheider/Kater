# New additions in the mixed Library

31 December 2026 · [#234](https://github.com/SebastianKater-Wegscheider/Kater/issues/234) · iPhone

## Before implementation

A viewer opens Library to browse new media and then wants the full collection. Storage shortcuts in the first compact build sent the eye to files before playable items. The first wrong turn was looking for audiobooks beside the video categories. The directory fallback groups all three media types before downloads and files.

| Before | Top | After scrolling | Large text |
| --- | --- | --- | --- |
| ![Storage before video](native/library-additions-before.png) | ![New movies and TV shows](previews/library-additions-top.png) | ![Audiobooks with full shelf link](previews/library-additions-lower.png) | ![Stacked heading and link](previews/library-additions-large.png) |

Open the local editable **Library Additions.figcraft** at R000 (English) or R043 (German). The next frame is the same page scrolled down. Offset 2 checks larger text. Offsets 3–5 cover an undated catalogue, an outage and retry or cancellation. Offsets 11, 18 and 25 lead to full movies, shows and books. The first poster or cover goes to the selected item. Follow Back to its original shelf, then the explicit All link to the full collection and return again. The Present walkthrough reached 176 links on 86 frames. The two scroll positions use linked frames to review the flow. Native scrolling and return positions need simulator checks.

- Lead with dated additions in movie, TV and audiobook order. Use the existing two-to-three posters, square book jackets and native labels. Let long headings and links stack. A button or link gets at least 44 points.
- With no trustworthy dates, keep access through a plain collection link. Storage and downloads remain separate. Keep the latest playable addition to a series and the exact book edition. Viewing a title never begins a request.
- The [Audiobookshelf library item](https://api.audiobookshelf.org/#library-item) carries an optional addition time in milliseconds. Preserve it independently of listening progress. A missing or malformed value must leave a readable book in the full shelf.
- Only mixed iPhone profiles with the compact destinations get the new screen. iPad, Mac and Apple TV keep their existing sidebars and library navigation. The older mobile app has its own root. CarPlay has no library-management surface. The shared decoder remains compatible with cached books.

## Native review

| German, top | German, scrolled | English, larger text | Undated and offline | After retry |
| --- | --- | --- | --- | --- |
| ![New movie and series posters](native/additions-top.png) | ![Books before downloads](native/additions-lower.png) | ![A stacked link in dark appearance](native/additions-large.png) | ![Collection links and retry](native/additions-stale.png) | ![One dated movie](native/additions-retry.png) |

- iPhone 16 simulator on iOS 27.3. The fictional mixed profile deliberately lacks artwork. Each new section has a matching full collection. Opening a poster or book reaches detail. Returning preserves the shelf position. An undated movie appears only in the full list. The test originally found the same series in Up Next, so now it targets the poster by its full accessible name.
- German with English system language used regular sizing in light appearance. English with German system language used a dark background, increased contrast and an accessibility text size. The native link fits on the same line when the two strings allow it. Stacked labels have a four-point gap to keep their accessibility frames separate. The full title remains accessible when a compact caption truncates.
- An empty library kept collection links above storage. With undated cached items and a simulated outage, opening Movies still showed a cached film. Retry loaded a new movie via a local Jellyfin response and dismissed the notice. The full test uses the loopback service from `scripts/music_fixture.py --personal --port 18957` and the additions and recovery cases in `MixedHomeUITests`.
- The existing English iPad navigation passed. The Mac build passed. MediaCore covered the date decoder, existing cache shape, stable ties, invalid dates and the 18-item bound. The two test runs reported 356 and 13 cases, with 27 optional media cases skipped. No production service was used. The screenshots and tests cover accessible labels and order. Spoken VoiceOver, a coached or uncoached viewer trial and a hardware pass on this revision remain unverified. Wider review continues in #195.
