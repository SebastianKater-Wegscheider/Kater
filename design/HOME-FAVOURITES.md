# Favourite channels on Home

A viewer found three unstarred channels under “Jetzt live” on iPhone. The supplied screenshot stays private. The old Home selection used the first three stations whenever no favourites were available. That selection also supplied the large live playback action and the Apple TV shelf.

## Task and criteria

Open Home, go to Live TV, star Field One and return to Home. Play it from the favourite row, close playback and remove its star. Return to Live TV to find it again. The same task applies to iPhone, iPad, Mac and Apple TV. CarPlay has its own audio list and no Home shelf. The tvOS system Top Shelf is separate.

- Home can feature and list only channels with a star in the current profile that still resolve in the current lineup. Preserve the existing order and the higher priority of films or episodes. Stepping from Home stays within that favourite list.
- With no matching stars, omit the live highlight, row and heading. Keep other rows and access to sources. On a TV with only a live provider and no other Home content, explain how to add a favourite using the existing empty state. The sidebar must remain usable.
- Return from playback to the launching view. Removing the last star clears the live selection immediately. All Channels stays available. A missing schedule, loading or provider failure must never add an unstarred station.
- Keep the existing row-order preference and label the row consistently in English and German. Use native controls, including the existing star or channel menu. No new confirmation or change to stored favourites.

## FigCraft review before implementation

> Keep Apple template elements inside eligible Apple UI mock-ups. See the [preview restrictions](previews/README.md).

Start at **00 Home** on each of the iPhone, iPad, Mac and TV pages in the local editable `design/Home favourites.figcraft`. The two local Apple libraries resolved for the mobile and desktop studies. TV uses an original focus study.

Open Live TV (01), select the star (02), return to Home (03), play (04) and close back to 03. On mobile or Mac, remove the star from Home (05). On TV, return to Live TV to change it (02 → 01). The diagram uses D to simulate the last star disappearing. G checks missing guide data, F a failed provider, R the settings label. Retry goes from 07 to 06. Complete or fail the load and return. Escape returns from each study. A star is reversible and needs no destructive confirmation.

Headless Present covered 84 steps across four pages. The link check found 40 reachable frames and 160 valid destinations with routes back. The mock-ups isolate the live-only case and use fictional channels. The native app keeps its existing film and episode layout, source controls, programme reminders and platform playback UI. The highlighted TV star in the guide represents the existing favourite action. Playback close returns to the originating list. No custom controls are needed.

| Platform | No star | Field One starred |
| --- | --- | --- |
| iPhone | [Sources](previews/iphone-home-stars-empty.png) | [Favourite](previews/iphone-home-stars.png) |
| iPad | [Sources](previews/ipad-home-stars-empty.png) | [Favourite](previews/ipad-home-stars.png) |
| Mac | [Sources](previews/mac-home-stars-empty.png) | [Favourite](previews/mac-home-stars.png) |
| Apple TV | [Empty state](previews/tv-home-stars-empty.png) | [Favourite](previews/tv-home-stars.png) |

## Native comparison

The pre-change app reproduced the unexpected recommendation and three unstarred channels with a single fictional playlist on all four platforms. Each run created a fresh local account with the same fictional station names and provider order. The Mac check hosted the native SwiftUI view in an isolated window.

| Platform | Before | No matching stars | One favourite |
| --- | --- | --- | --- |
| iPhone | [Three channels](native/iphone-home-stars-before.png) | [Sources](native/iphone-home-stars-empty.png) | [Field One](native/iphone-home-stars-star.png) |
| iPad | [Three channels](native/ipad-home-stars-before.png) | [Sources](native/ipad-home-stars-empty.png) | [Field One](native/ipad-home-stars-star.png) |
| Mac | [Three channels](native/mac-home-stars-before.png) | [Sources](native/mac-home-stars-empty.png) | [Field One](native/mac-home-stars-star.png) |
| Apple TV | [Three channels](native/tv-home-stars-before.png) | [Empty state](native/tv-home-stars-empty.png) | [Field One](native/tv-home-stars-star.png) |

Home now uses the same indexed favourites as the Live TV group, including for the last selected station and the playback list. The existing row remains in the same position in Settings. It reads “Favourite Channels” or “Lieblingssender” and continues to use the original stored key. A local check verified a custom order, a duplicate, the default and the new display label.

- The [iPhone with a deleted favourite](native/iphone-home-stars-stale.png) showed only the remaining Home sections. On Mac the image matched the zero-star state pixel for pixel.
- In the [two-channel case](native/iphone-home-stars-two.png) the list contained Field One and Studio Zwei in provider order. For [missing listings on iPhone](native/iphone-home-stars-missing.png) and [Mac](native/mac-home-stars-missing.png), the station still had its playback action. The app retained native source controls and their status indicators.
- The [long name in dark appearance](native/iphone-home-stars-long.png) wraps at an accessibility text size with increased contrast. The star remains separate from playback. iOS used German app copy with English device language and the reverse. The Mac study used explicit English and German view locales.
- In the mixed library, [without a favourite](native/mac-home-stars-mixed-empty.png) the new movies follow Continue Watching. [With one favourite](native/mac-home-stars-mixed-star.png), Field One sits between the two film rows and the same movie retains its resume point.
- On the first TV pass the open system sidebar covered the first words of the empty state. Giving the hint the available width and centring it vertically restored the layout from 00 and 05. The German message was fully visible with the sidebar expanded on the second pass.
- The English tvOS simulator run with German system language moved focus from Watch Live to the [only channel tile](native/tv-home-stars-focus.png), up to Watch Live and back to the sidebar. In German, starring [Alpine in All Channels](native/tv-home-stars-added.png) raised the count to one and kept all nine stations. The first Back from the star moves to the group list. Reaching the main sidebar requires a further step left.
- Both remote tests passed. The first return attempt stayed in the groups. The next one sent Up while the sidebar was opening. After allowing the sidebar animation to finish and confirming the selected tab, [Home showed only Alpine](native/tv-home-stars-return.png) in both the highlight and the row. The viewer could move down to the tile, back up and out to the sidebar. These corrections were confined to the test sequence.

## Verification and open review

The mobile, Mac and TV debug builds used AVPlayer and emitted localisation keys. The signed iPhone release included mpv and SMB support. Installation was verified on an iPhone 16. The native comparisons above use local fixtures. There was no guided viewing session on that phone.

The localisation check passed with 785 compiler keys across the debug builds and 733 for the release. The combined Swift, storage, network, Plex and local IPTV runs passed 216 distinct test functions. One Trakt timing test exceeded its deadline during the initial parallel builds and passed in the full rerun without code changes. Three optional Jellyfin session tests and two mpv tests were outside this run.

A separate check linked the Mac debug objects and exercised the real library, guide selection and playback state. It started with a deleted favourite, added one star, selected it and stopped. A single station had no next station. With two stars set in reverse order, stepping in either direction stayed within those two in provider order. Removing both stars restored an empty selection and kept all nine channels available. This check covered state transitions without waiting for decoded video.

The new iOS regression test uses the large local lineup, stars the second station from Live TV and removes it from Home. It also checks the empty state and continued access to both stations. Xcode built the test bundle. Two attempts stalled starting the test runner. On the next attempt the simulator reported the app in the foreground after XCTest had already timed out at launch. No iOS interaction assertion ran. The iPhone and iPad images above came from independent simulator launches.

The review remains open for the full touch and playback return path, provider failure and recovery, VoiceOver traversal, reduced motion, Mac keyboard navigation, a physical remote and an uncoached viewer walkthrough. The change preserves the current per-device, per-profile storage of favourite channels.
