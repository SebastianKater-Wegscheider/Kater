# Personal music catalogue in the development client

Review started 31 December. See [Connect Catalogue](CONNECT-CATALOGUE.md), [Connect Music](CONNECT-MUSIC.md) and [the preview restrictions](previews/README.md). Only the test service supplies fictional data. Keep the private development integration separate from the regular release.

## Starting points

- The previous [catalogue simulation](CATALOGUE-SIMULATION.md) accepted fictional choices without a provider. The updated task starts with a working but empty library, asks for separate consent and uses the real device-grant, search, request and playback routes against a local test service.
- The first Apple TV run showed the welcome controls through the sign-in form. Compare the [original single-surface editor](previews/connect-music-tv-connect.png) at S715 and S833, reached from S708 and S826 in Connect Music. Reuse that reviewed form and its return path with an opaque native presentation. Keep focus in the editor until Save or Back. Apply the same rule to the TV confirmation. Check the original menu again after dismissal.
- The catalogue task starts at L000/L031, L062/L093, L124/L155 and L186/L217. The recording confirmation warns about the held-album case. The server receives one recording ID. Use the existing library for Play after a fresh lookup. Selecting an album opens the library detail for the matched release. Keep search results and playback independent.

This review is open for native comparisons, accessibility and platform coverage. Prototype clicks and simulated services provide no evidence about a real account or physical device.

## First native comparison

On compact iPhone, the keyboard remained over the second version after Search and a second artist line repeated the source above Play. Dismiss the keyboard at submission, give long album titles their second line and keep the playback source once when a single library matches. On TV, the system sidebar indicator covered the large Discover heading after closing the sidebar. Preserve room above the music destinations and follow the title clearance from L186. Leave vertical space between the shelves. Recheck both changes in the running app.

The first tvOS confirmation sheet clipped Cancel and left the heading dim. Restore the full-height L200/L231 review with the service, scope, consequence and both choices on one opaque surface. Back and Cancel return to the same selection. Do not select Send Request on return. Check on a 1080p simulator.

## Native review on 31 December

| Walkthrough | Native result |
| --- | --- |
| Connect an empty library at L031 and L093, then explore | [German iPad](native/personal-pad.png) shows album and artist shelves with empty listening history. Landscape artwork, a playlist or a previously played track is never needed for entry. |
| Search at L031 and compare recordings | [German iPhone 13 mini](native/personal-results.png) keeps both versions readable in dark appearance, larger type and increased contrast. Submission dismisses the keyboard. |
| Check the recording and destination at L217 | [German Apple TV](native/personal-tv.png) shows both actions in one view. The simulator used the remote to reach the result and confirmation. Cancel and Back leave the service unchanged. |
| Check the library before Play | [English iPhone](native/personal-playing.png) shows the playing accessory after the service indexed the synthetic recording. Compare the earlier [simulation](native/preview-confirm.png), where an import never led to library playback. |
| Return after relaunch and select an album | [Personal requests](native/personal-restored.png) kept the original recording. [Album confirmation](native/personal-album.png) shows the edition caveat. The local service observed one submission of each kind. |

Run `python3 scripts/music_fixture.py --personal --port 18950` on the simulator host. Run `PersonalCatalogueUITests` on a fresh simulator for each language. The test drives the normal connection form, catalogue approval, search, request, status and playback controls. Only the loopback test service supplies the code and approves it. The server serves original synthetic test signals. No real catalogue or account was contacted. The regular release contains no personal catalogue UI.

English and German completed on iPhone and Apple TV, German on iPad. Each task ran with the opposite system language. The iPhone English run additionally checked relaunch and album submission. The test service implements a delay between accepting a request and adding the item to its library. Native review found two problems during the first attempt, an overlapping TV editor and the phone keyboard covering results. Both were corrected and retested. The earlier picture of playback was a simulation. This review exercised the transport and player.

Mac window and keyboard review, an accessibility pass with spoken output, reduced motion, maximum text sizes across the flow and uncoached use remain open. The observations above come from scripted simulator runs. CarPlay has no connection or request interface.
