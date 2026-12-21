# A shorter Home with favourite channels and listening

> Keep Apple template content inside eligible Apple UI mock-ups. See the [preview restrictions](previews/README.md).

## Viewer tasks and acceptance criteria

A viewer with many starred stations wants to reach the next section of Home without scrolling through the entire lineup. On iPhone, iPad and Mac, start on Home with nine favourites. Play Alpine directly. Then find Lakeside, the fourth favourite, play it and return to the same list. Go back to Home and reach the next section.

- Leave zero to three favourites as they are. Above three, show the first three in provider order and a link with the full count. Open the full list in one action and play any station in the next. Back always leaves Home compact. Changing stars updates both views. The last removal leaves an explanation and a way back.
- Keep all resolved favourites in the playback order, even from the first row. Preserve the last channel highlight, the Live TV group, saved row order and other Home content. Keep playback and star actions separate. Missing listings must leave the station playable.
- On an iPhone with Audiobookshelf enabled for this profile, resume *Die letzte Fähre* from Home in one tap, minimise the player, stop and check the new position. Open the full collection and return without changing the video filters. Surface at most one unfinished recording with progress. With no resumable book or an active mini player, keep the collection reachable. With listening hidden, omit it from Home and row settings.
- Check empty results, missing artwork and author, loading, cancellation, offline retry and a position conflict. A cancelled open must preserve the checkpoint. Reuse the existing player and source controls. No new destructive action.
- Apple TV already keeps all stations in one horizontal rail with direct remote access. The long vertical list is absent there. CarPlay uses separate playback menus. Audiobookshelf was limited to iPhone during this review. The [follow-up review](LISTENING-PLATFORMS.md) extends listening to iPad, Mac and Apple TV and leaves the tvOS system Top Shelf intact.

## FigCraft review before implementation

Start at **00 Home** on the iPhone, iPad and Mac pages of the local editable `design/Compact Home.figcraft`. The two local Apple libraries resolved. The second headless FigCraft Present run walked 90 steps. The graph check found 48 reachable frames, 166 valid destinations and a way back from each. The first export had dark text on a dark glass tab bar. The second uses light labels. Separate frames now preserve the difference between an unstarted collection and one with an active session.

- Choose **Alle (9)** → **Lakeside** → start playback → Back → **Startseite** (00 → 01 → 07 → 02 → 03 → 00). The selected channel is marked on return. The native stack should restore the list position and give keyboard users a way back to the link. A pushed list keeps the next Home section close, even after using a favourite far down the list. Existing native rows keep their star and reminder actions. Use T from Home for three, G or D in the list for missing listings or last removal, F while opening for failure and retry. Escape represents Back.
- On iPhone, choose the book → play → minimise → stop (00 → 11 → 12 → 13 → 21). Use C or F at 11 for the position prompt or a failed start. Open **Alle Hörbücher** (14), E for empty, F for offline, then retry (19). N, H and S on Home simulate no progress, hidden books and row settings. Check the collection links at 17 and 13. Reuse the [listening player and checkpoint decisions](AUDIOBOOKS.md) and keep the system mini player as the only current-session control.
- Use native navigation, scalable title and body styles, a labelled play button and full-size tap targets. Let long heading links move below their heading. Put listening after Continue Watching by default and let the existing order controls move it. Keep the existing highlight first. There are no new custom controls or animations. The study simulates state changes and illustrates a subset of provider details.

| Platform | Home | Destination |
| --- | --- | --- |
| iPhone | [Continue listening](previews/iphone-compact-home.png) · [TV only](previews/iphone-compact-tv.png) | [All favourites](previews/iphone-compact-favourites.png) · [Minimised](previews/iphone-compact-mini.png) |
| iPad | [Three rows](previews/ipad-compact-home.png) | [Return to Lakeside](previews/ipad-compact-favourites.png) |
| Mac | [Three rows](previews/mac-compact-home.png) | [Return to Lakeside](previews/mac-compact-favourites.png) |

## Comparison with Kater

An isolated copy of the pre-change app supplied the baseline. The test playlist has nine fictional stations. The builds use the AVPlayer debug configuration. Only the local harness supplies a playlist, a loopback Audiobookshelf login and the offscreen Mac window. No fixture credentials or test switches were added to the app.

| Task | Before | FigCraft | Native |
| --- | --- | --- | --- |
| Mac, nine favourites | [Full Home list](native/mac-compact-before.png) | [00](previews/mac-compact-home.png) | [Three rows](native/mac-compact-home.png) · [English, narrow and dark](native/mac-compact-dark.png) |
| Mac, all stations | Previously on Home | [03](previews/mac-compact-favourites.png) | [Nine stations](native/mac-compact-favourites.png) · [Empty](native/mac-compact-empty.png) |

The Mac window rendered the real SwiftUI Home and the pushed destination with a supplied navigation path. The borderless host does not show the system toolbar or Back button. It also dims the accent colour. The old capture used a taller window to fit all nine stations. With the new layout the source actions fit in a shorter window. The existing highlight takes up spare height when the page is shorter than the window.

- The [three-station case](native/mac-compact-three.png) has no collection link. [Missing programme data](native/mac-compact-missing.png) keeps the channel names and full count. The zero-star destination was opened directly to check the message that follows last removal.
- A separate state check linked the Mac debug objects. Tuning the third station with the favourites order kept all nine. Next reached the fourth and Previous from the first wrapped to the ninth. After stopping, removing six stars left the final three in order. Removing those left nine stations and no favourites. This checks the playback order and star changes without decoding a stream or pressing a row.
- A standalone check of the ordering code covered the default, older saved orders, a duplicate, a moved listening row and moving other rows while listening was hidden. The original Live Now storage key still maps to Favourite Channels.
- Xcode reported 204 passing core tests, 41 skipped and zero failures. The new listening test covers a rewind, a more advanced older book, finished and untouched books, and positions at the start and end. The iOS simulator and Mac debug builds emitted localisation strings. The catalogue check passed for 1,021 entries, 126 dynamic keys and 808 compiler keys. Xcode also built the iOS UI test bundle.

## Open review

The iPhone and iPad images above are FigCraft previews. The earlier native [two-favourite phone](native/iphone-home-stars-two.png) and [one-favourite iPad](native/ipad-home-stars-star.png) show the starting layout with short lists.

The pre-change iPhone fixture reached the loopback catalogue, then failed with a Keychain error while saving the test connection. The assertion was in the local fixture setup. Repeating with an ad hoc signed build on a fresh simulator reproduced the error. The Mac had less than 300 MB free during the second attempt. The temporary devices were shut down and removed. There is no new mobile capture or passing touch test from these runs.

Repeat [the simulator checks](../docs/SIMULATORS.md) with `testHomePreviewsThreeFavouritesAndOpensTheRest` and `testOnlyFavouritesOnHome` on phone and pad. On a fresh iPhone, run `testListening` and `testEnglishListening` separately with the local Audiobookshelf fixture. The tests now cover the Home collection, returning, resuming, minimising and stopping. Confirm that there is a single active transport, the fourth favourite is still reachable and the count changes after removing a star.

Still open are the interactive return from channel playback, failure and retry on both sources, listening conflicts, an iPad resize, long names, both app and device language combinations, larger text, increased contrast, VoiceOver order, reduced motion and Mac keyboard focus in both directions. The desktop captures used explicit view locales. No hardware checks or uncoached walkthrough took place. Record the first wrong turn in each task during the [alpha review](../ALPHA.md#1-design-that-evening-in-figcraft).
