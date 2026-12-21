# Finding an episode and continuing a series

A listener opens Audiobooks in Library or from Home to find a standalone book among hundreds of short episodes. They want one cover per series, direct access to their last recording, and a way to find an episode by title. The listener reported scrolling past almost identical covers. On TV the long play button crowded the progress bar and the next heading.

## Starting points and acceptance

Compare the earlier [iPhone shelf](native/iphone-audiobooks-library.png), [iPad Library](native/ipad-entry-library.png), [Mac list](native/mac-listening-books.png) and [TV collection](native/tv-listening-all.png). This task changes Library, the full audiobook collection and search on iPhone, iPad, Mac and Apple TV. CarPlay has no audiobook browser. Keep system playback commands unchanged.

- Show five series and two single books for 238 playable items. Keep the resume action separate. Open all 217 episodes of the largest series even across pages. Keep the four specials separate. Toggle the complete flat list and back without changing playback.
- Open a series, identify finished episodes, compare duration and progress, and resume the last episode without scrolling. A search for a series opens the collection, a title match reaches the recording directly. Return to the initiating row and keep the query.
- Keep the original episode numbers, including a jump from 210 to 212. Use the existing recording IDs and per-profile progress. Refresh, relaunch and switch profiles. Keep unassigned, very short and multi-file items accessible. Keep identically named series in separate libraries distinct.
- Offer the next episode at the natural end. Automatic advance starts off. A sleep timer takes priority. Check retry, missing data and cancellation before returning to the list.
- On TV give the resume cover, title and compact play action room to breathe. Leave space before the grid. Check focus across and down the shelf, Back from the player, and the episode list at viewing distance.

## FigCraft review before implementation

Start in the local editable `design/Audiobook Series.figcraft` on each device page at 00 Shelf, 01 Series or 03 Title match. Sign-in, profile management and disconnect remain in `Listening across devices.figcraft`. The prototype uses fictional recordings, local Apple library instances and original TV layouts. The [Mac starting capture](native/mac-book-series-before.png) uses the 238-item fixture.

| Platform | Shelf 00 | Series 01 |
| --- | --- | --- |
| iPhone | [Shelf](previews/iphone-book-series.png) | [Episodes](previews/iphone-book-episodes.png) |
| iPad | [Shelf](previews/ipad-book-series.png) | [Episodes](previews/ipad-book-episodes.png) |
| Mac | [Shelf](previews/mac-book-series.png) | [Episodes](previews/mac-book-episodes.png) |
| Apple TV | [Shelf](previews/tv-book-series.png) | [Episodes](previews/tv-book-episodes.png) |

- From 00 use Enter for loading 08, then Enter for playback, F for retry or C for a position conflict. A switches to the flat catalogue. M shows missing series, L the offline shelf, and E an empty collection. Return with Escape.
- Open Hafenfunk, use G for the gap in 18, then Back. Use A for automatic advance, Enter to play, then A for 212 or T to stop on the timer. N offers manual advance. The player returns to the list. Use S from the shelf for series search, W for the title match and select 210. Return to the results before leaving search.
- The Present CLI visited both endpoints of 690 in-page links across 104 reachable frames. This checks routes. Actual scroll retention, playback, keyboard and remote focus need native checks. Rechecked the TV export after moving the count below the wrapped Specials title.
- Keep the system navigation stack, adaptive grid and native play buttons. The compact screen puts the switch in a menu. TV gets one short play action, a larger cover, space above the shelf and separate focus targets for each episode. Reuse the existing TV row style for legible progress and labels on focus. Let labels wrap before moving the count down. A fiction-only preview represents each route, including the first episode shortcut and single-book detail.

## TV revision in FigCraft

The first remote walkthrough returned to the correct cover after closing the player. The [previous player](native/tv-book-player-before.png) still gave the speed and timer controls an entire row each at half screen width. In the [revised TV 15](previews/tv-book-player.png) the cover moves to the left. Title, timeline, transport and a smaller group of secondary controls share the right column. Check pause 26, speed 27, chapters 28, timer 29, and the [next recording in 06](previews/tv-book-advance.png). Stop and Back return to the episode list. The chapter and speed menu samples illustrate one selection each. The revised file has 112 reachable frames. Present visited both endpoints of 790 links. The shelf can omit the repeated Library heading when the system already shows it. Leave extra space above a focused episode.

## Data and playback evidence

The original study below covered both [series browsing](https://github.com/SebastianKater-Wegscheider/Kater/issues/3) and [continued playback](https://github.com/SebastianKater-Wegscheider/Kater/issues/4) in the same local build. The individual cover review below checks the browsing change independently. The automatic playback controls in the original captures belong to the separate playback change.

The fictional catalogue has five groups of 217, 7, 5, 4 and 3 recordings and two singles. A title search leads to episode 210. The next available recording is 212. Each episode has two audio files. In the initial series check the server saw one grouped request and two full item pages. Each open and each progress report used the recording ID. Artwork loads separately. To repeat on macOS, start `python3 scripts/audiobookshelf-fixture.py --series` and set `KATER_AUDIOBOOK_SERIES=1` for the AudiobookTests process. Use a fresh fixture for each run. The two other runs used `--rotate` and `--media` separately. Across all three runs the eleven audiobook tests passed, including profile storage, old cached data, chapters, continuous playback, the M4B and malformed or missing series fields.

The navigation captures use the native app with an isolated simulator launch hook for fixture sign-in. This hook lives only in a local test copy. Mac captures use the compiled views in a test window. The Mac playback probe used a silent recording, restored a saved position from the vault, checked 210 at natural end, paused at the sleep boundary, then advanced to 212 with automatic playback enabled and the player minimized.

## Native comparisons

| Task | FigCraft | Running Kater | Observation |
| --- | --- | --- | --- |
| iPhone Library | [00](previews/iphone-book-series.png) | [Compact](native/iphone-book-shelf.png) · [Large text and contrast](native/iphone-book-accessible.png) | The existing library title and tab bar remain. The hero stacks vertically and the grid becomes one column at accessibility sizes. |
| Mac shelf | [00](previews/mac-book-series.png) | [Wide](native/mac-book-series.png) · [Narrow English](native/mac-book-series-en.png) · [Flat list](native/mac-book-individual.png) | The grid adapts from five to three covers. Sorting puts Archiv am Meer first. The example with no image keeps a stable square. |
| Mac episode list | [01](previews/mac-book-episodes.png) | [Episodes](native/mac-book-episodes.png) · [Next episode](native/mac-book-advance.png) | The shortcut appears above episode 1. The next action includes both the number and title. Space and Escape worked in the player test. |
| Mac offline | 24 | [Retry](native/mac-book-offline.png) | A forced 503 left all groups visible. A successful refresh cleared the error. A second profile started empty with default options. Switching back restored the finished flag and both display and playback preferences. |
| TV Library | [00](previews/tv-book-series.png) | [Shelf](native/tv-book-series.png) · [Return](native/tv-book-return.png) | Removing the repeated large Library heading brought the first five captions into the initial view. The system sidebar still names Library. |
| TV series | [01](previews/tv-book-episodes.png) | [Episode focus](native/tv-book-episodes.png) · [Opening](native/tv-book-loading.png) | The first remote run exposed too little space above the focused shortcut. The repeat covered Down and Right, Select, Down and Up between shortcut, option and episode, Play/Pause, Back to episodes and Back to the same cover. |

## Scope of verification

The iPhone capture used English system defaults and German in Kater. The large text capture used Accessibility Large and Increase Contrast. The automated rerun failed at the handoff between the simulator and XCTest. XCTest could not terminate the first app for the English run or acquire a background assertion for the second launch. Neither run reached its tap assertions. On iPad the simulator installed and launched Kater in English, requested both item pages and progress, and returned no reviewable image before the high host load ended the run. The iPad preview above is a design reference only.

Keep the review open for the full compact and wide touch paths, sidebars and resizing on iPad, the opposite language on each device, rendered search and query retention, VoiceOver order, reduced motion and physical viewing distance. The Mac probe checked search results in the app model. It did not drive the search field. The initial user observation concerned crowding on TV. An uncoached walkthrough of the revised task and its first wrong turn are still pending. No new device installation or physical remote test was part of this review.

## TV player and build review

Compare [TV 15](previews/tv-book-player.png) with [playing](native/tv-book-player.png) and [secondary actions](native/tv-book-actions.png). The real cover and metadata sit side by side. The primary control gets focus when the stream opens. The native glass buttons use SF Symbols and the speed value. Back and Stop both close the player. The simulator used files without chapters, so the chapter button was hidden. The playback run showed the new timing and focus layout. In the additional remote pass the second Back command arrived while the player was fading out and the test missed the series card. The earlier full remote pass succeeded with the same playback layout.

The Debug builds used the dependency-free AVFoundation targets in `testflight.yml` for macOS, iOS Simulator and tvOS Simulator. The app builds without the local sign-in hook passed. The localization check with `SWIFT_EMIT_LOC_STRINGS=YES` covered 1,026 entries, 126 dynamic keys and 843 compiler keys. A blank accessibility fallback in the first TV build is now a verbatim empty value.

The Mac CoreTests run completed successfully with the series fixture enabled. Swift Testing reported 247 tests across six suites, including 16 skipped cases. The separate rotation and media runs exercised the two other audiobook fixture modes. No extra libraries were added.

**Still open on TV.** The extra check for rapid Back presses did not confirm the second transition. A revised test waits for focus to return before pressing Back again. That rerun was deferred because the host was already under heavy load with another simulator in use. Revisit this case and the Home to All Audiobooks route with a physical remote. Confirm the [focus of the secondary actions](native/tv-book-actions.png) with chapters and an active timer.

## Individual recording artwork

[Series and progress](https://github.com/SebastianKater-Wegscheider/Kater/issues/3) includes the artwork on each recording. The first concrete problem reported with the new list was that different parts of a series looked alike. Compare the earlier [Mac rows](native/mac-book-episodes.png) and [TV rows](native/tv-book-episodes.png). The listener should be able to recognise a particular part by its jacket, play it, then return to the same selection. The series tile still represents the group. CarPlay has no series list.

### Review before changing the rows

The local editable file `design/Audiobook Series Covers.figcraft` extends the original linked study with individual recordings. Start at 00 Shelf, 01 Series and 03 Title match on iPhone, iPad, Mac and Apple TV. In 01 choose the second part and return, then open the resume row for 210. Check the numbering gap in 18, the missing artwork in 19 and playback from search in 03. Start 08 to test loading, retry and cancellation. The first validation found two unreachable TV destinations below the visible list. After correcting those routes the FigCraft Present run visited both ends of all 1,119 links across 206 reachable frames.

- Use the selected recording’s cover, including on the resume shortcut and direct search hits. Show a fixed square and keep the whole cover visible. Missing artwork keeps the same space and the same play action. A decorative image adds no focus or accessibility stop.
- Use 56 points on iPhone, iPad and Mac, 96 points on TV. Preserve the existing system play control, the full-row target and TV focus. Let titles and progress wrap before clipping. At accessibility sizes keep the cover visible and give the text room.
- Compare [iPhone](previews/iphone-book-covers.png), [iPad](previews/ipad-book-covers.png), [Mac](previews/mac-book-covers.png), [TV](previews/tv-book-covers.png), [search](previews/iphone-book-result.png) and [missing art](previews/tv-book-missing.png). The sample jackets are fictional. The app reads artwork from the connected server.

### Comparing individual covers

The [Mac recording list](native/mac-book-covers.png) shows four different jackets for parts 1–4. Part 5 has no image. A system headphones symbol keeps the title and play control aligned. Compare the [English list](native/mac-book-covers-en.png), [narrow accessibility layout](native/mac-book-large-type.png) and [direct title result](native/mac-book-match.png). The shortcut and search result both use the same recording and progress for 210. The app stacks the text below the image when the text size requires more room. The entire row plays the recording.

The Mac test window used the compiled SwiftUI views with a loopback fixture. The probe checked search, playback, rewind, refresh, natural end, saved progress, a simulated outage, retry and switching profiles. The fixture test compares the artwork bytes for 1, 2 and 210 and checks the missing image for 5. All 11 audiobook tests passed in each of the series, credential rotation and media runs. The separate browsing builds passed for macOS, iOS Simulator and tvOS Simulator. Localization extraction covered 1,025 entries, 126 dynamic keys and 842 compiler keys.

The tvOS simulator repeat passed in both directions. From the [English shelf](native/tv-book-shelf-en.png) and the German Library, compare [focus on part 2](native/tv-book-covers.png) with [frame 01](previews/tv-book-covers.png). Down moved from the shortcut to parts 1 and 2, then Up twice returned to 210. Each jacket stayed inside its row. Select opened playback. After Play/Pause, Back returned focus to [the same recording](native/tv-book-resume.png). Waiting for that focus before the next Back returned to the original series tile. The [Home to All Audiobooks route](native/tv-book-from-home.png) passed as well. This resolves the earlier simulator rerun. Rapid double Back on hardware remains a separate observation.

Compare the [German iPhone list](native/iphone-book-covers.png) with [its design](previews/iphone-book-covers.png) and the [English iPad list](native/ipad-book-covers.png) with [the wide design](previews/ipad-book-covers.png). Each simulator used the opposite system language. The first three parts, the shortcut and the placeholder for 5 are distinct on both devices. The long list continues beneath the native tab bar. The images use the browsing revision from [the first change](https://github.com/SebastianKater-Wegscheider/Kater/pull/6). The simulator-only fixture build opened the series automatically. The iPhone XCTest rerun stalled during the automation launch and was stopped. These captures verify the rendered lists. The full touch, VoiceOver and uncoached checks remain open.

## Choosing what happens at the end

[Continued playback](https://github.com/SebastianKater-Wegscheider/Kater/issues/4) uses the linked 01, 06, 08, 15 and 18 paths in the same local FigCraft study. Compare the [series controls](native/mac-book-options.png) and the [finished recording](native/mac-book-next.png) with the [next action](previews/tv-book-advance.png). The series header offers a per-profile preference, off by default. Compact screens put it in Audiobook Options. Larger screens use the switch or a focusable TV button. The player names the next part and keeps the existing Stop and Back controls. CarPlay gains no new controls.

The integrated Mac run used a silent two-file recording. Let 210 finish with the switch off. The player offered 212, preserving the gap. Turn the switch on and set a sleep timer. The player stayed on 210 when the recording ended. Cancel the timer and let it finish again. Playback advanced to 212 with the player expanded and in a separate run with it minimized. Episode 218 stopped without offering an unrelated book. The fixture returned a 404 for 212, then allowed a retry. The player recovered with 210 still marked finished. Switching profiles restored the original preference and progress.

The first TV walkthrough used the same series option and the remote with the earlier text rows. The new TV focus capture above isolates the cover change. The new iPhone and iPad screen captures also precede the playback option. The combined on-device interactions, spoken labels and viewer observations remain open for field review.
