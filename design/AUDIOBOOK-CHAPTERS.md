# Choosing a chapter from an audiobook

[Issue #8](https://github.com/SebastianKater-Wegscheider/Kater/issues/8) starts in Library on a standalone audiobook or a book in the individual list. The [original detail page](native/mac-chapters-before.png) ends at the play button. The first reported problem was a listener seeing the chapter in the mini player with no chapter list on the same book’s page. The original [player chapter picker](native/iphone-audiobooks-chapters.png) remains available.

## FigCraft review before implementation

Open the editable local `design/Audiobook Chapters.figcraft`. Start at 00 Library or 01 Book detail. The walkthrough uses fictional titles and local Apple components on the available platforms. All 60 frames were reachable in Present. The second pass added a mini player to the three return states and verified both endpoints of 306 connections. This tests navigation in the prototype. Focus, playback and spoken feedback need native checks.

| Platform | Task |
| --- | --- |
| [iPhone](previews/iphone-book-chapters.png) | Choose Morgenrot. Collapse the player. Compare the marked chapter with the [mini player](previews/iphone-playing-book-chapters.png). |
| [iPad](previews/ipad-book-chapters.png) | Check long titles and timestamps in narrow and wide layouts. Recover from the [failed request](previews/ipad-retry-book-chapters.png). |
| [Mac](previews/mac-book-chapters.png) | Open the detail from the list, select by keyboard, then dismiss the player and keep the selection. |
| [Apple TV](previews/tv-book-chapters.png) | Move down and back from Continue Listening. Select an entire row. Back returns to the list of chapters. |

- Keep Continue Listening first. Reading the list must open no playback session and leave progress untouched. Use chapter times on the whole-book timeline, including when a chapter spans two files.
- Select the cover in 00. In 02 use Enter for success, M for an untitled chapter, E for missing chapters, or F for failure. Retry returns to loading. Escape goes back. Omit an empty section. Keep playback available even when the chapter request fails.
- On 01 select any of the three rows or resume. A waveform and selection trait mark the current chapter. Times align at the trailing edge and can move under long titles at large text sizes. In 10 use Enter to play, F to fail or Cancel to return. Check retry and return from the player. An explicit selection starts at the chapter boundary even if the mini player is paused. The normal resume button keeps the saved position.
- Reuse the current session’s chapter list when available. File-only chapters can appear after playback has read the file. CarPlay has no audiobook detail page. Series episodes keep their existing direct play action.

## Native review

The native checks use fictional recordings and the local Audiobookshelf fixture. The Mac probe hosts the compiled SwiftUI detail view in an isolated window with its own preferences and listening state. The simulator harness signs in to the fixture and opens the same detail view. These shortcuts are local to the test harness.

| Check | Evidence and observations |
| --- | --- |
| Mac, saved and live position | Compare [before](native/mac-chapters-before.png), [saved position](native/mac-chapters.png) and [after seeking](native/mac-chapters-active.png) with frame 01. The first pass dimmed the selected title in an inactive window. The revised row uses system blue, a heavier title and a waveform so selection has a non-colour cue. |
| Mac, language and width | [Wide, English](native/mac-chapters-en.png) leaves the German provider titles intact. At [346 points with an accessibility size](native/mac-chapters-large.png) the time moves below the title and the missing title becomes Kapitel 2. |
| Mac, missing data and recovery | An [empty result](native/mac-chapters-empty.png) removes the heading. A [failed request](native/mac-chapters-retry.png) offers retry below the play button. A simulated click [restored the list](native/mac-chapters-recovered.png) after the fixture changed from HTTP 503 to 200. A click on the third row reached 2:30. |

The silent Mac playback probe checked a saved position of 1:37. Opening the detail left it untouched with no playback session. Selecting Morgenrot started in the second file at 2:30. Jumping while paused to 0:00 and while playing to 1:30 reused the session. Continue Listening restored the subsequently saved 1:43. Retry kept the choice after a simulated server error on open. A chapter selected during a pending open also won over the saved position.

The Swift suites passed with 248 core and 8 player tests reported, including 45 skips in the default configuration for optional services, fixtures, storage and media. Separate series, token rotation and media runs exercised all 12 audiobook tests across the three configurations. The checks include malformed and overlapping entries, missing metadata, the chapter list before and after opening a session and independent file boundaries. Debug builds for Mac, iOS and tvOS passed the compiler string audit with 1,028 entries, 126 dynamic keys and 845 compiler keys.

### TV revision

The initial remote test reached both chapter rows in both directions. It played chapter two, paused, returned to the selected row and returned to the library. On the way down, the floating system title overlapped the jacket. In frames TV 01 and 12 the heading belongs above the cover. Keep these elements in the same scrolling stack on TV so they cannot intersect. Retain the system Back action and the existing full-row TV focus style.

The repeat tvOS 27.2 simulator runs passed in German with an English system. Compare [the entry](native/tv-chapters.png) with TV 01. Down moved from Continue Listening through the first and [second rows](native/tv-chapters-focus.png). Up and Down reversed direction. The title now scrolls offscreen above the jacket without covering it. The system scroll position depends on the focused row. Select started [Nebelbank at its beginning](native/tv-chapters-playing.png). After Play/Pause, Back [restored focus](native/tv-chapters-return.png) as in TV 12 and a second Back [returned to Library](native/tv-chapters-library.png).

### Touch revision

On iPhone and iPad the fixture returned the chapter list, but the first design stalled when the rows replaced the loading view. Delaying entry until the library appeared isolated the issue to the detail layout. With the same book and simulator, replacing the nested lazy stack with a regular vertical stack let the page render and the app return to idle. The list still scrolls with the book details as a single page. Compare the [dark](native/iphone-chapters.png), [light](native/iphone-chapters-light.png) and [increased contrast](native/iphone-chapters-contrast.png) captures to iPhone 01. The German app used an English system. When the accessibility text size increased, the start time moved under the title and lower rows required scrolling. Keep the same frames, ordering and full-row tap targets.

On the iOS 27.2 phone simulator, the second walkthrough used XCTest taps from the library without the automatic detail shortcut. The accessibility query found the saved second chapter selected and the third title available. A tap on Morgenrot started [chapter three](native/iphone-chapters-playing.png) in the second file. Pausing and collapsing left the [mini player](native/iphone-chapters-return.png) on that chapter. The compact screen now needs scrolling for lower rows. The selection trait followed the player. Tapping the first row while paused started [chapter one](native/iphone-chapters-first.png) at the beginning. Stop and Back returned to the library. The regular phone UI suite also checks the list before playback.

On the iPadOS 27.2 simulator the automatic jump during startup still stalled in the harness. A clean run with only fixture sign-in injected, using the actual Library button, passed with English UI and German system settings. Compare [the book](native/ipad-chapters.png), [player](native/ipad-chapters-playing.png) and [return to the book](native/ipad-chapters-return.png) against iPad 01 and 08. The selected chapter and the mini player agree. A second selection from pause and Back to Library passed as on the phone.

### Open review

The test-only startup shortcut is absent from device builds. The exact cause of the timing problem with this shortcut on iPad remains unconfirmed. Both touch tests used the normal navigation controls for the final walkthrough. No automated test covers every transition at extreme text sizes. Full keyboard navigation, spoken VoiceOver order, reduced motion, split-window use, very large chapter catalogues, physical-device interaction and an uncoached walkthrough remain open. The isolated Mac window did not expose a usable key loop. No private recording was used.
