# Stability, security and efficiency review

19 December 2026 · Kater 0.1.0 (43) · Working tree based on `365c1b5`

The review covered provider requests, local connections and caches, resumable downloads, media relays, playback progress, catalogue paging and large imports. The changes affect the shared Swift implementation. Screens, focus, navigation and localized error messages are unchanged.

The [open-source client comparison](CLIENT-REVIEW-43.md) evaluates further options for live streams, Plex refreshes and IPTV memory use.

## Priorities and implementation

The first priority was preventing incorrect writes and unbounded network buffering. The second was keeping long sessions reliable and improving costs measured with the project's synthetic libraries.

| Priority | Finding and impact | Implementation and evidence |
| --- | --- | --- |
| P1 | Several provider clients buffered responses without a limit or checked size only after allocation. A large response could exhaust memory. | [HTTP](../Sources/MediaCore/HTTP.swift) validates status and declared size, counts delivered chunks before appending, and cancels oversized responses. [Loopback tests](../Tests/MediaCoreTests/FileSourceTests.swift) cover unknown length, compressed data, redirects, authorization failure, cancellation, empty replies and recovery. |
| P1 | A response could fail after the last block was checkpointed. A retry could then accept a file from a failed transfer. Two writers could also reopen the same path. | [DownloadWriter](../Sources/MediaCore/Downloads.swift) takes a nonblocking exclusive file lock, rejects links and nonregular files, and waits for successful completion and read-back verification before recording the final checkpoint. Tests interrupt the last block twice, attempt a competing write and verify the resumed bytes. |
| P1 | A delayed refresh could write listings or favourites under a renewed connection with the same UUID and source type. | [Vault](../Sources/MediaCore/Vault.swift) verifies the current saved account before a write. Renaming a connection remains safe. [Storage tests](../Tests/MediaCoreTests/StorageTests.swift) verify stale credentials, another playlist, local renames and retention of downloads. |
| P2 | Long media transfers inherited the API's 60-second total timeout. Some partial responses were checked only by their starting offset. | [FileSource](../Sources/MediaCore/FileSource.swift) uses an independent transfer session with a 15-second idle timeout. It validates range bounds, declared body length and known totals. Tests include ignored ranges, invalid spans, cancellation and resumption. |
| P2 | The shared network session could retain automatic authentication state. | Provider, download, AVPlayer relay and mpv input sessions disable automatic credential and cookie storage. Explicit request headers remain in use. The provider redirect policy also rejects URLs containing user information. |
| P2 | M3U parsing repeatedly searched each line, allocated a list of all lines and formatted each digest byte separately. | [IPTV](../Sources/MediaCore/IPTV.swift) scans lines incrementally, reads quoted fields once and checks cancellation during import. Files, channels and subtitles share a hexadecimal encoder. [Tests](../Tests/MediaCoreTests/CoreTests.swift) verify all byte values, an existing channel identity, CRLF, quoted commas, relative links and cancellation. |
| P2 | A repeated box-set page could grow the catalogue, and extreme retry dates or thumbnail sizes could trap on conversion. Failed artwork requests could grow the cache during an outage. | [Pagination](../Sources/MediaCore/LibraryDiscovery.swift) checks for duplicates and incomplete pages. [Trakt](../Sources/MediaCore/TraktSession.swift) handles out-of-range dates. [Artwork](../Sources/MediaCore/ArtworkStore.swift) bounds thumbnail sizing and failed keys, separates cache keys and stops collecting preload requests after 14 unique rows. |

### Transfer limits

The new defaults allow 16 MiB per ordinary provider response and 96 MiB for a complete M3U or Xtream channel list. Server artwork uses 8 MiB. Emby Connect and TMDB retain their previous 1 MiB and 4 MiB limits, now checked during transfer. XMLTV keeps its separate file-backed path. Larger legitimate responses can be rejected. These limits apply per response and do not bound total process memory or decoded object counts.

The implementation follows Apple's guidance on [receiving data in chunks](https://developer.apple.com/documentation/foundation/fetching-website-data-into-memory) and [disabling credential storage](https://developer.apple.com/documentation/foundation/urlsessionconfiguration/urlcredentialstorage). The tests exercise synthetic servers and local files. They do not establish the security of third-party servers or the native decoders.

## Measured effects

The [scale fixture](../scripts/check-scale.swift) ran on the same arm64 Mac with Swift 6.4.2. Both binaries were built directly from the working tree with whole-module optimization, before and after the edits. The fixture uses generated data and omits network and decoder time. The table shows medians of three runs of each binary, alternating which binary ran first. All fixture assertions passed.

| Workload | Before | After | Change |
| --- | ---: | ---: | ---: |
| Import 100,000 channels | 6.954 s | 0.792 s | −88.6% |
| Index the same channels | 1.425 s | 1.374 s | −3.6% |
| Import 10,000 channels | 0.607 s | 0.081 s | −86.7% |
| Index 10,000 files and 20,000 sidecars | 0.518 s | 0.220 s | −57.4% |
| Parse and apply 240,000 programmes | 0.952 s | 0.933 s | −2.0% |
| Whole fixture, elapsed | 11.052 s | 3.975 s | −64.0% |
| Whole fixture, user CPU | 10.942 s | 3.913 s | −64.2% |
| Whole fixture, peak resident memory | 261.5 MiB | 272.8 MiB | +4.3% |

**Memory remains open.** Peak process memory varied from 207.9 to 264.3 MiB before and 246.1 to 272.8 MiB after. Sorting each channel's programmes in place removes an intermediate copy. The process measurements still show a higher median peak. Profile individual stages on a memory-constrained device before setting a memory budget. Small time differences also need more samples.

## Regression checks

- The baseline Swift run passed with optional fixtures disabled. After the changes, the Swift run with isolated Keychain and storage fixtures passed 186 test functions. Eleven MediaCore functions and two mpv functions were gated by other fixtures.
- [HTTP and file fixtures](../scripts/check-files.py) passed 11 tests. They now run in the Swift CI job. The [Plex fixture](../scripts/check-plex.py) passed three tests covering two servers, direct playback, seeking and separate watch state. The [local IPTV provider](../scripts/provider.py) and synthetic transport files covered M3U, Xtream, guide failure, busy responses and packet preservation. Together these runs exercised seven more distinct tests.
- In total, **193 distinct test functions passed** across these runs, counting each function once. An additional local integration check used synthetic Jellyfin and Emby servers from [the connection fixtures](../scripts/check-connections.py). Both handled login, library lookup, direct playback preparation, stop progress and logout. The Jellyfin download was interrupted at 2,097,152 bytes. The resumed file matched all 4,518,000 expected bytes.
- Swift compiler builds of the AVPlayer variant linked arm64 executables for macOS, the iOS simulator (iPhone and iPad) and the tvOS simulator. The tvOS Top Shelf module compiled separately. The localization checker passed with 953 entries, 125 dynamic keys and 768 compiler keys. License checks passed for 50 records.

## Verification still open

- The local Jellyfin service did not become ready after repeated attempts, including a 180-second wait. The real Jellyfin round trip, Quick Connect and expired-session restart tests remain open. The standalone Keychain lifecycle test and both mpv playback tests were also skipped. The synthetic server checks and isolated storage tests cover only part of those paths.
- There was no Xcode archive, interactive playback run or hardware test. No paid services, viewer accounts or real playlists were used. A long-running multi-gigabyte download and failure under physical disk pressure remain untested. The suite checks timeout configuration, space accounting, interruption and byte recovery separately.
- The guide's build label now matches the project. The tracked-file documentation check still flags two links in `design/README.md`. Both targets, `design/IOS-ENTRY.md` and `design/TV-43.md`, already exist locally outside the Git index. A separate working-tree check including local files passed. Existing design work remains unstaged.
