# Recently added films, series and episodes

## What should appear first?

On Home, find the series that just received an episode. Open the series, check the episode list and go back. Find a recently imported film from 1987 beside a much newer release. Compare both with Recently Added in Library. Return to Home without changing the viewer’s position.

The [Mac baseline](native/mac-additions-before.png) put Hochsee ahead of Nordwind in New TV Shows. Nordwind had the latest episode and led the combined list. A film without an addition date appeared in New Movies. The test uses fictional media and puts New TV Shows first in the existing row preferences.

- Use the server’s addition time for each playable film and episode. Order series by the latest addition among their visible episodes. A backfilled episode counts even when its season number is lower. Retain the regular episode order, resume point and suggested episode.
- A date on the series folder cannot override the episodes. Release years, playback activity and local refresh times never decide recency. A title without an addition time stays in the catalogue and search. Omit empty rows and keep cached results during an outage.
- Select the newest 18 for each Home row independently. Library combines up to 24 titles. Keep the existing navigation, focus targets, feature carousel, accessibility actions and translations. No new controls or destructive actions are involved.

## FigCraft walkthrough before implementation

> Keep Apple template elements inside eligible Apple UI mock-ups. See the [preview restrictions](previews/README.md).

Start at **00 Home** on the iPhone, iPad, Mac and TV pages of the local editable `design/Recent additions.figcraft`. The studies isolate the affected rows below the feature. CarPlay has no corresponding Home rows.

| Start | Task and return |
| --- | --- |
| 00 | Open Nordwind (01) and return with Back. Its second episode arrived most recently. The first is still the next one to watch. Open Abendrot (11) and return to 00. |
| M from 00 | Compare the films (02), open the older release (03) and return to 02. E moves to [episodes](previews/iphone-additions-episodes.png) (04). Select Leuchtfeuer (09) and close back to 04. Escape returns home. |
| L from 00 | Compare [Library](previews/iphone-additions-library.png) (05), open Nordwind (10) and go back. U shows Fernblick in the full catalogue (08) despite its missing date. Return to Home. |
| F from 00 | Check the cached order (06), retry (07), simulate a failure with F and retry again. Finish the refresh and check the same leading title. |

Headless FigCraft Present opened 92 steps. The link check reached all 48 frames, validated 216 destinations and found a path back from each frame. Both local Apple libraries resolved. The first phone preview overlapped the second caption with the tab bar. Smaller poster studies and higher contrast navigation fixed the preview. The film on Home now returns directly to that frame.

[iPhone](previews/iphone-additions.png) · [iPad](previews/ipad-additions.png) · [Mac](previews/mac-additions.png) · [Apple TV](previews/tv-additions.png)

## Native checks

| Platform | FigCraft 00 | Before | German | English |
| --- | --- | --- | --- | --- |
| iPhone | [Order](previews/iphone-additions.png) | [Hochsee first](native/iphone-additions-before.png) | [Nordwind first](native/iphone-additions.png) | [Without title metadata](native/iphone-additions-en.png) |
| iPad | [Order](previews/ipad-additions.png) | [Hochsee first](native/ipad-additions-before.png) | [All three rows](native/ipad-additions.png) | [Without title metadata](native/ipad-additions-en.png) |
| Mac | [Order](previews/mac-additions.png) | [Hochsee first](native/mac-additions-before.png) | [All three rows](native/mac-additions.png) | [Narrow window](native/mac-additions-en.png) |
| Apple TV | [Order](previews/tv-additions.png) | [Hochsee first](native/tv-additions-before.png) | [Nordwind first](native/tv-additions.png) | [Without title metadata](native/tv-additions-en.png) |

The [wide German Mac window](native/mac-additions.png) and [narrow English window](native/mac-additions-en.png) show Nordwind, Abendrot and Leuchtfeuer first in their respective rows. The [missing metadata case](native/mac-additions-missing.png) keeps the same order. The feature still offers the first episode. The offscreen Mac window hosts the app’s SwiftUI Home with isolated preferences. The previews use illustrations and the native sample uses the app’s standard fallback when no poster is available.

The simulator builds used a cached fictional Jellyfin catalogue with the source unavailable. The test harness scrolled past the feature for the comparison. The first German iPhone capture caught a blank launch screen. A fresh simulator reached Home and supplied the comparison above. A German interface used English system settings and vice versa. On iPad both the light and dark captures show all three rows in the expected order. On TV the open system sidebar obscures the first poster, but both captions remain visible. At [increased contrast and an accessibility text size on iPhone](native/iphone-additions-large.png) the first caption remains legible and the second poster continues beyond the viewport. The season count reaches the bottom bar at this scroll position.

## Data checks

- The new [catalogue regressions](../Tests/MediaCoreTests/CatalogueTests.swift) reproduced the wrong order with and without series metadata. They cover a backfilled episode, time zone offsets, fractional seconds, missing and malformed dates, stable ties, independent row limits and separate accounts. They also check that the suggested episode and playback order survive the change.
- A local test served anonymised addition times and series relationships as paginated Jellyfin responses. The Mac build ran full and resume refreshes through the normal Library code. All 18 positions in each Home list and all 24 in the mixed list matched an independent ordering of the source records. The result held when Resume omitted the latest episode’s date and the separate movie metadata page was the only source of film dates. No private catalogue or images are included here.
- A separate check on the installed Mac build 39 saw Jellyfin move from Checking to Online. The leading movie, series and episode changed after the real refresh. This confirms delivery of current additions to that build. The new ranking was checked in the isolated build. No playback was started on the real connection.
- The default Swift run passed 186 test functions and skipped 38 requiring additional fixtures. The iOS, tvOS and macOS debug builds used the AVPlayer configuration and emitted localisation strings. The check covered 971 catalogue entries, 125 dynamic keys and 788 compiler keys. This change adds no strings.

## Local device update on 19 December 2026

The development-signed Release build 43 updated Kater in place on an iPhone 16 and Apple TV 4K. Both used the same sorting code as the Mac replay. The local tvOS profile excludes the system Top Shelf extension. The in-app Home rows are included. The two Release targets passed the localisation check with 971 entries, 125 dynamic keys and 768 compiler keys.

On both devices, the installation receipt matched the new app path. Existing preferences and stored source files predated the update. Each app launched from its new path and the follow-up check found no new Kater crash reports. These checks cover installation and startup. The visual comparisons above use the simulators and Mac.

The review remains open for checking the order on physical devices, manual navigation to details and back, playback return, keyboard and remote focus in both directions, VoiceOver, reduced motion and an uncoached walkthrough. The date checks establish order relative to the provider’s records. They cannot reconstruct a historical import time that the provider never retained.
