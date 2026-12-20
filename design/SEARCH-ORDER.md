# Search across a library and Live TV

A viewer entered a title and found live channels ahead of their own media. The task starts in Search with All selected. Enter “Alpine”, open Alpine Light and go back. The query and filters should survive. Choose Channels, clear the filter and check that the same movie comes first again. The local Live TV search and CarPlay do not share this results view.

## Acceptance

- Show matching films and series, episodes and people before stations and programmes. Omit empty sections. Keep the existing order within each section.
- A station alone should appear immediately. Explicit channel, programme and source filters and the saved starting scope take precedence. Clearing filters preserves the query.
- Keep the existing search field, results controls, detail navigation and return behaviour. No new settings or copy are needed.

## FigCraft review before implementation

> Keep Apple template elements inside eligible Apple UI mock-ups. See the [preview restrictions](previews/README.md).

The original **74 · Suche** in `Library and Live TV.figcraft` covers resetting a filter. The new local file `design/Search order.figcraft` covers mixed results. Start on **00 Search** on the [iPhone](previews/iphone-search-order.png), [iPad](previews/ipad-search-order.png), [Mac](previews/mac-search-order.png) or [TV](previews/tv-search-order.png) page. The phone, tablet and desktop use the local Apple libraries. The TV uses an original focus study.

- Select the field in 00 and advance through 01. In 02 open the movie, go back from 03, choose Channels in 04 and reset. Open the programme in 07 and return. Escape simulates Back. These are selected examples of existing controls.
- From 02 use C for a single station without a schedule, L for a library-only match, E for episode and person matches, and O for an unavailable library. Edit the query to simulate a miss in 06 and recover. The offline case models a retry. The native app retains responsibility for source errors.
- Headless FigCraft Present opened each destination in the walkthrough. The linked route check covered 44 frames and 240 interactions with a return to the start on each device. The initial iPad preview had dark tab labels on a dark material. The revised preview uses light labels. Native controls remain unchanged.

**Decision.** Follow the existing scope menu order. Films and series share the Library grid. Episodes and People follow it, then Live TV and Programmes. A single shared view supplies the four platforms. Keep search matching, filtering, limits, actions and playback as they are.

## Native comparison

The comparison uses a fictional library and playlist in a separate test copy. Both versions use the same search term and screen size. The simulator captures include a deliberately unavailable test source. Existing results remain usable below its warning. The Mac captures show the running SwiftUI content in a hosting view without window chrome.

| Platform | Previous | Revised | What changed |
| --- | --- | --- | --- |
| iPhone simulator | [Before](native/iphone-search-order-before.png) | [After](native/iphone-search-order.png) | The title and year of Alpine Light now fit above the bottom bar. The [Channels filter](native/iphone-search-order-channels.png) still shows just the station. |
| iPad simulator | [Before](native/ipad-search-order-before.png) | [After](native/ipad-search-order.png) | The movie, live channel and programme are all visible, in that order. |
| Mac | [Before](native/mac-search-order-before.png) | [After](native/mac-search-order.png) | German in light appearance and [English in a narrower dark view](native/mac-search-order-en.png) both put Library first. |
| Apple TV simulator | [Before](native/tv-search-order-before.png) | [After](native/tv-search-order.png) | Under the tvOS keyboard the first result changes from the channel row to the movie grid. |

Frame 02 describes result order. Native navigation, search fields, grid sizes, channel controls and placeholders for missing artwork are retained. The system keyboard and source errors can push later sections below the fold. The app still has one section per kind of result.

## Verification

- After the focus revision, rebuilt the mobile, Mac and TV targets without injected data using the AVPlayer configuration for the simulators and Mac. The five DiscoveryTests passed. The localization check found 954 entries, 125 dynamic keys and 769 compiler keys. This change introduced no strings.
- On the iPhone simulator with loopback Jellyfin and IPTV, entered “alpine” and checked that the movie sits above the matching station. With the local fixtures running, repeat with `python3 scripts/check-simulator.py phone --only testSearchPrioritisesLibrary`. A separate UI run opened the movie, went back, restricted the list to Channels and [reset the filter](native/iphone-search-order-reset.png). The query and order survived.
- Compared German app text with English system settings and English app text with German system settings in simulator launches. On iPhone, checked [no matches](native/iphone-search-order-empty.png) and the [first section with larger text, dark appearance and increased contrast](native/iphone-search-order-large.png). The movie starts in view even with the offline notice.

### TV focus revision

In the first simulator check, the offline retry button regained focus. In a repeat, the [movie retained focus](native/tv-search-order-stuck.png) through three Down presses when the first channel fell below the viewport. The channel was missing from the accessibility tree. Before revising the implementation, added TV 11 [Station focus](previews/tv-search-order-station.png) and TV 12 [Programme focus](previews/tv-search-order-programme.png) to the same prototype. Present and link checks covered 02 → 11 → 12 → 11 → 02 with the arrow keys, bringing the totals to 46 frames, 258 links and 84 presentation steps. Keep the system focus engine. Make the current page of station and programme buttons available for tvOS focus before scrolling. Other platforms retain lazy rows.

The repeat tvOS UI test used the same fictional search. One Down press focused the [station](native/tv-search-order-station.png), then another focused its [programme](native/tv-search-order-programme.png). Up twice returned to the movie. Opening the detail view and pressing Menu [restored the movie focus](native/tv-search-order-return.png). The test used the simulator remote and verified each button’s focus state. The revised implementation uses a regular vertical stack for these results on TV. The existing limit on channel groups and Show More remain in force.

### Open checks

The request concerns the shared search results. The local guide search and CarPlay use separate paths. No physical device or independent viewer took part in this check. Mac keyboard traversal, VoiceOver, Reduce Motion, long guide lists on TV, focus over a timed guide refresh, and live reconnection after the offline state still need verification. The episode and person combinations were covered in the walkthrough and code review, without a separate native capture.
