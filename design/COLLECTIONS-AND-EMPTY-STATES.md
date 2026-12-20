# Finding the active collection and reading an empty result

> Keep Apple template elements inside eligible Apple UI mock-ups. See the [preview restrictions](previews/README.md).

## Task and checks before implementation

Start in Library with Kino selected. Choose Winterreisen, switch to Meer und Küste and open Hochsee. Go back, change the filter from the Library menu, then return to All Libraries. Try a collection that fails to load and leave via Show All Libraries. Try a search with no results and clear it. Keep navigation, names from the server and saved progress intact.

- On Mac, use the same filled symbol convention as the existing library folders. Only the current folder or collection has a filled symbol and the selected accessibility trait. Moving keyboard focus alone must leave it in place. Leaving Library or clearing the filter clears the marker.
- On iPhone, iPad, Mac and Apple TV, keep controls where they are. Centre the message and its recovery action together in the space below them, within the content column. A sidebar, a keyboard or a wrapped label changes the available space. Taller content must scroll. A short hint within a populated section belongs in that row. Keep programme metadata aligned with the schedule.
- Keep the existing native controls and the return path through the picker, Back or the close action. No new strings, focus stops or destructive actions. Only Mac has the collection sidebar. CarPlay has neither this sidebar nor these catalogue views.

## FigCraft review

Open the editable local `design/Collections and empty states.figcraft`. Start in **00 Library** on each of the Mac, iPhone, iPad and TV pages. The fixture uses German app copy and fictional provider data. The Mac baseline placed the message about 265 points left of the centre of the detail pane. The collection symbol stayed hollow.

| From 00 | Path and return |
| --- | --- |
| Winterreisen (W) | 01 loading → S → 02 empty. Choose Meer und Küste (M) → 03 → Hochsee → 04 → Back → 03. A clears the filter in 06. K returns to Kino. |
| F or F during loading | 05 failure → Show All Libraries → 06. Escape during loading cancels the simulated request. |
| S | 07 missing search result → change the query → 08 results → clear or return. |
| G, Q, T, U | 10 empty saved collection, 11 queue, 12 title match and 13 surprise. Escape returns to Library. |
| E, L, P, H | 14 empty library, 09 no channels, 15 group search and 16 Home. On TV, B and C cover 17 Watchlist and 18 Live TV setup. Escape returns to Library. |

FigCraft 0.20.0 presented 143 steps in a headless session. Each step checked the outgoing link before presenting the corresponding frame. All 71 frames were reachable with return paths, 553 destinations resolved and both local Apple libraries were available. The first export made the Mac symbols hard to read on the imported glass. The revision lightened the sidebar and separated TV focus from category selection. The keys simulate choices and server responses. Actual selection follows the server-scoped ID, including changes in the picker. Use native controls and give an empty result the remaining space without stretching the posters.

[Mac](previews/mac-empty-library.png) · [Second collection](previews/mac-active-collection.png) · [iPhone](previews/iphone-empty-library.png) · [iPad](previews/ipad-empty-library.png) · [Apple TV](previews/tv-empty-library.png)

### TV focus revision

In the [first simulator run](native/tv-empty-library-focus-before.png), Down from Sort and Filter missed the centred button in frame 05. In Present, check 05 → Down → [19 Recovery focus](previews/tv-empty-library-focus.png) → Up → 05 → Down → 19 → Show All Libraries → 06. Use the full width of each row as a focus section so the system can find the nearest control in either direction without an extra stop.

### Fitting the result below the controls

The first iPad run centred the horizontal axis but left the icon and copy above the midpoint between the filters and tab bar. Frame 02 still shows the intended position. Use the height SwiftUI offers to the scroll view directly. Let content taller than that height scroll.

## Native comparisons

| Device | Before | FigCraft | After |
| --- | --- | --- | --- |
| Mac | [Window](native/mac-empty-library-before.png) | [Study](previews/mac-empty-library.png) | [Wide, English](native/mac-empty-library.png) · [Narrow, German](native/mac-empty-library-de.png) |
| Apple TV | [With a connection notice](native/tv-empty-library-before.png) | [Study](previews/tv-empty-library.png) | [English](native/tv-empty-library.png) · [One series](native/tv-active-collection.png) |
| iPad | [Before](native/ipad-empty-library-before.png) | [Study](previews/ipad-empty-library.png) | [German](native/ipad-empty-library.png) |
| iPhone | [With a connection notice](native/iphone-empty-library-before.png) | [Study](previews/iphone-empty-library.png) | [German](native/iphone-empty-library.png) · [English, larger text](native/iphone-empty-library-large.png) |

**Mac.** An offscreen AppKit window hosted the SwiftUI split view with a fictional, cached catalogue. The 1,200 pt window places the message near x = 712, compared with x = 447 before. The sidebar is 215 pt wide with an 8 pt outer inset. AppKit omitted its glass layer in the first capture. The later captures include the native table on a neutral backing for legibility. The window toolbar and material need an on-screen check. Compare [Meer und Küste](native/mac-active-collection.png) with [its prototype](previews/mac-active-collection.png), [All Libraries](native/mac-all-libraries.png), [a failed lookup](native/mac-empty-library-error.png) and [an empty search](native/mac-empty-search.png).

At [720 pt with larger text](native/mac-empty-library-long.png), the filter controls stack and the full collection name remains in the picker. The marker is visible next to the shortened name in the sidebar. The [queue](native/mac-empty-queue.png) and [Surprise Me](native/mac-empty-surprise.png) also centre their messages.

**Apple TV.** The simulator test used remote presses to reach TV Shows and return to Collections and the sidebar. On a failed lookup, Down reached [Show All Libraries](native/tv-empty-library-focus.png). Up returned to Sort and Filter, Down restored focus to the action and Select [reloaded the two movies](native/tv-empty-library-recovered.png). Menu returned to the sidebar. The repeat run passed. The system uses a filled button for focus where the prototype uses an outline.

**iPad.** On the 834 × 1,210 pt simulator, the German result moved from roughly y = 590 pt on the first attempt to y = 665 pt on the repeat run. It now sits halfway between the filter controls and the tab bar. The English dark check was on the first revision only.

**iPhone.** With German copy the two-line hint sits between the filter row and the tab bar. With English copy, dark appearance, increased contrast and an accessibility text size, the provider name wraps over two lines. The count moves below it. The message remains centred in the smaller space. The connection notice was visible only in the baseline capture, so the two images have different amounts of space for results.

**Layout.** The scroll content has a minimum height equal to the available viewport. The empty message can expand below controls and notices while retaining its natural height when space runs out. An empty queue, group search, title match or surprise uses the centre of its list or form. The guide, channel search and downloads already use a centred overlay for empty results. Inline information in an otherwise populated list is outside the full-page layout.

## Verification and open review

The native captures use a local test copy with fictional Jellyfin data and initial routes. A separate local AppKit host supplies window sizes, language and appearance. The simulator launches set the language for the app independently of the system language passed to the process. Provider labels stay unchanged.

- The Mac, Mobile and TV debug targets built with Xcode 27.2 and `SWIFT_EMIT_LOC_STRINGS=YES`. The localization check passed with 971 entries, 125 dynamic keys and 788 compiler keys. No copy changed. The builds used isolated test copies. Subsequent concurrent work on audio features in the shared checkout is outside this review.
- The package regression run with storage fixtures passed 214 tests. Another 17 tests for optional network and media fixtures were skipped.
- The iPad test runner aborted before the automated category switch could start. Direct simulator launches cover the appearance of the screen. The tap sequence remains open.
- Review remains open for a visible Mac window with keyboard navigation, VoiceOver order, reduced motion, physical devices, a viewer walkthrough and end-to-end checks of the secondary empty states. There are no viewer observations yet.
