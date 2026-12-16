# Build 39 · Large IPTV playlists

Kater 0.1.0, 16 December 2026. Private development build. This build includes the [build 38 channel browser](BUILD-38.md).

## Organisation

- [Live groups](../Sources/MediaPlayer/LiveGroups.swift) show shortcuts for favourites, recent tunes and all channels. Repeated prefixes become expandable sections within each source. A single occurrence remains flat. Separators include a vertical bar and spaced chevrons. Slashes inside a quality label or a 24/7 group stay intact.
- **Manage groups** controls display names, visibility, ordering, folders and the original playlist view. Settings apply to the active profile and survive a provider refresh with stable IDs. A renamed provider category can receive a new identity. Anyone with access to the profile can restore hidden groups.
- [Stream selection](../Sources/MediaCore/LiveOrganisation.swift) recognises quality suffixes including SD, HD, Full HD, UHD and resolution labels. Combining variants requires the same source, group and base name, distinct qualities and no conflicting nonempty guide IDs. The default keeps separate rows. When combined, a saved stream preference wins over the preferred quality, then provider order. A manual selection is available from the context menu. Network errors do not silently switch to a different stream.
- [Search](../Sources/MediaCore/StationIndex.swift) normalises Unicode decoration, checks group labels and aliases, and includes current and future programme matches. Favourites and frequently watched channels rank ahead of other station matches. Explicit searches can still return individual variants. The in-player list uses the order that launched playback.
- [Station artwork](../Sources/MediaPlayer/StationMark.swift) delays requests during fast scrolling, shares in-flight work, limits simultaneous downloads to four and decodes thumbnails outside the UI actor. The memory cache has a 12 MiB cost limit.

## Local checks

- The main test run passed 167 tests and skipped 11 fixture-dependent tests. Five of those passed in a separate loopback run, bringing the total to 172 distinct passes. Six server-dependent tests remain unverified in this run. The eight [lineup tests](../Tests/MediaCoreTests/LiveLineupTests.swift) cover headings, profile storage, build 38 migration, duplicate provider labels, group edits, programme ranking, quality choices and numeric searches.
- The [scale check](../scripts/check-scale.swift) imported 100,000 fictional streams and 500 dividers. Grouping produced 50 folders and 500 provider groups. Combining HD and 4K pairs produced 50,000 rows. Explicit search still found the alternate stream in the final group.
- A single Mac run during simulator testing measured 29.5 seconds for import and 5.2 seconds to build the index. Global quality search took 525 ms and scoped search took 2.9 ms. These timings exclude the 140 ms input delay. A separate 10,000-station case checked 240,000 XMLTV listings and 10,000 wrapping channel steps. Device timings will vary.
- A loopback provider supplied M3U and Xtream data and four transport streams. The mpv test decoded a frame from each with VideoToolbox. Other tests checked Keychain lifecycle, transport pacing and preservation of compressed packets and timestamps.
- The [Mac browser check](../scripts/check-guide.swift) verified navigation between the first and last of 10,000 channels, group selection, favourite stepping, retained schedule data after a failed refresh, saved preferences through refresh and their removal on disconnect.
- The [playback check](../scripts/check-live.swift) verified recovery via HLS, reconnection on the selected station, cancellation on close, interruption while paused, explicit handling of an occupied provider slot and cleanup after rapid changes. At most one connection was active. Closing playback left zero.

The iPhone 17 Pro and iPad Pro 11-inch simulator checks passed for group selection, quality search, opening the scoped guide and returning to channels. The iPhone showed nine complete rows at the default text size. A later fix gave a pinned shortcut and its provider row separate SwiftUI identifiers. The Apple TV 4K simulator test verified both rows after the fix. It opened the synthetic 60,000-channel list, verified the absence of the featured card and playable divider, moved remote focus to a channel and checked that playback stayed closed.

The local archive checks passed on iOS and tvOS (arm64) and macOS (arm64 and x86_64). The hybrid archives contain the local mpv and FFmpeg candidate. No signing, upload or Apple validation took place.

## Reproduction

Run the following checks separately. The simulator UI case generates 60,000 fictional channels across 600 groups. It uses no credentials or remote streams. A stopped preview simulator created by the project may be cloned with the optional `--clone-preview` flag. On iOS the clone starts the fixture once before UI automation to allow for first-launch registration. Only the disposable test device is removed.

```sh
PLAYER_STORAGE_FIXTURES=1 scripts/test.sh -j 2 --disable-automatic-resolution --no-parallel
scripts/check-scale.sh
python3 scripts/check-guide.py
python3 scripts/check-simulator.py phone --only testLiveLineup --boot-timeout 1050 --settle 28
python3 scripts/check-simulator.py pad --only testLiveLineup --boot-timeout 1050 --settle 28
python3 scripts/check-simulator.py tv --only testLiveLineup --boot-timeout 1050 --settle 18
python3 scripts/testflight.py --lgpl --build-number 39
```

For the additional transport and storage tests, start the local [fixture provider](../scripts/provider.py) with the generated media in place. In a separate shell, run these commands after the main test run.

```sh
PLAYER_FIXTURES=1 PLAYER_HD_FIXTURES=1 scripts/test.sh --skip-build --no-parallel --filter 'mpvLiveTransport|liveCatalogues|pacedTransportBytes|relayPreservesCompressedTracksAndTimestamps|keychainLifecycle'
scripts/check-live.sh
```

## Remaining checks

A physical iPhone and Apple TV are still needed to evaluate real touch and remote handling, sustained scrolling, memory pressure with provider logos and guide refresh while watching. Signed distribution, TestFlight upload and Apple validation remain open.
