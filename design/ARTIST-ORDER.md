# Which albums come first on an artist page

31 December 2026 · [#198](https://github.com/SebastianKater-Wegscheider/Kater/issues/198) · [#231](https://github.com/SebastianKater-Wegscheider/Kater/issues/231)

## Task reviewed before implementation

From a signed-in catalogue, search for *Harbour Lights*. Choose the Canadian band, open *Night Windows* and go back twice. The search, chosen band, album identity and position must survive. Then choose the British duo with the same name. The first wrong turn in the baseline was expecting the artist's most played album to be near the front. The release page can put a more recent, unfamiliar edition first. The [previous simulated artist](native/band-catalogue.png) only had one full-length album, which hid this distinction.

The editable **Catalogue Album Order.figcraft** walkthrough starts at R000 and R033 on iPhone, R066 and R103 on iPad, R140 and R177 on Mac and R214 and R251 on Apple TV. Each pair starts in English and German. The local Present run reached 794 links across 288 frames. Offsets 2, 4 and 5 show selection, loading and the first page. Compare offset 22 for an absent ranking. Offsets 6–10 and 20–21 cover additional releases, a partial response, a different artist, missing identity, a detail, retry and an empty collection. Each detail has a path back. The request confirmation is a simulation.

| Ranked | Without ranking | Wide | Remote |
| --- | --- | --- | --- |
| ![First album is Night Windows](previews/artist-order-phone.png) | ![In Oslo is first on an unranked page](previews/artist-order-plain.png) | ![The same order on iPad](previews/artist-order-pad.png) | ![Focused album on TV](previews/artist-order-tv.png) |

Use the same native horizontal shelves, no new control. When the connected catalogue offers its own list for this artist, use only matching release-group identifiers from page one. Never manufacture a result from a chart, match by name, or let a popularity reference change permissions, membership or request state. Retain the order of the remaining entries, singles, EPs and subsequent pages. Do not shift items after display. A missing or slow ranking should not block browsing. A lost session still needs attention.

This refines the personal test catalogue on iPhone, iPad, Mac and Apple TV. The older player and CarPlay do not expose this service. Local albums and the regular App Store build stay independent. The [3.5.0 API description](https://github.com/DroppedNeedle/DroppedNeedle/blob/v3.5.0/server/openapi/openapi.json) identifies the per-artist top album route and release-group identifiers.

## Native comparison

| iPhone in German | Larger type in English | iPad in English | Apple TV in German |
| --- | --- | --- | --- |
| ![Night Windows first](native/artist-order-phone.png) | ![Larger album titles wrap above singles](native/artist-order-large.png) | ![Three records and one EP](native/artist-order-pad.png) | ![First record has focus](native/artist-order-tv.png) |

Start `python3 scripts/music_fixture.py --personal --port 18956`. On fresh simulators run the artist tasks in PersonalCatalogueUITests. The fixture returns *In Oslo* before *Outer Bay* and *Night Windows*. Its optional ranking reverses the order. The first tile opens the [expected album](native/artist-order-record.png) and *Clear Sky*. The British duo still has its own record. The iPhone and iPad tasks restored the search after a song detail and a simulated confirmation. Apple TV moved between the two bands in both directions and used Back twice. The fixture observed one album request for the selected band. All data was fictional.

The iPhone 17e and TV tasks ran in German with an English system language. The iPad and iPhone 17 tasks ran in English with German system settings. The latter used dark appearance, increased contrast and an accessibility text size. Native controls keep a single row of titles with room for wrapping. The EP follows the tallest caption. No additional links, animation, selection state or custom controls were introduced.

The client tests separately covered a stalled response, an unavailable or disabled service, malformed data, a session failure, duplicate, foreign and missing identifiers, unchanged request eligibility and the second page. The macOS target built. Localisation checks included the compiled targets. An independent viewer, VoiceOver speech, reduced motion and Mac keyboard interaction remain open for the broader walkthrough. These are simulator and client checks. They do not measure an external service's music recommendations.
