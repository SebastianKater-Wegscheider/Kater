# Keeping a search in view as the guide changes

A viewer has found a channel after expanding Search or scrolling through a Live TV group. A new programme starts while they read the results. The station, the query and the visible portion of the list should stay in place. A hit based solely on a finished programme should disappear. Opening a channel and going back should return to that result. Closing Live TV search should restore the original group.

## Starting points

The editable study is `design/Search Continuity.figcraft`. It uses original editable shapes and fictional listings. The local Apple kit files were absent. The native controls, material, text sizes and keyboard remain the reference for appearance. The [preview restrictions](previews/README.md) apply. CarPlay and the compact legacy interface use separate views.

| Platform | Search EN / DE | Live TV EN / DE | Example |
| --- | --- | --- | --- |
| iPhone | S000 / S022 | S012 / S034 | [Expanded search](previews/search-clock-field-before.png) → [new programme](previews/search-clock-field-after.png) and [scoped list](previews/search-clock-live-before.png) → [same row](previews/search-clock-live-after.png) |
| iPad | S044 / S066 | S056 / S078 | [Group and list](previews/search-clock-pad.png) |
| Mac | S088 / S110 | S100 / S122 | [Search with sidebar](previews/search-clock-mac.png) |
| Apple TV | S132 / S154 | S144 / S166 | [Focused channel](previews/search-clock-tv.png) |

In Search, tap the field for “Field”, advance through loading to the bottom of the first page, then choose Show More. Advance the clock from 10:59 to 11:00. Field 31 HD should remain in the same place while Match Day gives way to Extra Time. Open that row, cancel during opening or follow the unavailable-source, Retry and Back links. Change the scope or query to check that a deliberate edit starts a new search. Restore the query after an empty result.

In Live TV, choose Find a channel, enter “Field”, select This group and advance from the fourth row to the end of the group. Advance the clock and check Field 40 HD, then open the row and try Retry and Back. Test All channels and close the search. From either query entry, the Match Day shortcut models a search by programme. Advance through its [end time](previews/search-clock-ended.png) and change the query to recover. The clock, shortcut, loading and scroll links compress time and input for review. They add no controls to Kater.

## Decision before implementation

The linked review ran in FigCraft Present mode on 28 December 2026. All 312 links were exercised across 176 frames, with 456 transitions including repeated return paths. On the four platform layouts in both languages the selected row kept its position through the time change, Retry and Back. Empty results still led back to the query. The Apple TV frames show intended focus. This was an automated walkthrough without a viewer.

The original study covered channels that remained valid. A second pass added a programme-only hit ending at the boundary, so keeping a station in view would not require freezing the schedule. Keep the existing native list and station identifiers mounted during a clock refresh. Refresh programme matches without clearing the results, showing the input spinner, moving focus to the first row or resetting Show More. A changed term, scope, source or index still starts a new lookup. Discard cancelled work before publishing results. The separate Guide screens are outside this review.

## Native comparison

On an iPhone 17 Pro simulator with iOS 27.3, the synthetic lineup supplied 60 groups of 40 stations. Both timed checks failed before the change. The query stayed “Field” in both.

| Route | Before refresh | After refresh, no input |
| --- | --- | --- |
| German Search with English launch language, after Mehr anzeigen | [Field 31 at 00:01](native/search-clock-field-start.png) | [Back to Field 1 at 00:02](native/search-clock-field-reset.png) |
| English Live TV with German launch language, This group | [Field 40 at 00:03](native/search-clock-live-start.png) | [Back to Field 1 at 00:04](native/search-clock-live-reset.png) |

The revised iPhone 17 Pro simulator run used the same lineup on iOS 27.3. The app language and the AppleLanguages launch argument differed in both tests. The German Search test passed. [Field 31](native/search-clock-field-kept.jpg) stayed in place from 00:40 to 00:41, with 66.2 seconds between captures. In English Live TV, [Field 40](native/search-clock-live-kept.jpg) stayed in place from 00:41 to 00:42, with 66.1 seconds between captures. Both rows remained tappable with the original query. A separate Swift check verified that a programme-only match expires at its end time while a station matching by name stays in the results.

The Live TV test failed on return. Selecting All channels moved to the first match as intended. Closing search restored the original group and hid the query, but Field 1 was no longer reachable without scrolling. The final accessibility hierarchy showed the group near its end with Field 35 at the top of the list. Keep the return assertion and check how the saved group position interacts with search scrolling.

The iPad, Mac and Apple TV journeys, a programme transition in the running app, cancellation and return after playback changes the ranking of visited stations remain open. Larger text, contrast, reduced motion, keyboard navigation, spoken VoiceOver and hardware focus are unverified. The separate Guide views use their own searches.

## Closing the search

The integrated iPhone test reproduced the return problem. Field 40 stayed visible across 65.8 seconds and choosing All channels correctly showed Field 1. After closing search the original group showed Field 35 at the top, even though searching began at Field 1.

Before the next change, I compared the result with the linked return paths in the existing editable study. The Present record for all 312 links includes the route from the refreshed live list to the original group on iPhone (S012), iPad (S056), Mac (S100) and TV (S144). Keep the search field outside the station list. A programme refresh should reuse the same list. Entering results and returning to the group should give each its own scroll position. Also test a search begun near the end of the group, where jumping to the first station would be incorrect.

### Simulator return check

The revised list separates the group scroll position from search results. The list identity changes when entering or leaving results, and stays constant for a guide refresh. The existing assertion for Field 1 remains. The test now repeats from the end of the group, searches for Field 1 HD and verifies that closing returns to Field 40.

The original iPad run passed the first-row return while the phone reproduced the jump. With the change, English Live TV over German passed on both an iPhone 17 Pro (115.0 seconds) and iPad Pro 11-inch (117.2 seconds) on iOS 27.3. The phone returned to the [first station](native/search-return-group-start.png) and the [later station](native/search-return-group-end.png) as appropriate. On the [iPad](native/search-return-pad-end.png) Field 40 remained visible at the bottom of the longer list. The term stayed in place across more than 65 seconds. The separate German expanded Search check over English passed on the preceding build on both devices in 96.6 and 87.3 seconds respectively. The return adjustment affects the live list.

### Programme expiry, remote focus and return from playback

These additional checks used local variants of the synthetic fixtures. The prefilled fields, programme title and loopback stream are absent from the shipped code.

- On iPhone the query “Field 2 HD” matched [a channel and several listings](native/search-return-before-change.png). The artificial listing “Field 2 HD Finals” ended after 38 seconds. At the guide update the query was unchanged and [only the matching channel remained](native/search-return-after-change.png). Closing restored the first station. The run took 102.9 seconds.
- On the TV simulator the field started with “Field” in This group, in English over German. After 11 Down presses, [Field 12 HD](native/search-return-tv.png) stayed focused for 65 seconds and regained focus after Up and Down. This exercises the live list and simulated remote, excluding text entry and the full-screen schedule.
- On iPhone in German over English, Show More revealed Field 31 HD. The test [played a local test pattern](native/search-return-opened.png) and [returned to the expanded results](native/search-return-returned.png) with Field 31 HD visible and selected. Extending the query in two steps to “Field 36 4K” removed the old row. Opening and immediately closing the new result returned to that query and row. The run took 43.5 seconds. The check did not establish the exact time at which the second stream started.
