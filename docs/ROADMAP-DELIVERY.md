# What changed since the roadmap request

**Kater 0.1.0 · Builds 32–39 · 16 December 2026**

The comparison starts with the saved build 31 working tree, including changes that already existed outside Git. Since then, **52 more [roadmap](../ROADMAP.md) entries have been checked**. A1 was checked in build 31. That brings the total to **53 of 78**. The [25 remaining entries](#implemented-in-part-and-still-open) include 15 with partial implementations or local checks. Several entries contribute to a single feature. Counts also include testing, preparation and research.

| Build | Newly checked | Total | What changed |
| --- | ---: | ---: | --- |
| [32](BUILD-32.md) | 41 | 42 | Multiple connections, local profiles, Emby, unified browsing, local files, downloads, playback controls and live TV. [Detailed inventory](#new-in-the-app) below. |
| [33](BUILD-33.md) | 4 | 46 | Plex, optional TMDB identification and named ratings. |
| [34](BUILD-34.md) | 2 | 48 | OpenSubtitles search, preview and optional automatic downloads. |
| [35](BUILD-35.md) | 2 | 50 | Trakt history, sharing and ratings. Nextcloud WebDAV integration checks. |
| [36](BUILD-36.md) | 0 | 50 | SMB and NFS file libraries, folder browsing and playback over a local relay. |
| [37](BUILD-37.md) | 1 | 51 | NFS acceptance against the shared network fixture, playback recovery, large files and diagnostics. |
| [38](BUILD-38.md) | 1 | 52 | Compact channel list, group shortcuts, return position and scoped guide. |
| [39](BUILD-39.md) | 1 | 53 | Provider folders, editable group order, quality variants and search across large playlists. |

The [setup guide](GUIDE.md) covers the new controls. The [candidate checklist](CANDIDATE.md) separates local evidence from live-service, hardware and distribution checks. Build 37 covered **170 distinct passing tests** across the main and dedicated server runs. See [build 37](BUILD-37.md) for channel switching and [build 39](BUILD-39.md) for large-playlist checks.

Build 31 already had Jellyfin playback and progress, M3U, Xtream, XMLTV, AVPlayer, the hybrid mpv/FFmpeg build, autoplay, intro/recap/credit skipping, a queue, countdown, sleep timer, spoiler controls and language preferences. Earlier branding, screenshots, English documentation and licensing work also predate this report.

## Builds 33–37 in detail

| Item | Change |
| --- | --- |
| E7 | Implemented read-only NFSv3. The same [test library](../scripts/network_media.py) passed title and episode search, subtitle loading, AVPlayer and mpv playback on NFS, signed SMB and Nextcloud. |
| C3 | Added experimental [Plex](BUILD-33.md#plex) pairing, Home profiles and PINs, owned and shared libraries, and local or remote HTTPS selection. Single-part direct files support embedded tracks, versions, resume, watched status, chapters and skip markers. Saved titles stay local. Real-account acceptance remains open. |
| E4 | Added [Identify with TMDB](GUIDE.md#optional-file-identification) with permission per folder. Search uses an explicit title, type, language and supplied token. Confirmed matches persist offline. Local edits and NFO metadata take precedence. |
| F6, P13 | Show [named ratings](BUILD-33.md#file-identification-and-ratings) and scales when provided by NFO files, Plex or an approved TMDB result. Generic scores retain their original labels. No direct requests go to IMDb or Rotten Tomatoes. |
| F4, P3 | Added [OpenSubtitles](BUILD-34.md#opensubtitles) search by file or title, preview, timing, removal and restoration of the original track. Automatic downloads require opt-in, a matching language and one eligible release. Saved tracks are encrypted per profile and version. |
| F3 | Added [Trakt](BUILD-35.md#trakt) device approval, history, progress, optional playback sharing and ratings per profile. Local file sharing requires separate consent. An encrypted queue allows review or cancellation after a lost acknowledgement. Server histories stay independent. |
| E6 | Verified the read-only HTTPS WebDAV client introduced in build 32. A local [Nextcloud server](BUILD-35.md#nextcloud) passed a 5,000-entry listing, reserved characters, interrupted transfer recovery, password revocation and renewal, and seeking with both Mac players. |

## New in the app

The following inventory covers build 32.

### Connections, profiles and storage

| Item | Change |
| --- | --- |
| A2 | Added a frozen upgrade fixture with build 31 credentials, cached libraries, favourites, file choices and pending playback. Verified restoration and session-only connections. |
| B1 | Each connection, household profile and media item has a distinct identity. Two servers can both have episode 42 with separate posters, progress and audio preferences. |
| B2 | Migrated one saved login per type to multiple encrypted records. The migration copies and verifies before retiring the previous entry. Recovery tests interrupt each stage and simulate an unreadable copy. |
| B3 | Versioned the configuration import model. It reads legacy data, maps different local connection IDs, preserves favourites, handles conflicts and requires confirmation for ambiguous matches. Automatic iCloud transport remains open. |
| B4 | Isolated artwork, library data, loading, errors, in-flight requests, queued positions and reporting by connection. A slow server cannot stall a healthy one. A late response cannot restore a disconnected account. |
| B5 | Added individual add, rename, edit, refresh, sign-in renewal and removal actions in **Sources**. Removing a connection with pending progress warns about the unsent positions. |
| B6 | Added a multi-server playback and restart harness. It tests two Jellyfin libraries, two live providers and a separate Emby fixture with colliding IDs, delayed responses, revocation and removal. |
| P9 | Added local household profiles with separate saved connections, queues, preferences, hidden titles and recent history. Optional 4–8 digit PINs have a one-minute delay after five failed attempts. Separate server histories still require separate server accounts. |

See [storage tests](../Tests/MediaCoreTests/StorageTests.swift), [configuration tests](../Tests/MediaCoreTests/ConfigurationTests.swift) and the [connection harness](../scripts/check-connections.swift).

### Media servers and unified browsing

| Item | Change |
| --- | --- |
| C1 | Introduced shared authentication, catalogue, playback, collection and progress interfaces. Adapted Jellyfin and the live catalogue path. |
| C2 | Added experimental Emby manual sign-in and Emby Connect pairing by code, including server selection on TV, HTTPS checks, server identity verification and session renewal. A dedicated fixture exercised sign-in, episode resume in AVPlayer, one acknowledged stop, favourites and removal. Real Emby accounts still need acceptance testing. |
| D1 | Showed cached data while each source refreshes. Incomplete pages, duplicates and cancellations preserve a valid index. A successful empty response clears it. Rejected access hides that library. |
| D2 | Separated titles, versions and playable files. Matching uses provider IDs, content type and unambiguous episode coordinates. Manual corrections take precedence. A shared name alone cannot combine titles. |
| D3 | Combined Home, watchlist, Continue Watching and search across authorised media-server connections. Added source filters and source, file, language and version information in details. Local files have a separate browser. |
| D4 | Preserved confirmed version choices. Alternative files with different timelines require a position decision. Playback reports stay with the selected connection. |
| D5 | Added response-order regression tests and a repeatable benchmark for 30,000 films. Median time from indexing to the first actionable result rose from 303.96 to 323.67 ms. Peak memory rose from 168.67 to 169.00 MiB. |

See [title matching](../Sources/MediaCore/TitleMatches.swift), [Emby tests](../Tests/MediaCoreTests/EmbyTests.swift), [matching and ordering tests](../Tests/MediaCoreTests/MatchTests.swift) and [benchmark details](BUILD-32.md#catalogue-benchmark).

### Local media, downloads and links

| Item | Change |
| --- | --- |
| E2 | Added a common read-only interface for local and HTTP files. It supports listing, metadata, bounded reads, forward and backward seeking, cancellation and resumption. Tests include a sparse 6 GiB file and HTTP servers that ignore or mishandle byte ranges. |
| E3 | Added a scanner for films, series, seasons, specials, local posters, NFO metadata and subtitle sidecars. A rebuild preserves matched favourites, title corrections and progress after renames and moves. |
| G3 | Added **Download Original** for permitted Jellyfin files on Mac, iPhone and iPad. The foreground transfer supports available-space checks, progress, pause, resume, cancellation, integrity verification and deletion. **Files → Downloads** plays completed copies and queues offline progress. Embedded tracks travel with the original. The index is encrypted. Video files use private app storage and are excluded from backup. |
| H2 | Distinguished direct STRM playback from STRMLNK external handoffs. Added destination review, file validation, changed-link checks and loop rejection. An external handoff alone leaves progress unchanged. |
| H5 | Added local links to open, play, save or download a scoped title. Links cannot unlock or switch a profile. Added a revocable, read-only **Get Current Kater Title** Shortcuts action on Mac, iPhone and iPad. Shortcuts discovery and external handoff still need signed-installation checks. |

See the [Files guide](GUIDE.md#files-and-downloads), [file tests](../Tests/MediaCoreTests/FileSourceTests.swift) and [links and Shortcuts reference](LINKS.md).

### Playback, subtitles and discovery

| Item | Change |
| --- | --- |
| F5, P7 | Added independent opt-ins for IntroDB.app and TheIntroDB.org when server markers and chapters are missing. Eligibility checks cover episode identity, version, runtime and time ranges. Community suggestions always require a tap. Existing local skipping works without either service. |
| P2 | Added independent audio timing on the mpv path, with per-file retention and separate per-track subtitle timing. Added seek, toggle and reopen tests. |
| P4 | Added **Align to reference track** for text subtitles. It compares dialogue, declines uncertain matches and provides a reset. |
| P5 | Added a forced-only subtitle rule based on the selected audio language. Explicit choices remain available. |
| P6 | Saved playback speed per series. Reopening one series restores its speed without changing other series. |
| P11 | Added smart collections, ordered manual lists and suggested franchise groups. Temporary library gaps preserve the stored order. |
| P12 | Separated server-provided trailers, deleted scenes, behind-the-scenes material and other extras. Bonus videos have their own playback identity. |
| P14 | Added **Surprise Me** with runtime, genre and unwatched filters, another pick and an empty-result explanation. |
| P15 | Added profile-specific recently watched history separate from unfinished titles. |
| P16 | Added opt-in local alerts for new episodes of followed series and duplicate suppression during rescans. Notification delivery still needs platform checks. |
| P19 | Added configurable Mac shortcuts, shortcut collision handling, scroll-wheel seeking, side-button support, always-on-top playback with window-level restoration and file drops. Mouse hardware remains a manual check. |

See [episode settings](GUIDE.md#episode-playback), [player tests](../scripts/check-viewing.swift) and [marker rules](../Sources/MediaCore/CommunityMarkers.swift).

### Live TV and conversion decisions

| Item | Change |
| --- | --- |
| L1 | Added **Last Channel** for the last two successful tunes. Rapid requests respect the single-stream provider limit. |
| L2 | Added an in-player guide with current and next programmes, favourites, search and channel switching. |
| L3 | Added restart and catch-up for supported M3U default and append templates using XMLTV history. Expired, unsupported and cross-origin replay links are excluded. Xtream archives remain outside this implementation. |
| L4 | Added opt-in programme and favourite-event reminders, schedule changes, cancellation and generic notifications that avoid scores. |
| L5 | Added two-channel multiview for compatible HLS stations on one Xtream account. A spare reported slot, decoder support, HD limits and thermal state are checked. Only one tile has audio. Closing a tile releases its player. The Mac fixture verified denial of a second stream on a one-slot account, switching audio and full teardown. |
| L6 | Extended cross-source search to include movies, episodes, channels and upcoming broadcasts with source labels and direct actions. |
| L7 | Added conversion explanations and switches to compatible audio or equivalent direct-play versions. A switch retains position and respects the configured conversion policy. |
| L8 | Opened Live TV on channels, added persistent group navigation and separated provider headings from playable rows. |
| L9 | Added structured provider groups, local edits, optional quality consolidation and ranked live search. |

See [multiview checks](../scripts/check-multiview.py), [live recovery checks](../scripts/check-live.swift) and [playback policy tests](../Tests/MediaCoreTests/NativePlaybackTests.swift).

### Planning and release preparation

| Item | Change |
| --- | --- |
| G5 | Reviewed API access, platform coverage and remaining gates for Box, pCloud, MEGA, Yandex Disk, Aliyun Drive, Baidu NetDisk, 115 Drive, 123 Drive and GuangYaPan. [Cloud review](CLOUD.md) records the findings. These providers have no working connectors in this build. |
| I1 | Defined [candidate scope](CANDIDATE.md) by source and platform, compared Infuse features and release notes and separated unresolved service checks. |

Updated the README, setup guide, version number, Mac bookmark entitlement, URL registration, privacy disclosures, disk-space access declaration and archive verification script. The archive verifier checks for fixture addresses and credential loaders in the executable, disallowed playlist and key files, and the Kater link scheme. Five altered archive copies failed inspection as intended. Added reproducible test and benchmark scripts. No Git push, signing, TestFlight upload or store submission was performed.

## Implemented in part and still open

| Item | Available now | Evidence still required |
| --- | --- | --- |
| A3, I2 | Mac playback, recovery and migration. [Build 37](BUILD-37.md#simulator-upgrade-and-playback) passed the iPhone upgrade, handoffs from iPhone to Apple TV and Apple TV to iPad, and ten changes on both phone and TV simulators. | Hardware latency, controls, sustained playback and the full source matrix on a signed candidate |
| A4, I3, I4 | Local hybrid archive tooling, native library checks and updated privacy/packaging checks | Distribution rights, complete notices, privacy and service review, signed clean-checkout builds and device acceptance |
| C4 | Local Jellyfin integration and isolated Emby, Connect and Plex tests | Authorised Emby and Plex server runs, versions, profiles and full service matrix |
| E1 | System picker and stored access on Mac, iPhone and iPad. Mac bookmark reopening passed. | Removable drives, revoked access, iCloud file providers and Apple TV availability |
| E5 | Guest and signed SMB, disk share enumeration, Bonjour discovery UI, range reads and reconnection after a server restart | LAN discovery and a sleeping NAS |
| F1, F2 | Versioned source mapping, conflict handling, local profile state and stable file matching | iCloud transport, account changes, deletion propagation and multi-device remapping |
| G4 | A downloaded episode resumed at 18:42 with its provider disabled and sent one stop to its owner on reconnect. Renewing a login preserved downloads. Removing it cleared its folder and preserved the other account’s complete and partial copies. | Airplane Mode, physical storage pressure and interruption on a device |
| H6 | Connection-aware CarPlay data paths and simulator test hooks | Entitlement, full source matrix, audio interruptions and in-vehicle checks |
| P1 | **Dialogue** and **Night** filters on mpv. The player kept running while switching presets. A [frequency response test](../scripts/check-sound.py) measured the expected speech-band and bass changes. | Listening comparisons, AVPlayer coverage and external routes |
| P17 | iPhone and iPad edge double-tap seeking, brightness and volume controls, hold for 2× and a control lock | Gesture, accessibility, travel and device tests |
| P18 | Apple TV jog-wheel processing, quick subtitle toggle, chapter access, Last Channel and profile selection | Physical Siri Remote behaviour, focus and Back navigation |

Other open entries cover second-person testing and release (A5, I5–I6), cloud-drive authentication and connectors (G1–G2), additional network protocols (H1), AirPlay/Picture in Picture certification, Cast and Top Shelf (H3, P10), AirDrop and Wi-Fi transfers (H4), and hardware frame-rate and dynamic-range matching (P8).

## Verification snapshot

The following measurements are from build 32. For later results, see [build 33](BUILD-33.md), [build 34](BUILD-34.md), [build 35](BUILD-35.md), [build 36](BUILD-36.md) and [build 37](BUILD-37.md).

- **Unsigned hybrid archives passed** for iOS and tvOS on arm64 and macOS on Intel and Apple silicon. The 15 December archive set `20261215T120933Z` passed a separate verification run. All 12 entries in the staged player source checksum manifest matched. Distribution approval is pending.
- The 15 December fixture run discovered 136 core tests. **135 ran and passed**. One HTTP range test was skipped because it needs its own server. It passed in the separate six-test file run. Both mpv tests passed, giving **138 distinct passing tests across the runs**.
- Mac checks measured 880 Hz and 440 Hz audio after track changes, recovered a revoked session across processes, preserved queued positions and restored a file bookmark. The guide handled 10,000 stations and 240,000 programmes.
- A 30-minute synthetic audio/video alignment test measured a peak offset of 0.02 ms across 30 flash and tone pairs. It detected no timing change from the input at the reported precision.
- The Mac live test timed out once on its final HD stream. The isolated HD test and full sequential retry passed. Ten warm switches kept the provider at a peak of one active stream.
- The interim Apple TV Simulator saved 18:42 and the iPhone Simulator resumed at the same position with the expected tracks. The iPhone then reported offline during a live switch. This remains a separate unresolved result. Both iOS and tvOS source checks passed.
- [Build evidence and reproduction commands](BUILD-32.md) record limitations and performance. The [roadmap](../ROADMAP.md) remains the live checklist.
