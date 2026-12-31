# Finding a band in the catalogue

31 December 2026 · [#231](https://github.com/SebastianKater-Wegscheider/Kater/issues/231). This concerns the signed-in personal catalogue. [Optional services](../docs/OPTIONAL-SERVICES.md) explains the distribution boundary.

## FigCraft review before implementation

Start on Discover with the catalogue already chosen. Search for Harbour Lights, the name of a Canadian rock band, a British folk duo and two dozen unrelated recordings. The first wrong turn in the preceding UI was reading through the first page of song titles and then opening a matching artist that repeated the identical search.

| Earlier German simulator | Select a band | Open its own releases | Inspect an album |
| --- | --- | --- | --- |
| ![Songs obscure every artist](native/band-before.png) | ![Two matching artists](previews/band-results.png) | ![Albums and singles](previews/band-releases.png) | ![Check the track list](previews/band-album.png) |

Open the local editable **Catalogue Artists.figcraft**. English and German start at R000/R022 on iPhone, R044/R066 on iPad, R088/R110 on Mac and R132/R154 on Apple TV. Start at offset 2 for matches, 5 for the band's releases, 7 for incomplete data, 8 for the other artist, 9 for missing identity, 10 for album details, 20 for retry and 21 for an empty discography. Present mode reached all 506 links across 176 frames, including back from the second band, more songs, cancellation and request confirmation.

- Put an exact artist near the top and show the identifying description when available. Preserve song matches and expose the remainder with Show More. Use a typed artist identifier from the service. Missing metadata must not turn a band into a text query.
- Keep the existing query and navigation selection while opening a release. Show an available track list, distinguish unavailable items and confirm only the chosen recording or album. Viewing a result never submits a request.
- Test partial pages, retry, an empty reply, scope changes, long names, the TV remote and larger text. Keep the system search field on iPhone and the explicit catalogue search on larger layouts. CarPlay has no external catalogue.

## Native review

| German results | Artist | Larger text | iPad discs | TV focus |
| --- | --- | --- | --- | --- |
| ![Band above songs](native/band-artists.png) | ![Release groups](native/band-catalogue.png) | ![Larger English text](native/band-text.png) | ![An album across two discs](native/band-discs.png) | ![Remote on the chosen artist](native/band-focus.png) |

In the fictional service, the first two hits share a name and have different identifiers. Opening each in turn produced distinct releases. The first band's two-disc record supported song inspection, cancellation and a single confirmed request. Back retained the query and the other 20 songs expanded in place. The Swift tests cover malformed and unobserved identities, paging, provider failures, pending state and source boundaries.

The first TV run skipped the artist row. Grouping it as a native focus section restored directional access. Subsequent German and English runs reached the album and returned by remote. On iPad the keyboard needed an explicit Return in the setup test. On iPhone the larger-text run exposed a partially visible target near the system bar. The UI test scrolls it fully into view before activating it.

German iPhone with keyboard submission, English iPhone with a German system, dark appearance, larger text and increased contrast, English iPad, and German and English Apple TV passed in simulators. The macOS target compiled. Checked extracted strings for all four builds. Live server delivery, a Mac keyboard walkthrough, spoken VoiceOver, Reduce Motion and an independent viewer remain unverified. These captures use synthetic data only.
