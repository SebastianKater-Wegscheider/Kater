# Compact destinations and Home spacing

31 December 2026 · [#188](https://github.com/SebastianKater-Wegscheider/Kater/issues/188), [#195](https://github.com/SebastianKater-Wegscheider/Kater/issues/195), [#196](https://github.com/SebastianKater-Wegscheider/Kater/issues/196), [#198](https://github.com/SebastianKater-Wegscheider/Kater/issues/198)

## Before the change

A mixed profile had an expanding gap after the film shelf on a short Home page. Headings on Watch were as far from their content as from the previous section. Some shortcuts were off the edge of the screen and Listen had two unrelated controls under the title. The first wrong turn in catalogue search was opening Search and expecting the catalogue there. The second was looking for an artist among identically named songs. See [#231](https://github.com/SebastianKater-Wegscheider/Kater/issues/231).

| Short Home | Watch | Listen |
| --- | --- | --- |
| ![Home with two shelves](native/compact-before-home.png) | ![Before the toolbar change](native/compact-before-watch.png) | ![Redundant controls](native/compact-before-listen.png) |

These are fictional iPhone simulator captures. A private layout inspection found the same gaps. The reference checks were the grouping and margins in Music on iPhone and the [navigation in the Apple TV app](https://support.apple.com/guide/tvapp/atvb5e608b5e/web). No personal media or reference screenshots are included.

## FigCraft review before implementation

Start **Home and Navigation.figcraft** at R000/R036 on iPhone, R072/R108 on iPad and R144/R180 on Mac. Walk mixed Home, the shorter version at offset 1 and Watch, Listen and Discover at offsets 2–4. Move playback and navigation shortcuts into the native toolbar and menus. Check recovery at offset 17. Present mode reached all 726 hotspots on 216 frames. Keep the wide navigation model on iPad and Mac.

For iPhone the follow-up **Compact Destinations.figcraft** supersedes the five equal tabs. In the earlier 86-frame version the start was R000 in English or R043 in German. The second Present pass walked all 292 links across 86 frames, including a return from Books and Files, search scope changes, reconnecting from an unavailable library and a music-only start. These are interaction checks with original illustrations. They do not measure the platform renderer.

| Home | Library | Music | Discover inside Search |
| --- | --- | --- | --- |
| ![Mixed Home](previews/compact-home.png) | ![Library](previews/compact-library.png) | ![Music](previews/compact-listen.png) | ![Wider catalogue is optional](previews/compact-find.png) |

- Resume a film, a book or a music collection from Home. Group the heading and rail with a gap of 12 points, then allow roughly 30 points before the next section. Use natural row heights. A short page ends with open space below the content. Keep 16:9 video, the large book cover, time left, progress on its own line and All Audiobooks.
- Go directly to Library, Live TV or Music when those sources are present. Open the full book list from Library and return. Keep file access and downloads there. Retain the music library, source selection and settings without a second row of plain links.
- Use the system Search tab to browse Discover with no query. Search the connected libraries. Choose Catalogue explicitly, approve the optional service if needed and submit there. Returning to the library must not send a local query to the catalogue.
- Repeat on a narrow phone and with large type. Preserve text and 44-point targets. Leave TV's existing remote navigation and CarPlay's driving controls intact. The legacy mobile target has a different root and does not include these views.

### First run

The first native pass showed a mixed Home with no music before the listener played a collection. It also exposed a missing artist under an album with a longer title. The revised compact walkthrough uses the newest albums when there is no history (R001/R044), offers the catalogue for an empty music library (R008/R051) and makes playlists and artists reachable on the Music tab (R041/R084). The simulated search will submit to a connected catalogue only on the explicit search action. No text follows a change of search scope. Make room for the longest caption in each bounded shelf.

### After the first personal build

A second fictional profile has a video in progress, an audiobook and an upcoming episode but no music yet. The earlier preview wrapper still occupied a gap when it returned no albums. A long caption off screen could also push the next heading down. Keep the two lines under a standard video tile consistent. Preserve the full accessible label and use Show Details for the complete title. In the first large-text pass a long episode name several positions away still displaced the next visible heading by over 150 points. Keep the two separate caption lines in compact mode at all sizes. Music captions can wrap to two lines each. An empty library must not imply a permission error.

| Before, Live TV | Shared title placement | Before, Library | Library directories |
| --- | --- | --- | --- |
| ![Lower Live TV heading](native/compact-before-live.png) | ![Same baseline as Home](previews/compact-live.png) | ![Books grouped with storage](native/compact-before-library.png) | ![Media before utilities](previews/compact-library.png) |

Revisited **Compact Destinations.figcraft** before revision. Start R000/R045, then R003/R048 for Live TV. Keep the same native title placement, change group at R044/R089 and return from Guide. Check R043/R088 with no album preview. R008/R053 has a neutral empty state and the option to explore. R002/R047 groups media above storage when showing directories. The populated library shelves are tracked in [#234](https://github.com/SebastianKater-Wegscheider/Kater/issues/234). All 314 interactions across 90 frames passed in Present mode. The toolbar keeps the native Guide control next to group selection.

## Native review

| Short Home | Music preview | Library | Live TV |
| --- | --- | --- | --- |
| ![No missing-section gap](native/compact-short.png) | ![Before the first music play](native/compact-mixed.png) | ![Media directories](native/compact-directories.png) | ![Title aligned](native/compact-live.png) |

| Guide | Music | Catalogue via Search | Large text |
| --- | --- | --- | --- |
| ![Guide open](native/compact-guide.png) | ![Albums and playlists](native/compact-albums.png) | ![Native system search](native/compact-search.png) | ![Dark, increased contrast](native/compact-type.png) |

| Wider Watch | Wider Listen |
| --- | --- |
| ![Watch on iPad](native/compact-ipad-watch.png) | ![Listen on iPad](native/compact-ipad-listen.png) |

MixedHomeUITests uses a dedicated simulator fixture with video, a long off-screen episode, a book, a live lineup and a loopback music service. It exercises Home, Library, Live TV, Guide, Music, native Search and a return to Home. The empty test measures the gap after the book and checks the neutral library message. The Live TV test compares system bar positions and returns through Guide.

- Passed on iPhone in German on an English system and English on a German system with accessibility text, increased contrast and dark appearance. On iPad the German and English flows passed through Watch, Listen, Discover and Search. The Mac debug build passed. Checked compiler strings on all three.
- PersonalCatalogueUITests passed on iPhone for catalogue submission, cancellation, status after a lost response, separate sign-in with two sources, and the same-name artist task. MusicEditUITests passed in German. These tasks use fictional services. A device layout check on an earlier iteration identified the Live TV offset, storage order and empty shelf gap. No private images are included.
- Further work includes library additions in #234 and mixed-query results in #198. Profile migration during playback, live changes to sources, independent viewer review, spoken VoiceOver, Reduce Motion and Mac keyboard and TV traversal of the wider flow remain open in #195. The phone structure does not change TV or CarPlay destinations.
