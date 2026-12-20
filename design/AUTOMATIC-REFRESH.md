# Finding a new episode without restarting Kater

> Keep Apple template elements inside eligible Apple UI mock-ups. See the [preview restrictions](previews/README.md).

## Review before implementation

Start on Home, leave the app and return after a new film and episode arrive. Stay on the same screen while the library updates. Open Nordwind and go back. The episode list should keep its usual playback order and the viewer's saved position. Also try leaving Home open during the import. The same change should appear with no extra action. CarPlay has no Home rows and does not start a separate subscription.

In the [Mac starting view](native/mac-refresh-before.png), Hochsee leads and Gipfeleis is the only dated film. Keep those cards usable while checking. The updated view should put Nordwind first and show Abendrot ahead of Gipfeleis. Use the existing rows, missing image fallback, offline message and retry. A check with no changes should leave the order intact. No new controls or destructive steps are needed.

Open the local editable `design/Automatic library refresh.figcraft` in Present mode. On each page start at **12 Saved Home**. R simulates returning, T the 15 minute check and J a server notification. In **13 Checking** the same posters remain. N returns without changes. S presents the updated **00 Home**. Open the series (01) and go back. C resets the fixture. F from 13 simulates an outage (06), retry (07) and recover to Home. U from 12 opens an empty source (14). R tries again. Escape backs out. Keys advance this simulation only.

[Phone](previews/iphone-refresh.png) · [iPad](previews/ipad-refresh.png) · [Mac](previews/mac-refresh.png) · [TV](previews/tv-refresh.png) · [Updated rows and details](RECENT-ADDITIONS.md)

FigCraft Present ran 144 steps across four pages. Both local Apple libraries resolved. The link check reached all 60 frames, checked 280 destinations and verified return paths. Keep the existing platform navigation and stable title identities. Do not open a detail, change playback or take focus when the list refreshes. The prototype cannot verify native remote focus or network timing.

## Native comparisons

| Platform | Cached starting point | After import, German | After import, English |
| --- | --- | --- | --- |
| iPhone | [Before](native/iphone-refresh-before.png) | [Light](native/iphone-refresh.png) | [Dark](native/iphone-refresh-en.png) |
| iPad | [Before](native/ipad-refresh-before.png) | [Light](native/ipad-refresh.png) | [Dark](native/ipad-refresh-en.png) |
| Mac | [Before](native/mac-refresh-before.png) | [Wide](native/mac-refresh.png) | [Narrow](native/mac-refresh-en.png) |
| Apple TV | [Before](native/tv-refresh-before.png) | [German](native/tv-refresh.png) | [English](native/tv-refresh-en.png) |

The simulator fixture starts with a saved fictional listing. The initial comparison kept the source offline. A local server sent a new episode and film during the repeat. Nordwind took the first spot and the suggested episode remained Fährte. The Mac app read the active catalogue over loopback and rendered Home offscreen. The test image for Abendrot is Kater’s icon. On the [phone with larger type and increased contrast](native/iphone-refresh-large.png), captions remain visible with the tab bar over the bottom of the scrolling list. The first English TV capture reached the system Home Screen. A fresh simulator confirmed the handshake, delivered the change and captured Kater in English. The TV capture shows the hero and the start of the row. The simulator used the opposite system language to the app. A test-only scroll brought the rows into view on mobile. No viewer participated.

## Checks on 19 and 20 December 2026

- A loopback server exercised a foreground check, an authenticated socket, the keep-alive response and four change messages. The burst led to one full read. Home and Library updated in the same process, and a saved version choice survived. An unchanged foreground check fetched progress. A simulated outage retained the existing catalogue. A later check picked up removals. A fresh image store reused the poster, logo and backdrop after one network request per variant.
- The [refresh tests](../Tests/MediaCoreTests/JellyfinUpdateTests.swift) use a shortened interval to check timing, cancellation and pending work. [Artwork tests](../Tests/MediaCoreTests/ArtworkTests.swift) exercise storage limits, corruption, sign-in isolation and removal. With storage fixtures enabled, 214 tests ran successfully and 17 optional tests were skipped.
- Debug builds succeeded on macOS and the iOS and tvOS simulators. The localisation check covered 971 entries, 125 dynamic keys and 788 compiler keys. Device Release builds covered 768 compiler keys. There are no new strings.
- Development-signed build 43 updated an iPhone 16 and Apple TV 4K. Both started from the updated path. Existing settings predated installation, new encrypted artwork files appeared and no new Kater crash reports were found. The local TV build excludes the system Top Shelf extension. No physical device screenshots or library names are included.
- After provisioning was renewed, both devices launched the re-signed build from the new installation path. The iPhone had to be unlocked to verify startup. File metadata confirmed retained settings and artwork on both devices, and further growth in each image cache.

The review stays open for physical remote and keyboard focus during an insertion, manual navigation and playback return, VoiceOver, reduced motion, a real server import on both devices and an uncoached walkthrough.
