# Kater on a four-inch iPod touch

Design review for [#30](https://github.com/SebastianKater-Wegscheider/Kater/issues/30). Native review remains open.

## Intended evening

Start without an account. Pick one source, resume Nordlicht at 18:42, switch subtitles, pause and return to the same episode. When the server goes offline, open a verified download or tune to Alpine. Continue listening to Die letzte Fähre with the display locked. Return to the same chapter, then stop from the mini player.

The starting points are the existing [iPhone setup](native/iphone-first-source.png), [portrait controls](native/iphone-portrait.png), [listening player](native/iphone-audiobooks-player.png) and [current Home](../docs/images/iphone-home.jpg). There is no existing iPod build. These reference captures come from previous running versions. The first small-screen simulator attempt did not reach setup. See the later running builds below.

## Present walkthrough before implementation

Use the local editable `design/iPod touch.figcraft`. The two local Apple libraries resolve. They have no matching iOS 15 four-inch templates. The drawings use original rows, type and artwork, with native iOS 15 controls planned for the app. No glass, sensor housing or Home indicator is simulated. The final strict CLI walkthrough validated 47 reachable frames, 202 links and return paths, and presented the endpoints of 157 distinct directed transitions. This is a prototype check. It cannot establish native timing or gesture behaviour.

| Start | Try | Expected result |
| --- | --- | --- |
| [P00](previews/ipod-P00.png) | Choose a server, playlist or local files. Cancel, then connect. F during P15 simulates failure. | One primary choice per row. Retry or return to setup without an unintended save. |
| [P16](previews/ipod-P16.png) | Open P17 and resume in [P18](previews/ipod-P18.png). Pause, inspect tracks and rotate to [P34](previews/ipod-P34.png). | Preserve the item, audio selection and position. Keep the caption clear of controls. Close returns to the detail. |
| P16 | Download, pause and continue via P23 and P36. Visit P22, cancel removal at P32, then confirm. Try [offline](previews/ipod-P43.png). | Verified downloads stay available. Removal applies only to the selected local copy. |
| [P21](previews/ipod-P21.png) | Open a chapter, change speed and minimise. C presents conflicting progress. | Play, seek and pause remain reachable without scrolling. Keep the current position when minimised. Explicitly choose a position after a conflict. |
| [P30](previews/ipod-P30.png) | Switch channels, open the guide, try a channel without listings. F at P31 simulates a failed tune. | Retain selection on return. Give a clear retry and exit. |
| P16 | Search P41, clear filters at P42. Open settings for profile, language and source removal. A shows [larger type](previews/ipod-P46.png). | Search and playback language remain independent. Allow text to wrap. Confirm removal separately. |

The initial landscape caption disappeared over bright artwork. The second review added a dark backing, separated the three transport targets and replaced misleading Back links at tab roots with Settings. On the device use an inline navigation title, a single stack per tab, a scrolling list and native buttons with at least 44-point targets. Keep the timeline and transport above optional details. Rotate without replacing the player. A smaller book cover leaves the chapter controls visible. The first setup illustration used an approximate mark on an orange panel. The third review removed it. P00 now uses the original vector path from KaterMark, centered typography, a single grouped list of choices, Settings at the top and Privacy at the bottom, matching PhoneFirstSetup. Native controls use the existing template asset and SF Symbols. Allow the welcome page to scroll and hide the mark in compact height. The provider menus lead to their own sign-in pages. The iPod-specific subtitle avoids referring to an iPhone.

## Development build

Run `scripts/check-touch.sh` with Xcode 27.2 and XcodeGen. It generates `KaterTouch.xcodeproj` from [ipod.yml](../ipod.yml), builds without signing and checks the executable, device family, background audio, the 2x Kater icon, the KaterMark template and extracted strings. The debug simulator argument `--ipod-layout` constrains the content to 320 × 548 points below a 20-point status bar in portrait and 568 × 320 points in landscape. The player and modal content use the same constraint. System sheets and safe areas still belong to the simulator. Combine it with `--lineup-fixture` to open a large fictional lineup. No iPod assets are needed.

The development app uses separate storage and a separate bundle identifier. It registers no production URL handler. The existing App Store and TestFlight projects are unchanged. The AVPlayer project does not include mpv or SMB. The optional SMB build and the hybrid work are tracked separately in [#31](https://github.com/SebastianKater-Wegscheider/Kater/issues/31).

## Native review

The unsigned device executable, debug library and preview library all report arm64 iOS 15.0. The device family is 1. The iOS 18.4 simulator build and the localization check passed with 1,100 catalog entries and 159 compiler keys. A separate arm64 iOS 26 type check exposed conditional Observation attributes in the first version. Splitting the affected property declarations fixed the error. The corrected AVPlayer path also passed arm64 type checking on tvOS 26 and macOS 26.

The iPhone SE (third generation) simulator runs the real compact app. Its status bar, empty side margins and space below the constrained view belong to the simulator. The first German pass wrapped two descriptions and left an empty Continue Watching header for a TV-only library. The revision uses shorter source descriptions, separates audiobook progress from video progress, omits empty headings and surfaces channels on Home. Compare the original iPhone, the revised prototype and the constrained running views below.

| iPhone reference | P00 | German, light | English, dark |
| --- | --- | --- | --- |
| ![Existing setup](native/iphone-first-source.png) | ![Revised prototype](previews/ipod-P00.png) | ![German on English system](native/ipod-de.png) | ![English on German system](native/ipod-en.png) |

| Large text | Home with only live TV |
| --- | --- |
| ![Accessibility Large](native/ipod-large.png) | ![Fictional lineup](native/ipod-home.png) |

The two standard-size captures show all three descriptions on one line and Privacy above the lower edge. The native gear uses the system tint. At Accessibility Large the rows expand and the view scrolls. A complete VoiceOver walkthrough is still needed. The TV fixture shows the first three stations and their current programmes. The empty Continue Watching heading is gone. These screenshots use launch language overrides and fictional data. These stills do not establish playback or provider authentication.

### Repeating the compact UI checks

Use a fresh iPhone SE (third generation) simulator with default text size. Set SIMULATOR_ID to its UUID. Generate fictional media with `scripts/fixtures.sh` and leave `python3 scripts/provider.py` running in another terminal. Use a single test runner because the fixture accepts only one stream. The UI test runner requires iOS 17 or newer. The device application retains its iOS 15 minimum.

```sh
xcodegen generate --spec ipod-tests.yml
xcodebuild -project KaterTouch.xcodeproj -scheme KaterTouch \
  -destination "id=$SIMULATOR_ID" -parallel-testing-enabled NO test
```

The simulator run used a silent, one-minute colour bar video and the local test provider. In German, open the Jellyfin form, cancel and return from Privacy. In English, choose Alpine, watch live, pause, rotate, return to portrait, play, change to City News and close the player. The test checks the guide on return. It uses no external account. The first target check measured 16 points for Privacy inside a 44-point layout. Giving the whole label frame a rectangular hit area fixed this. Programme reminders use the same treatment.

| Sign-in sheet | Guide | Portrait player |
| --- | --- | --- |
| ![German sign-in](native/ipod-sign-in.png) | ![Alpine guide](native/ipod-guide.png) | ![Alpine playing](native/ipod-player.png) |

| P34 layout reference | Native paused live channel |
| --- | --- |
| ![Landscape controls](previews/ipod-P34.png) | ![Paused in landscape](native/ipod-landscape.png) |

The live controls use channel changes in place of movie seeks. This landscape pass covers rotation and accessible playback controls with test video. Film subtitles, long captions and provider-specific tracks remain open.

## Scope at the first review

The proposed target uses the iPhone device family, which also includes iPod touch. Existing modern iPhone, iPad, Mac and Apple TV screens keep their native controls. CarPlay has no iPod setup path. No change to distribution is planned here. At the first review, native comparison remained open beyond setup, the TV-only Home, guide and live playback samples. Advanced library personalization, Trakt and TMDB workflows, provider-specific playback options, subtitle tools, queue management, Picture in Picture, handoff and system integrations were still pending. App Intents are unavailable on iOS 15. Exercise portrait and landscape, long provider labels, large text, light and dark appearance, contrast, VoiceOver, Reduce Motion, German with English system language and the reverse. Repeat on a physical seventh-generation iPod including headphones, lock-screen controls, battery and memory pressure. Verify modern devices separately. No independent viewer observation or first wrong turn is available yet.

## Second compact walkthrough

The new editable file is `design/iPod parity.figcraft`. The starting app at 45f1451 has the [guide](native/ipod-guide.png), [player](native/ipod-player.png) and [Home](native/ipod-home.png) above. Several actions from the current iPhone title menu, playback settings, channel manager and file browser have no compact destination. Preserve the existing welcome screen and the real Kater mark. Reuse shared actions and preferences. Keep lists vertically scrollable with the primary action before metadata. Avoid nested sheets when an action changes the playing item.

The second walkthrough ran before the UI changes. All 84 frames, 376 links and return paths passed the strict FigCraft check. Present opened both ends of 277 distinct transitions from eight flows. The original P00, P16, P21 and P30 starts remain. The added starts are below. Both Apple libraries resolve. Use native lists, menus, confirmation dialogs and navigation on the four-inch display. The player retains its own controls so that live and file playback share one transport across decoders.

| Start | Viewer task and expected return |
| --- | --- |
| P47 from P17 | Queue a film next, reorder, shuffle and play. Cancel P50 and check the same order. Confirm and return via P74. Correct a match at P51, filter P52 and manage P53 without deleting media. |
| P56 from P20 | Adjust captions and timing, open playback information, change chapters or use Picture in Picture when supported. Return to the same selection and position. Pause or cancel P61 before automatic advance. Handle missing tracks at P77 and failed alignment at P76. |
| P63 from P04 | Reorder Home, change search scope and hide spoilers. Connect Trakt, cancel sign-in or unlink with confirmation. Search TMDB for a local file, recover from no matches and remove only the mapping. |
| P70 from P30 | Filter groups and favourites, edit or cancel a group, move to the previous channel, inspect timing and return to the guide. P73 adds a second stream only when the playback engine supports it. |

| Queue | Library | Playback | Settings | Channels |
| --- | --- | --- | --- | --- |
| ![Queue](previews/ipod-P48.png) | ![Filters](previews/ipod-P52.png) | ![Options](previews/ipod-P56.png) | ![Preferences](previews/ipod-P63.png) | ![Groups](previews/ipod-P70.png) |

These are navigation sketches for the iOS 15 development app. The iPhone, iPad, Mac and Apple TV interfaces already offer their own platform controls. No new CarPlay route is involved. Keep the native review open for each path until exercised.

### Transport and recovery review

A further Present pass in the same file covered the interaction details. There are now 96 reachable frames, 437 links, 12 starts and 316 distinct transitions. P84 lists gestures on P18 and P34. Keep buttons as alternatives, preserve the current item on rotate, release temporary speed when a gesture ends and leave an explicit unlock control at P86. Avoid routing system volume through the media engine. In P87–89, use the same station order for buttons, gestures, replay and alternate streams. In P90–92, cancellation must preserve the file, the selected sidecar and the last position. P93 should preserve server series order and the actual chapter across minimisation.

| [Player](native/ipod-player.png) actions | Guide options | File actions | Series |
| --- | --- | --- | --- |
| ![Gestures](previews/ipod-P84.png) | ![Broadcast](previews/ipod-P87.png) | ![Files](previews/ipod-P90.png) | ![Episodes](previews/ipod-P93.png) |

### Launch review

On 45f1451 the compact restore branch displayed only a progress indicator. Restore the exact existing [Kater launch sequence](STARTUP.md) before the viewer reaches P00, P10 or P16. The original editable `Kater Launch.figcraft` iPhone flow passed a separate Present run through all 16 frames and their linked destinations (81 endpoints including starts). Check 00, 01, 02, 03, 12 and 13, the 11/14/15 loop and the still mark with Reduce Motion. Use the same SwiftUI paths, 160-point artboard and timings. Keep restore work concurrent with the entrance. A tab change must preserve the open selection without another entrance.

## Second native review

The compact target now uses the shared Kater launch artwork, preferences, title actions, playback information, queue, group management, subtitle tools, Trakt and file matching. Its navigation uses a single push stack on iOS 15. Use the same poster, station and language data as the viewer's library. A choice of version, caption or download belongs to the selected source. The simulated portrait window reserves 20 points for the status bar and gives the app 320 × 548 points. The surrounding margins and system sheets belong to the SE simulator.

### Compact player menu timing · #30

The viewer opens More on the playing channel, locks and unlocks the controls, inspects Playback Info and returns to the same channel. Channels, Last Channel, Close and the guide must remain reachable. Reuse the reviewed P34 player, P56 playback choices and P84–86 lock and unlock paths above. The existing native menu, labels, item order, target size, sheet routes and timers stay the same. This is a rendering performance check for the compact client only.

On the iOS 27.3 iPhone SE simulator, the original test reached the picture in 12 seconds. XCTest waited a full minute for an animation notification after opening More and again when selecting Lock Controls. The runner eventually reached Unlock Controls. This measures automation waits and cannot establish how long a physical tap takes. Check whether the player can keep updating progress without rebuilding the menu. The comparison uses the saved FigCraft previews and the previous Present walkthrough. The editable file was unavailable for a fresh walkthrough.

Extracting the native menu into a child view with explicit availability flags kept it independent of progress notifications. Before the change the test logged six animation timeouts and the local runner stopped at 420 seconds. After the change the full live path passed twice in 63.3 and 64.4 seconds without that warning. In the second run the test also guarded against a 60-second wait when locking the controls. Both runs exercised unlocking, Playback Info, Channels, rotation, the next and previous stations and return to the guide. Reviewed the picture, info sheet and return captures against the existing player and walkthrough. A separate film test opened the queue, played, paused and returned in 49.2 seconds. The unsigned arm64 iOS 15 build passed the deployment checks. Hardware and spoken feedback remain open.

### Repeating the provider tests

Use a disposable simulator with no saved sources and fictional data only. Keep the two loopback services from the [playback experiment](../docs/PLAYBACK.md#repeat-the-mac-experiment) running. Start `python3 scripts/audiobookshelf-fixture.py` in a separate terminal, using its default silent audio. Run the five standard tests first. The additional tests use a separate compilation flag to avoid requiring Jellyfin or Audiobookshelf for regular UI checks.

```sh
xcodegen generate --spec ipod-tests.yml
xcodebuild -project KaterTouch.xcodeproj -scheme KaterTouch \
  -destination "id=$SIMULATOR_ID" -derivedDataPath .local/touch-ui \
  'SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) KATER_PROVIDER_TESTS' build-for-testing
```

For the film test, put the temporary fixture password file in the installed development app's Caches directory as described by the local simulator harness. Use only the disposable simulator above. The listening test connects to the loopback service and writes its test account to the simulator Keychain. Use the same installation for the download and offline checks. Start the profile check on a separate clean installation. Discard the disposable simulators when finished.

```sh
set -eu
data=$(xcrun simctl get_app_container "$SIMULATOR_ID" cloud.kater.player.touch.dev data)
test -n "$data"
mkdir -p "$data/Library/Caches"
install -m 600 .local/jf/test-password "$data/Library/Caches/local-fixture-password"
run_touch_provider_test() {
  xcodebuild -project KaterTouch.xcodeproj -scheme KaterTouch \
    -destination "id=$SIMULATOR_ID" -derivedDataPath .local/touch-ui \
    -parallel-testing-enabled NO "-only-testing:TouchUITests/TouchProviderTests/$1" test-without-building
}
run_touch_provider_test testMovieAndQueue
run_touch_provider_test testListeningChapters
```

Stop the local audiobook fixture and run `run_touch_provider_test testSavedBookWithoutProvider` in the same shell. This relaunches Kater, resumes the downloaded book, checks that the playing item is protected, then stops and removes only the local copy. Leave the test provider stopped through the retry and empty list checks. On a second fresh simulator of the same type, set SIMULATOR_ID to its UUID and run `run_touch_provider_test testSavedProfile`. This creates a fictional profile and exercises the PIN after relaunch. Avoid running all provider tests together because they deliberately require different source states.

### Host and device checks

The iOS 15 compatibility harness and the unsigned arm64 device build passed. The package check verified the minimum OS, phone family, background audio, development identifier, 2× icon and KaterMark template. At 2065d30 the device and simulator localization scans each reported 1,104 entries, 130 dynamic keys and 496 extracted keys. The unsigned optimized hybrid build with the staged inputs from #31 passed the minimum OS and embedded-library checks. Its executable, Libmpv and libsmb2 each report arm64 iOS 15.0. Its localization scan found 498 extracted keys.

The default host runs reported 254 MediaCore and eight MPV cases, including 45 skipped cases. Follow-up runs covered every one of those 45 by name. The additional checks exercised storage and migration, Jellyfin including Quick Connect, Plex, WebDAV, guides, redirects, high-definition transport, local MKV and live playback. The file harness passed 17 MediaCore and one MPV case. Four Plex cases passed on the two local endpoints. Host playback results apply to the Mac.

Two Jellyfin cases timed out while the host was under heavy load. Both passed separately with unchanged timeouts. A second fixture process was already using the default audiobook port. Repeating the audiobook tests with the loopback port changed in local test copies verified catalogue pagination, cross-file playback, M4B chapter boundaries and the playback round trip. No service credentials or private media are needed.

### Compact Back label

In the first settings run, UIKit shortened the originating title to the device's German “Zurück” beside the English “Audio & Subtitles” and “Home & Search” headings. P04, P56 and P63 in the linked review above already specify the short localized Back action and the return to the same selection. Use that label on the native navigation item in compact settings. Preserve the system back gesture, navigation history, target and focus. Avoid changing the process language or the appearance of any other navigation stack.

### Hit testing

In the first live and movie walkthrough, the player menu exposed two accessibility button elements in the same place. A centre tap in the wide title menu could also miss its text. Preserve the actions and destinations reviewed in P17, P47 and P56. Make the entire label area respond and let the native menu provide its single accessible label. Confirm with a real tap followed by an assertion on the destination.

### Native comparisons on iOS 18.4

Use the iPhone SE (third generation) with the compact simulator flag. The surrounding device canvas is wider and taller than the review area. Screens show fictional content.

| Walkthrough | Observed result | Running app |
| --- | --- | --- |
| P04 → P63 → P55 | English on a German device. Open Home & Search, inspect the settings and return to setup. The shorter Back label now stays in English. | [Browse](native/ipod-browse.png) |
| P56 → P57 → P62 | Open playback preferences and inspect the subtitle preview, appearance and position. The controls scroll with the list. | [Playback](native/ipod-preferences.png) · [Subtitles](native/ipod-captions.png) |
| P63 → P64 | The code action stays unavailable with no client ID. Back returns to settings. No live Trakt account was used. | [Trakt](native/ipod-trakt.png) |
| P70 → P30 | Toggle Original playlist in both directions, choose All channels and clear an empty search. Check the visible group names and list order. | [Manage groups](native/ipod-groups.png) · [Channels](native/ipod-channels.png) |
| P27 → P21 → P26 → P29 | Connect to the local bookshelf and choose the second chapter at 1:30. Pause and minimise. Verify the mini player offers Play. The player and mini player now have distinct test identifiers. | [Chapters](native/ipod-chapters.png) · [Listening](native/ipod-listening.png) |
| P31 → P56 → P59, P86 and P95 | Tune Alpine, lock and unlock, check AVPlayer in Playback Info, open Channels, pause, rotate and resume. Switch to City News, choose Last Channel, then close to the original guide. | [Info](native/ipod-playback-info.png) · [Landscape](native/ipod-live-paused.png) |
| P52 → P17 → P47 → P48 | Connect temporarily to the local Jellyfin fixture. Add Alpine Light, cancel Clear Queue, play the retained item, pause, resume and return to Library. | [Movies](native/ipod-movies.png) |

The test switch initially stayed off when tapping the row. Tapping the visible thumb and verifying both values exercised the native switch. The menu checks tap the centre of the named control, validate its minimum size and verify the resulting menu actions. The system volume view needs a physical route. The simulator does not render its track.

### Remaining evidence

These samples do not establish full feature parity. The compact review still needs end-to-end validation of multi-server and profile isolation, disconnected movie downloads and conflicting playback positions, matching and collections, external account flows, sidecars, track changes, multiview, PiP, autoplay and system playback. The larger-text and contrast samples do not replace a VoiceOver and Reduce Motion walkthrough. The provider tests use local fictional data. No external services, physical devices or uncoached viewers were involved. Keep the iOS 15 runtime, memory, battery, background audio, volume, interruptions, network share and decoder checks open. No release, upload or change to the shipping app identifier is included.

### Keep an audiobook for a journey

On 2065d30, the [chapter screen](native/ipod-chapters.png) started an entire transfer in one tap without the size or a choice to cancel. Once downloaded, it offered to remove even the playing book. The player would silently refuse. Starting on Library, open Die letzte Fähre, check its size, cancel once, confirm and play it after the provider disconnects. Preserve the local copy until the viewer stops playback and confirms removal. Return to the same book or the empty Downloads list.

Before changing the compact view, the local linked `design/iPod offline.figcraft` passed strict validation with 109 reachable frames, 487 connections and 13 starting frames. Present opened both ends of 355 distinct transitions. The additional start is P102 from P24. D advances the check, transfer or verification. F exercises a failure and I opens the active download from P29. Check P103 retry, P97 cancellation, P98–99 pause and resume, P105 verification and P104 protection while playing. P101, P106 and P107 return to the corresponding saved or partial transfer on cancellation. Confirming removal returns to P108. The modern listening view already has size, confirmation and protection during playback. Reuse its copy and native dialogs. Only the compact iOS 15 view changes.

| [P96](previews/ipod-P96.png) before transfer | [P100](previews/ipod-P100.png) after verification |
| --- | --- |
| ![Size before confirmation](previews/ipod-P96.png) | ![Available offline](previews/ipod-P100.png) |

### Modern iPhone comparison

Build the existing KaterMobile scheme from the normal project specification at 46df58e (before the compatibility work) and 2065d30. Run both on a simulated iPhone 17 Pro with iOS 27.2. Fix the status clock at 09:41. Compare the native images at their original resolution and inspect the mismatched regions. The modern build extracted 805 localization keys. The subsequent offline controls live in the compact target only.

| State | Before | With the iOS 15 target alongside |
| --- | --- | --- |
| German, English system, light | [Setup](native/ipod-modern-before-de.png) | [Setup](native/ipod-modern-parity-de.png) |
| English, German system, dark | [Setup](native/ipod-modern-before-en.png) | [Setup](native/ipod-modern-parity-en.png) |
| Large fictional lineup | [Live TV](native/ipod-modern-before-home.png) | [Live TV](native/ipod-modern-parity-home.png) |

English setup was byte-identical. In German the only pixel differences were within the top 153 pixels at the sensor cutout and the top left corner. The app content matched exactly. On Live TV, programme end times and elapsed bars track the actual test time even with the status clock overridden. The station order, controls, tab selection and layout matched. These three screens do not establish performance or interaction parity across the modern app.

### Return from a file source

The dark, increased contrast pass on 2065d30 exposed the German device fallback “Zurück” when the app was set to English. Reuse the localized Back action from the settings review. P00 → P03 → P09 → P05 in the offline walkthrough above covers opening network folders, cancelling and returning to setup. Set the title on the originating item for setup, sources, folders and nested file views. Preserve the system navigation controller and back gesture. No change to other targets or the device language.

### Read the playback action in increased contrast

The [first dark pass](native/ipod-before-contrast.png) showed white text on the system's pale blue fill with increased contrast. The size unit also wrapped to a line on its own. The [file source capture](native/ipod-before-files.png) and the saved audiobook also showed the wrong Back language. Keep the same native playback actions. Use a dark foreground on the pale tint, keep the complete localized size together below the download action and give Downloads the same short localized Back item as file sources.

Before implementing the adjustments, `design/iPod contrast.figcraft` passed the strict check with 111 reachable frames, 501 connections and 14 starts. Present verified both endpoints of 365 transitions. H opens [P109](previews/ipod-P109.png) from P96 and [P110](previews/ipod-P110.png) from P100. L returns to the light state. Check Play and Resume on Home, a film, a book and a channel. The shared style should keep the native press and disabled states on retry and the next episode. The modern targets retain their existing styling.

### Follow-up on the compact simulator

The full set of five standard tests passed together with increased contrast in dark mode. The [file source](native/ipod-files.png) now uses Back with an English interface on a German system. The reverse pairing shows Zurück. Empty WebDAV and NFS forms prevent connection, and cancelling M3U returns to the source picker. The movie test initially found Home still selected after tapping Library on launch. It now waits for an actionable tab, taps once and asserts selection before looking for the destination. Both subsequent runs reached the [film](native/ipod-film-detail.png), kept the title after cancelling Clear Queue in the [queue](native/ipod-queue.png) and returned from the player.

| First pass | P109 and P110 in the running app | Confirmation |
| --- | --- | --- |
| [Low contrast and a split unit](native/ipod-before-contrast.png) | [Before download](native/ipod-book-size.png) · [Verified local copy](native/ipod-available.png) | [Title, size and cancellation](native/ipod-confirm-book.png) |

The chapter test now checks the transfer size, starts Nebelbank, pauses, minimises and stops. Cancelling the first prompt keeps the download action available. Confirming downloads both files. Cancelling removal preserves the verified 3.8 MB copy. Both development builds retained a minimum of arm64 iOS 15.0. The device and simulator AVPlayer builds extracted 508 keys each. The Debug and Release hybrid builds with Libmpv and libsmb2 each extracted 510 keys. All four scans passed against 1,104 catalogue entries and 130 dynamic keys.

After stopping the audiobook service, a new launch opened Downloads and [resumed Nebelbank](native/ipod-local-playback.png) at 1:37. The test paused and minimised, checked that removal was disabled, then stopped, confirmed deletion and exercised [retry while disconnected](native/ipod-retry-book.png). Back returned to the empty list. A separate installation added a [fictional protected profile](native/ipod-profiles.png), relaunched, accepted its PIN and showed setup. These tests used the compact app on iOS 18.4. There is still no iOS 15 runtime observation.

### German offline reading at Accessibility Large

At 81991c2 on an English system, the download list used the system's shortened Back string and the verified file size broke between the number and MB. The second chapter remained playable. The linked `design/iPod reading.figcraft` walkthrough added [P111](previews/ipod-P111.png) and [P112](previews/ipod-P112.png) before revising this layout. All 113 frames were reachable with 15 starts and 510 connections. Present opened both endpoints of 373 distinct transitions. Use A from P22 to open the large list. L returns to the regular layout. Keep the compact library's native Back item in the app language and show the complete size under the offline status at accessibility sizes. Confirm that the viewer can still scroll to the chapter and return from listening. The existing iPhone and iPad navigation is outside this compact change.

| German on an English system | Before | Revised |
| --- | --- | --- |
| P111 | [System fallback](native/ipod-large-list-before.png) | [Localized return](native/ipod-large-list.png) |
| P112 | [Separated unit](native/ipod-large-size-before.png) | [Status and size](native/ipod-large-size.png) |

A supplemental run with Accessibility Large opened the saved copy with the fixture stopped. Both back buttons read Zurück and the complete size stayed on one line. Scrolling to Nebelbank started the [local player](native/ipod-large-audio.png) at 1:30. The simulator's surrounding margins remain visible.

The existing iPhone UI tests for welcome, German preferences and a large channel lineup each passed on iOS 27.2. The first preferences run missed Services & Privacy at the bottom of the sheet. The same test passed separately after restarting the simulator, including Trakt and Files. The source view and existing test are unchanged from 46df58e. This is an intermittent result with no confirmed cause.
