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
