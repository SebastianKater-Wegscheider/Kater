# Listening to a saved edition

[Issue #147](https://github.com/SebastianKater-Wegscheider/Kater/issues/147) covers downloads from Audiobookshelf. The viewer wants to play the edition they selected, even if the server reuses the same identifier for a different recording.

## Before the change

The existing iPhone Simulator download journey could save a two-file recording, cancel deletion, open Downloads and remove the item. In an isolated playback probe, a new 20-minute recording opened the earlier 60-minute files, chapters, cover and checkpoint. A one-file revision with the same duration also selected both old files. Pausing an incomplete transfer left the previous cover in use.

## Review before implementation

Start at R00 on iPhone, R18 on iPad or R36 on Mac in the local editable `design/Audiobook Editions.figcraft`. The English and German studies use invented content and original study elements. The converted Apple libraries referenced in the design index were unavailable in this checkout. Walk the following tasks in Present.

* Open **Kurze Überfahrt** from the catalogue. Listen uses the server edition. Cancel loading, retry an offline error or return to its chapters.
* Choose **View Saved Edition**. Check **Die letzte Fähre**, its progress and chapters, play and return. Open Download Options, cancel removal, then explicitly remove it. Only then can another edition take the space of the previous one.
* From Downloads open the saved title directly. A partial download cannot play or resume against different files. Keep cancellation and removal available. A matching catalogue restores the ordinary single page. A missing or rejected source must not gain access through the saved copy.
* The compact iOS 15 study begins at R60. Apple TV R54 and R57 retain streaming and remote Back without a download action. CarPlay has no audiobook download browser.

All 201 links in 68 frames ran through the native Present controller. The first version sent Back from a download to the catalogue detail. A dedicated return to Downloads corrected this. The design keeps Listen primary, shows the saved copy separately and keeps removal behind confirmation. Provider events and completion transitions in Present are simulations.

## Native comparison

| Task | Present | Native |
| --- | --- | --- |
| Open the current recording | ![iPhone 02](previews/edition-current.jpg) | ![Current edition and saved route](native/edition-current.jpg) |
| Choose the saved edition | ![iPhone 03](previews/edition-saved.jpg) | ![Saved chapters and progress](native/edition-saved.jpg) |
| Inspect the original on iPad | ![iPad 21](previews/edition-pad.jpg) | ![Stored audiobook](native/edition-pad.jpg) |
| Return to the download on Mac | ![Mac 39](previews/edition-mac.jpg) | ![Original Mac chapter list](native/edition-mac.jpg) |
| Stream on Apple TV | ![TV 55](previews/edition-tv.jpg) | ![Replacement and first chapter](native/edition-tv.jpg) |
| Compact Touch layout | [R63](previews/edition-touch.jpg) | [Current](native/edition-touch-new.jpg) · [Saved](native/edition-touch.jpg) |

On iPhone 17 Pro and iPad Pro simulators, the generated audio compresses the hour and twenty minutes of the separate identity probe into four and two minutes respectively. The missing artwork intentionally shows the fallback. The German phone on English and the English iPad on German both opened **Das Ufer** from the replacement and **Nebelbank** from the two-file download. The [removal warning](native/edition-remove.jpg) allows cancellation. Reopening kept the copy. A matching catalogue [restored the single page](native/edition-return.jpg). Only confirmation removed the original. The fixture rejects a download progress update while the other edition is current.

The Mac VM used an isolated debug harness with temporary in-memory test credentials because the guest keychain stalled. It ran the download, native [current](native/edition-mac-current.jpg) and saved detail views, chapter and player selection, reconnection, matching catalogue and explicit removal in both language directions. It did not validate Mac keychain persistence. A private tvOS harness opened the same detail view with a local fixture. Select played the expected chapter, Menu returned to Listen, the replacement had no download action and [restoring the original](native/edition-tv-return.jpg) restored its chapters. Both language directions passed.

For the mobile regression, run `python3 scripts/audiobookshelf-fixture.py --replace-edition` locally. In another terminal run `python3 scripts/check-simulator.py phone --only testBookEdition` and repeat for `pad`. Restart the fixture between runs. The tests use silent generated audio and no external account.

Automated checks also exercise a reused ID with different ordered files at the same duration, an interrupted copy, legacy metadata, a missing item, cancellation and pending progress. Only matching items or retained recording checkpoints need expanded file data. At most four such requests run at once. The result retains catalogue order and keeps unverifiable downloads separate.

Playback was checked through the native controls, player state and generated tracks. Physical devices, audible output, spoken VoiceOver, a full appearance and text-size matrix and a fresh viewer walkthrough were not observed.

The compact layout ran in English on a German iPhone SE simulator at 320 by 568 points. Pulling down once revealed Search. Pulling again refreshed the catalogue. The test opened the replacement, selected the saved edition, played its second chapter and cancelled removal. After the fixture stopped, [offline playback](native/edition-touch-offline.jpg) still reached Nebelbank. Confirming removal emptied Downloads.

The first private Touch test expected the old title in the last refreshed catalogue after removal. The repeat checked the [cached replacement](native/edition-touch-cache.jpg) and explicitly excluded the old title. Opening it offline exposed [Try Again](native/edition-touch-retry.jpg). Retrying kept that action available without restoring a false offline badge. The original, unchanged-catalogue test still expects the original title. The simulator used a modern runtime and cannot establish compatibility on iOS 15 hardware.

## Downloaded listening progress

For [#176](https://github.com/SebastianKater-Wegscheider/Kater/issues/176) and [#177](https://github.com/SebastianKater-Wegscheider/Kater/issues/177), the task is to pause **Die letzte Fähre**, close the player and listen on another device without refreshing the library. A deliberate rewind should follow the listener. If both devices changed the position independently, cancelling the [existing choice](native/iphone-audiobooks-positions.png) should preserve both positions.

Before implementation, checked the saved edition and return frames in Present using the existing local study above. R03 → R10 → R03, R21 → R28 → R21, R39 → R46 → R39 and R64 → R65 → R64 cover the saved player. Reviewed the previous linked walkthrough and the [iPhone conflict and recovery evidence](AUDIOBOOKS.md#iphone-simulator-comparison). The player, controls, navigation, focus and strings stay the same. The change concerns which position reaches the existing player and when it reaches the server. Apple TV streams and CarPlay has no download browser.

Run `scripts/check-listening.sh` on Mac with the loopback fixture port free. Before the fix a delayed lookup left a stop unsent, and a second client started at 1:37 despite 2:33 on the server. After the fix two isolated listening models using silent downloads verified the final rewind, automatic retry after a failed write, a fresh open and a paused resume without catalogue refresh, conflict cancellation, a stalled server, edition isolation and replay from a selected chapter after completion.

The test uses AVPlayer and temporary profiles with simulated server responses. System media controls are stubbed. The native comparisons above are earlier evidence. A live server, physical device handoff, background suspension and a fresh viewer walkthrough remain unverified.
