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

## Scope and evidence still needed

The proposed target uses the iPhone device family, which also includes iPod touch. Existing modern iPhone, iPad, Mac and Apple TV screens keep their native controls. CarPlay has no iPod setup path. No change to distribution is planned here. Native comparison remains open beyond setup, the TV-only Home, guide and live playback samples. Advanced library personalization, Trakt and TMDB workflows, provider-specific playback options, subtitle tools, queue management, Picture in Picture, handoff and system integrations need a full parity review. App Intents are unavailable on iOS 15. Exercise portrait and landscape, long provider labels, large text, light and dark appearance, contrast, VoiceOver, Reduce Motion, German with English system language and the reverse. Repeat on a physical seventh-generation iPod including headphones, lock-screen controls, battery and memory pressure. Verify modern devices separately. No independent viewer observation or first wrong turn is available yet.
