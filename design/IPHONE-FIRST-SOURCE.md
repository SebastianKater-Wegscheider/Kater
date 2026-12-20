# Finding Kater Test and adding the first source on iPhone

The viewer has two copies on the Home Screen, wants to try the development build and then connect a media library. The test copy must be distinguishable at icon size and with a system tint. Opening the existing app must keep its own sources. The first screen needs a clear reading order, an obvious place to choose Jellyfin and a way to leave without saving. The owner was surprised to see an empty setup when expecting a configured Jellyfin library. They described the seven actions on the [previous screen](native/iphone-first-source-before.png) as chaotic. This capture uses an empty simulator.

## Acceptance

- Identify Kater Test by the name, warm colour and three dots. Keep the release artwork and app identifier unchanged.
- See one short prompt and three source types. Open Media Server and choose Jellyfin, Emby, Plex or Audiobookshelf. Keep audiobooks out of the first screen. Check that the selected sign-in form opens and can be cancelled.
- Choose either Live TV format or open Files & Folders. Close menus, sheets, privacy and settings without losing the setup screen. Invalid input should be correctable. A successful connection leads to its library.
- Read grouped labels and descriptions in both appearances and languages. Allow larger text, scrolling, VoiceOver and reduced motion. Show this view only after restoring an empty profile without an outstanding issue.

The owner requested an iPhone test installation. The local test identity and this welcome screen are specific to iPhone. iPad, Mac and Apple TV keep their existing initial navigation, artwork, keyboard and focus paths. CarPlay has no setup screen. No playback controls or stored credentials change.

## FigCraft review before implementation

Open the editable local `design/iPhone First Source.figcraft` in Present. Start at W00 for the two apps, W01 for light appearance and W18 for dark. The CLI presented the linked endpoints for 99 connections and checked reachability and return paths across 25 frames. I inspected the exported Home Screen, both appearances, both menus and the Jellyfin and Audiobookshelf entry sheets. The file uses local Apple status and material instances and the project's own editable Kater curves.

- W00 places the two marks side by side. Keep the original artwork for Kater. Give the preview a gold to orange ground, a raised dark cat and a row of three dots that survives a single-colour tint.
- W01 → W02 → W04–07 covers the four media choices. W03 → W08–09 covers live TV. Tap outside to cancel a menu. The gear, files and privacy open W11, W10 and W12. Back or Close returns to the first decision. Escape models system dismissal. The two menu anchors use paired chevrons. Files opens directly.
- W04 → W13 → W14 → W17 models a connection. Use E in W04 for an invalid address or F in W13 to try offline recovery. W07 → W19 → W21 requires confirmation. E in W19 shows the empty response. Cancelling leaves the source unsaved. W10 → W23–24 returns to Files. Existing downstream reference frames are 28–33 in `First Run.figcraft` and S02–S05, S08–09 in `Audiobookshelf setup.figcraft`. The latter's S00–01 are superseded for first launch. No removal or destructive action is introduced.
- Keep native menus, buttons, sheets and accessibility semantics. Lay out their labels as a single rounded group using system grouped colours and separators. This allows the group to sit below the mark and above a separate privacy footer while scrolling together at large sizes. Keep the prompt short enough to read as a single thought.

[Icon comparison](previews/iphone-test-icon.png) · [Light](previews/iphone-first-source.png) · [Dark](previews/iphone-first-source-dark.png) · [Server menu](previews/iphone-first-server.png)

The owner asked to shorten the footer after the first review. W01–03 and W18 now show “Datenschutz” (“Privacy”). I repeated Present and checked the dark frame before applying this copy change. W12 keeps the full title of the privacy page.

## Native build and device

The optional [development build script](../scripts/build-iphone-test.sh) stages an isolated copy of the AV-only project. Supply a separate provisioned identifier in `KATER_TEST_BUNDLE_ID` and an Apple development team in `DEVELOPMENT_TEAM`. The script rejects the production identifier and removes the release URL handler from that copy. The script builds locally and leaves installation to the developer. The normal project and the TestFlight specification keep the original mark. Icon Composer requires a file inside its package, so both icon packages contain the same Kater.svg. The test package adds the dots as a separate layer.

| FigCraft | Native | Review |
| --- | --- | --- |
| [W00](previews/iphone-test-icon.png) | [Compiled icon](native/iphone-test-icon.png) | The signed app has the expected warm background, dark silhouette and three distinct dots. The image is the icon resource from the build. System tint and Home Screen masking still need a visual check on the phone. |

Xcode built the iPhone app and simulator test bundle with string extraction enabled. The localisation checker passed for both builds. The side-by-side update used the same development identifier as the existing Kater Test installation. I verified the bundle name, icon, signature and absence of the production URL handler. The device reported an updated test bundle, the original Kater version and installation path unchanged, and the test process running after launch. No app was removed and no private library or credential was inspected.

## Comparison and revision

The first simulator pass matched the three choices. Native vertical centring balances the group between the navigation bar and the footer, placing it roughly 44 points lower than the first draft. I updated the drawings for this alignment and the privacy symbol. [W25](previews/iphone-first-source-large.png) adds an English accessibility size. In the first large-text capture the TV symbol approached the first letter. W25 keeps a clear gap at both ends of each row. A second Present pass covered 26 reachable frames and 105 valid connections. Cap the two decorative symbols in the group at XX Large and let text keep growing and wrapping.

## iPhone simulator

| Task | FigCraft | Running iPhone 17 Pro simulator |
| --- | --- | --- |
| Identify a first action | [W01](previews/iphone-first-source.png) · [W18](previews/iphone-first-source-dark.png) | [Before](native/iphone-first-source-before.png) · [Light](native/iphone-first-source.png) · [Dark](native/iphone-first-source-dark.png) |
| Pick a library | [W02](previews/iphone-first-server.png) | [Native menu](native/iphone-first-server.png) · [Empty Jellyfin form](native/iphone-first-jellyfin.png) |
| Choose live TV | [W03](previews/iphone-first-live.png) | [Native menu](native/iphone-first-live.png) · [Empty playlist form](native/iphone-first-playlist.png) |

The German app ran with English system language. The English app ran with German system language. Native menus open over the selected row and keep the provider order fixed. W02 and W03 were adjusted to this placement and presented again. The native form keeps Continue disabled while the server address is empty.

`AudiobookUITests.testFirstSource` passed on the disposable simulator. It checked the exact German footer label and absence of Audiobookshelf before opening the media menu. It opened Audiobookshelf and Jellyfin, returned to the welcome screen, chose an M3U playlist, then opened and dismissed privacy, files and settings. This test ran before the final decorative-symbol sizing change. The revised iPhone build passed localisation extraction, installed in place and was running on hardware after launch.

The final simulator build passed string extraction with 1,017 catalogue entries, 125 dynamic keys and 779 compiler keys. I rechecked the [German dark view](native/iphone-first-source-dark.png), [English light view](native/iphone-first-source-english.png), [English accessibility size with increased contrast](native/iphone-first-source-large.png) and the [largest German text](native/iphone-first-source-largest.png). The large symbols now leave room before the subtitles. The largest setting wraps “Medienserver” across two lines and puts the later actions below the fold.

## Open review

The phone launch check confirms the process, without a personal Home Screen capture. Check the tinted icon on hardware, VoiceOver reading order, Reduce Motion, the smallest and landscape widths, and scrolling to the last row at maximum text size. Verify the remaining provider choices, failure and retry with the new entry point. The earlier real-server results cover the downstream Audiobookshelf flow. A fresh unaided walkthrough on the revised build is still open.
