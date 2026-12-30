# Personal music playback in Kater Test

**Design and device review open.** Follow [#186](https://github.com/SebastianKater-Wegscheider/Kater/issues/186), the [Home and player studies in #215](https://github.com/SebastianKater-Wegscheider/Kater/pull/215) and the [native Apple TV book card](TV-LISTENING-CARD.md). Inspect the first source, Home, Library and current book before starting. Keep editable studies and server information local.

## Decisions from FigCraft Present

Use the original Kater controls for books, video, Live TV and files. Retain the selection and credentials of profiles without music. A listener adds a music source, opens an album and selects a song. The compact player stays available while browsing. Returning from a book or video leaves the song paused at the saved position. A different profile must never see that queue. Use the existing system tab accessory and expand into a sheet. On TV give the remote a separate path from the book to All Audiobooks and back, with generous space below the progress line.

- In `Watch Listen Discover.figcraft`, begin at K280, K334, K388 or K442 for iPhone, iPad, Mac and Apple TV. The scripted Present review covered the second 16:9 episode, resuming the book, the adjacent audiobook collection and the horizontal music row in English and German.
- In `Connect Music.figcraft`, begin with S000 for iPhone setup or S094 for mixed Listen. Try each provider separately. Select Library, choose Artists, Albums, Songs or Playlists and return from the same album. Try bad credentials, cancellation, retry, an empty collection, replacement and removal. The design walkthrough exercised those paths in both languages on the four layouts.
- In `Find and Save.figcraft`, start with Discover or Search. Look for an available recording, save it locally and return via Saved for Later. The scripted walkthrough checked saving, removal, search, empty results and recovery. No external service receives a request through these actions. Keep request simulations outside the app while the provider review in [#187](https://github.com/SebastianKater-Wegscheider/Kater/issues/187) is open.

## Native checks still required

Compare each platform with the corresponding drawing and previous Kater screen. Verify German and English, opposing device language, accessibility, focus and Back, recovery, isolation, performance and an uncoached walkthrough. Check lock screen controls, interruptions and actual listening on devices. Simulator and fixture checks alone cannot establish compatibility with a live server or playback on hardware.

## Native simulator review

In Debug builds with the app and system set to opposite languages, use an isolated loopback library. All names, artwork and audio are synthetic. Playback uses a short nonmusical calibration signal. The mixed Home checks combine a simulated channel lineup, three in-progress films with no art, a book without a cover and an existing paused music queue. The private test driver and injected items are absent from the app. A placeholder tests geometry, not image quality.

| Task | Earlier Kater or design | Simulator |
| --- | --- | --- |
| Keep the current activity visible | [Home design](https://github.com/SebastianKater-Wegscheider/Kater/blob/64c215f6421c93c2b06fc17cd1ed33b4b27b5fb0/design/previews/modes-home.png) | [iPhone Home](native/music-iphone-home.png) |
| Expand and collapse a single player | <img src="native/iphone-audiobooks-english.png" width="235" alt="Previous iPhone book player"> | <img src="native/music-iphone-player.png" width="235" alt="Native iPhone player showing a song, scrubber and route control"> |
| Select the book and return via All Audiobooks | [Previous TV card](TV-LISTENING-CARD.md) | [Book focus](native/music-tv-book.png) · [Returned focus](native/music-tv-back.png) |
| Keep playback in view while choosing what comes next | [Original player study](https://github.com/SebastianKater-Wegscheider/Kater/blob/64c215f6421c93c2b06fc17cd1ed33b4b27b5fb0/design/previews/modes-play.png) | [iPhone queue](native/music-iphone-next.png) · [TV player](native/music-tv-player.png) |

### What changed after running the app

- The iPhone mixed profile kept Home, Watch, Listen, Discover and Search available throughout the switch back to Home. The video frames use 16:9. The progress line sits below the book’s time remaining. The music shelf represents a collection and the accessory represents a single song. A real collection can have only one recent item.
- On iPhone, connect the fictional library from setup, choose the [studio album](native/music-iphone-album-de.png), play, expand the accessory and open Playing Next. Both languages passed. After saving the [album](native/music-iphone-saved.png), the local list was available in [Discover](native/music-iphone-discover.png). The earlier German album capture predates the save button.
- On TV, the first accessory outside the navigation stack took focus after opening All Audiobooks. Back left Kater. Moving the inset into the current destination restored the shortcut on return. Home uses the existing 184-point cover with extra separation above progress. The album and expanded player initially competed with the accessory and the first transport action. Give Play or Pause priority. Use a horizontal arrangement on TV so artwork and transport do not push Stop below the screen. Moving down now reaches Playing Next. Back returns to the player and a second Back returns to the album.
- Search for the selected item inside connected libraries. Revoke a source and try again. Treat a missing entry, a network failure and a rejected credential separately. Never issue an acquisition request because a search or playback attempt failed. These recovery cases still need a native comparison.

The [German TV player](native/music-tv-player-de.png) uses the same transport order. A transparent TV list let the album show through the queue. An opaque system screen now separates [Playing Next](native/music-tv-next-de.png) from the album. The repeated German walkthrough reached the queue, returned to the player and collapsed it to the same album.

The iPad simulator reached the queue in English. Its default sheet left the lower controls below the fold. A [page-sized player](native/music-ipad-player.png) now keeps the transport, route picker, queue and Stop visible together at the tested portrait size. Split view, larger text and keyboard focus still need review. The macOS target compiled in Swift Package Manager. The Mac development signing check could not complete with the available provisioning.

### Coverage and limits

| Capability | Evidence | Still open |
| --- | --- | --- |
| Connected playback | Simulated DroppedNeedle login, album play, visible elapsed time, pause on relaunch and queue access on iPhone and TV. Transport tests cover both provider roots and byte ranges. | Real servers, audible output, Apple TV remote hardware, interruptions, route changes and gap measurements |
| Profile isolation | Storage tests use an isolated Keychain service and synthetic account data. Check queue identities, cross-profile rejection and removal. | Device switching during playback, search and background transitions |
| Browse | English and German layouts with fictional data, local album save, mixed Home and All Audiobooks return. No server mutations or external catalogue. | Large libraries, keyboard and accessibility walkthroughs, reduced motion, spoken feedback and an uncoached comparison |
| Request providers | The separate state study in [#201](https://github.com/SebastianKater-Wegscheider/Kater/issues/201) is independent of playback. | Live actions, membership writes, automatic transfers, service permissions and review under #187 |

The storage-enabled Swift run reported 318 tests in the main group, including 27 fixture skips, and 13 display tests. No failures. Device playback, performance, service compatibility and distribution review remain open under [#200](https://github.com/SebastianKater-Wegscheider/Kater/issues/200). The private Kater Test build is a separate development check. No personal installation, upload or release is implied.

### Additional regression checks

A fresh iPhone simulator used the fictional Navidrome fixture alone. Enable player API key sign-in, enter the library root with a proxy subpath and save. Choose Harbour Lights, save the album, play and open the queue via the compact player. The [expanded player](native/music-iphone-navidrome.png) showed advancing time. This covers the client's extension negotiation and sign-in against the synthetic service. Actual deployment versions remain untested.

The standalone audiobook check now records whether starting a book asks the previous music session to relinquish playback. It also checked a rewind during a save, an upload failure, cancellation of conflicting offline progress, a stalled server, a replacement recording and selecting a chapter after completion. These use silent players and an isolated fixture. They cannot establish the timing of a hardware route change.

### When the compact player has room for only one line

The iPhone mixed profile at Accessibility Large with Increase Contrast cut off both the song and the artist in the system tab accessory. From Listen, the listener should still be able to identify the song, expand it to see the artist, then collapse it to the same position. Keep Play or Pause and Next separate from the expansion target.

In the local **Compact Music.figcraft** supplement, start at A00 or A02 for iPhone, A04 or A06 for iPad. These are isolated type studies of the accessory on K023. The [single-line variant](previews/music-accessory-large.png) devotes the available height to the title. All eight expand and collapse links passed in FigCraft Present in English and German. The controls outside this path use the original walkthrough. The study uses original drawings and approximates system type.

Use the same vertical fit check as the audiobook accessory. Retain the artist or recovery status as a spoken value and show both lines whenever they fit. This concerns the fixed-height iOS and iPadOS tab accessory. Mac and TV use independent insets. CarPlay has no such tab accessory.

On the iPhone simulator, compare [the original clipping](native/music-compact-before.png) with [Accessibility Large](native/music-compact-large.png). [Standard text](native/music-compact-standard.png) retains the second line. At [the largest accessibility setting](native/music-compact-maximum.png), the title can truncate horizontally. Its full text and artist remained the accessibility label and value. The automation expanded the player, found the artist and returned using Minimize in English at standard size and German at maximum size. A swipe over scrollable content did not always dismiss the sheet. The explicit control worked. Check actual VoiceOver speech, long names and iPad on hardware.

### When the server disables music apps

For [#190](https://github.com/SebastianKater-Wegscheider/Kater/issues/190), compare the original [phone form](native/music-before-signin.png) with [the disabled service state](previews/music-service-disabled.png). In **Connect Music.figcraft** follow Save → music access disabled → retry, then check Cancel. Present reached S016/S134 on iPhone, S252/S370 on iPad, S488/S606 on Mac and S724/S842 on TV and returned to the editor. The original implementation showed a generic failure for this case. Map the specific disabled-service reply to local guidance. Preserve the editable fields for another Save, distinguish credential rejection and never copy server messages to the screen. CarPlay has no account editor.

On a clean iPhone simulator with the system language opposite to Kater, the local fixture rejected the first Save with a disabled API. In English and German, the explanation appeared and the next Save opened the fictional library once the fixture enabled access. No credentials were retyped. The regression test keeps unrelated errors with the same numeric code separate. Messages that differ from the known response still use the generic error. The updated storage run reported 323 tests including 27 fixture skips, plus 13 display tests. Native recovery checks on iPad, Mac and TV remain open.

### Settings entry after the mobile preferences change

Keep the [reviewed Settings entry](MOBILE-SETTINGS-ENTRY.md) at S00 and S20. On iPhone and iPad open Profiles & Settings and expand Sources. Use the same music provider links as in the direct Sources list, then return to the expanded list. Keep the preferences first. The direct entry on all platforms retains its Music section.

On a clean iPhone simulator, the [German](native/music-settings-de.png) and [English](native/music-settings-en.png) runs opened preferences with the provider links hidden. Expand Sources, open DroppedNeedle and go back. Both provider links remained available. The simulator used the project build label and the opposite system language. Check the same path on iPad after this integration.
