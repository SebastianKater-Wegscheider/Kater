# Kater · One library across sources

**First priority.** Reproduce the current storage format with synthetic data (A2). Then run two Jellyfin connections with identical media IDs at the same time (B1–B6). Hardware testing and playback licence review can proceed in parallel.

**Final acceptance scenario.** Connect two Jellyfin servers, Emby, Plex, an SMB share on a NAS, Nextcloud over WebDAV and two IPTV providers simultaneously. A film with multiple versions appears once. Start on iPhone, pause at 18:42 and continue on Apple TV. If one server fails, every other source remains usable. A favourite live channel stays directly accessible on Mac.

The plan covers the [private alpha](ALPHA.md), release and additional integrations. It compares **sources and services** with [Infuse](https://firecore.com/infuse). The [playback checks](docs/PLAYBACK.md) and [player research](docs/PLAYER-RESEARCH.md) cover formats and decoders separately. Kater remains free and open source without a mandatory Kater account. YouTube is outside the current scope.

## Implementation order

| Stage | Outcome | Prerequisites |
| --- | --- | --- |
| [A · Baseline](#a-baseline) | Comparable tests, private alpha and a verified distribution path | Current build |
| [B · Multiple connections](#b-multiple-connections) | Independent connections to two servers of the same type | A1–A2 |
| [C · Media servers](#c-media-servers) | Equivalent core tasks on Jellyfin, Emby and Plex | B and device acceptance as in A3 |
| [D · Unified library](#d-unified-library) | Common search, favourites, versions and resume | B and initial comparison in C |
| [E · Files and NAS](#e-files-and-nas) | A complete library without a media server | B and D for merging |
| [F · Sync and services](#f-sync-and-services) | Device setup, history, subtitles and metadata | B for settings, D–E for titles |
| [G · Cloud and offline access](#g-cloud-and-offline-access) | Cloud files and downloads for travel | E and F for device pairing |
| [H · Additional integrations](#h-additional-integrations) | More protocols, devices and external apps | B, D or E depending on the feature |
| [I · Release](#i-release) | Reproducible build, field test, TestFlight and App Store | A and every feature included in the build |

Work in order. When hardware or provider access is unavailable, document the blocked test and reason, then continue with the next independent task. Each completed item needs evidence alongside it, such as a revision and test name or an anonymised device report. The first store release can enter stage I after D. Repeat stage I for later releases. Full integration acceptance includes E–H.

## A Baseline

14 December 2026 · Local build 29. [Kater](README.md) supports one Jellyfin account, one M3U playlist and one Xtream connection with XMLTV. Both AVPlayer and mpv are integrated. Configuration import has [local tests](Tests/MediaCoreTests/ConfigurationTests.swift). iCloud transport and acceptance on physical Apple TV hardware remain open.

- [x] **A1** Verify the local baseline. On 14 December 2026, 79 tests passed on Mac with build 27 (working tree based on `dc17aca`) using `scripts/test.sh`. Of eight skipped tests, `pacedTransportBytes` subsequently passed with both HD fixtures (`regular` and `unmarked`). Seven tests with `PLAYER_FIXTURES=1` still require local test servers as described in the [test procedure](#test-procedure).
- [ ] **A2** Create synthetic fixtures in the existing storage format. Include a Jellyfin account with a pending stop at 18:42, a language choice and selected version, plus M3U and Xtream connections with favourites. Include a separate temporary connection case. Use a dedicated test Keychain service. Verify successful restoration before each storage change.
- [ ] **A3** Repeat the [alpha checks](ALPHA.md#5-decide-when-to-call-it-alpha) on the current build with MP4, multilingual MKV, HLS and continuous MPEG-TS. Record device changes, audio, subtitles, remote controls and outages in the [field test](docs/FIELD-TEST.md).
- [ ] **A4** Review the libraries actually included before distribution. The [package manifest](https://github.com/LePips/MPVUI/blob/0.11.0/Package.swift) for [MPVUI 0.11.0](Package.swift) links `Libmpv-GPL`. Assess licensing, redistribution, source access, signing and store terms together. If approval remains open, test an alternative or a build without mpv and list lost formats. A settings switch leaves linked libraries unchanged. The [MPL 2.0](NOTICE.md) covers Kater’s own code. The [licence review](docs/PLAYER-LICENSES.md) covers player components. Both the [AVPlayer variant](docs/TESTFLIGHT.md) and the three unsigned [hybrid archives](docs/LGPL-BUILD.md) passed local checks. Distribution evidence and signed hardware tests are pending.
- [ ] **A5** Provide a second tester with the verified alpha build, instructions and known limits. Check installation, first connection and issue reporting without assistance.

**Acceptance.** The previous data set is reproducible. Records distinguish completed device, player and distribution checks from outstanding checks. Stage B can begin after A2 while A3–A5 continue.

## B Multiple connections

The `Source` type currently determines the storage slot. The existing `Account.id` is the starting point for a local connection ID. A connection identifies a particular login, share or playlist. A profile identifies the visible library and viewing history.

- [ ] **B1** Separate source type, connection, profile and media ID in [Media.swift](Sources/MediaCore/Media.swift). Two test servers should both return episode `42` with different posters and positions. Repeat with two identically named channels sharing an XMLTV ID. Always combine media ID, connection and profile for history.
- [ ] **B2** Extend [Vault](Sources/MediaCore/Vault.swift) to multiple records per type. Migrate the A2 data with its UUID and keys. Write, read back and compare the new records before completing migration. Test interruptions before and after each step, a second launch and recovery to the last readable state. Signed-out accounts must stay signed out after relaunch.
- [ ] **B3** Version the [configuration import](Sources/MediaCore/ConfigurationSnapshot.swift). Read legacy data, import several connections of one type and map local IDs on the target device. Require confirmation for ambiguous matches. Exclude temporary connections, session tokens and protected IPTV URLs.
- [ ] **B4** In [Library](Sources/MediaPlayer/Library.swift), scope accounts, catalogues, images, loading state, errors, active requests and [pending progress reports](Sources/MediaCore/ProgressJournal.swift) to each connection and profile. Ignore late responses after sign-out. Preserve pending positions when the same user signs in again.
- [ ] **B5** Provide separate actions in [Sources](Sources/MediaPlayer/SourcesView.swift) for adding, naming, editing, reauthenticating and removing a connection. Warn about unsent positions before removal. Delete only the affected keys, data, images and favourites. Keep initial setup short for a single source.
- [ ] **B6** Test search, Home, playback, channel lists and guide with two Jellyfin and two IPTV connections. Play from A while B loads slowly. Remove A, relaunch Kater and compare B with the fixtures. Close the previous connection before changing channels.

**Acceptance.** Episode `42` is at 18:42 on A and 06:10 on B. The position, poster and audio track remain correct after a restart, profile switch, disconnection and sign-in. Stopping on A produces one effective update on A and none on B. Channels with identical names retain separate schedules and favourites.

## C Media servers

- [ ] **C1** Extract small shared interfaces for authentication, catalogue, playback and progress from Jellyfin. Decouple `Shelf` from `Jellyfin.Collection` and `ProgressServer` from `Jellyfin.Event`. Live TV and files should only implement capabilities they support. Run Jellyfin through the shared tests first.
- [ ] **C2** Connect [Emby](https://dev.emby.media/doc/restapi/index.html) by manual server address first. Play an episode from sign-in through an acknowledged stop. Add [Emby Connect](https://dev.emby.media/doc/restapi/Emby-Connect.html), server selection and TV sign-in next. Use dedicated Emby response fixtures.
- [ ] **C3** Integrate [Plex Media Server](https://developer.plex.tv/pms/) with account sign-in, TV code, server selection, shared libraries and profile switching. Test local and remote access separately. For missing permissions, identify the connection and the next step.
- [ ] **C4** Run the matrix below on every server. Document differences by service and server version. Hide or explain unavailable actions. Check official API terms and required approvals before distribution.

| Test per server | Expected result |
| --- | --- |
| Sign in, restart, change profile, revoke session | Only authorised libraries and matching history appear. Other sources remain accessible. |
| Film, series, season, special, collection, playlist | Order, posters, descriptions and search match the server. Large lists load in pages. |
| Two versions, multiple audio tracks and subtitles | Version selection works. Language and role survive track renumbering. Original playback takes priority within the transcoding policy. |
| Start, pause, seek back, stop, lose network | The second device shows the acknowledged position. Conflicts can be resolved explicitly. Watched status, favourites and ratings reach the correct profile. |
| Local access, remote access, server offline | Direct access and the cached catalogue work as availability permits. Other sources remain usable during outages. |

**Acceptance.** Jellyfin, Emby and Plex each have a reproducible fixture test and a completed run against an authorised server. Resume works in both directions between iPhone and Apple TV.

## D Unified library

- [ ] **D1** Support direct access and local indexing per connection. Show valid data immediately and apply changes in the background. Hide affected content immediately after access is revoked. Remove index entries only after a complete sync or confirmed deletion. Distinguish cancellation from an empty response.
- [ ] **D2** Model the title, version and playable file separately. Merge only with a reliable shared identifier, matching media type and an unambiguous episode for series. A title, year or duration alone is insufficient. Support manual separation and reassignment.
- [ ] **D3** Provide a single search, watchlist and Continue Watching row across authorised connections. Allow filtering by source. Show the source, cut, resolution, language and availability on the details page before playback. Keep duplicate channels individually selectable.
- [ ] **D4** Prefer the last confirmed version. If offline, show available alternatives. When timelines may differ, offer a choice between starting over and carrying the position across. Send progress and ratings only to the selected connection and active profile.
- [ ] **D5** Test search, Home, next episode and manual corrections with different server response orders. For a large catalogue, compare load time, memory use and time to the first actionable result against A.

**Acceptance.** A film on three servers has one detail page listing all three sources. The theatrical and director’s cuts remain distinguishable. A remake with the same name appears separately. Switching sources during an outage preserves the unavailable server’s history.

## E Files and NAS

- [ ] **E1** Open files, folders, external drives and [iCloud Drive](https://support.firecore.com/hc/en-us/articles/33226933888151-Streaming-from-iCloud-Drive) through the system picker on Mac, iPhone and iPad. Handle access after relaunch, revoked permissions and disconnected drives. Check separately which files another device can make available to Apple TV.
- [ ] **E2** Create a common file interface for directories, metadata, reads from byte offsets, cancellation and resumption. Begin with local files and HTTP/HTTPS. Test forward and backward seeking with and without range requests. Stream large files without loading them entirely into memory.
- [ ] **E3** Build a scanner and local index for films, series, seasons, specials, external subtitles, local posters and NFO files. Test renaming, moving, deletion, interrupted scans and rebuilding. Preserve corrections, favourites and progress across a rebuild.
- [ ] **E4** Add optional identification through [TMDB](https://developer.themoviedb.org/docs). Respect server metadata and manual matches. Support language selection, alternative matches, exclusion of private folders and offline operation. Transmit only necessary search data.
- [ ] **E5** Add SMB 2/3 for NAS, Mac and PC. Discover shares or enter them manually, test guest and authenticated reads, and reconnect after sleep.
- [ ] **E6** Test WebDAV over HTTPS on a Nextcloud instance. Cover special characters, large directories, expired access and interrupted transfers.
- [ ] **E7** Add NFS. Verify read-only access, missing permissions and a disappearing share. Reuse the same test folder and search and playback tests across SMB, WebDAV and NFS.

**Acceptance.** After a scan, a fresh installation with only a NAS share displays posters, seasons and subtitles. A rescan finds a new episode. Disconnecting the NAS preserves the catalogue. Playback resumes at the same position after reconnection.

## F Sync and services

| Data | Authority | Conflict handling |
| --- | --- | --- |
| Server media | Server and active profile | Retain pending local changes and offer both positions. A backward seek is valid. |
| Files and shares | Local history per profile and version | Offer optional iCloud sync. Keep different cuts separate. |
| Sources, favourites and display options | Explicit user choices | Distinguish the initial import from later updates. Deleted entries must stay deleted. |
| Credentials and device options | Keychain or local device | Require authentication on a new device or provide a separately verified protected transfer. |

- [ ] **F1** Make iCloud sync opt-in. First transfer source mappings, favourites and settings from B3 to a fresh device. Then test changes, deletions, duplicate deliveries, offline periods, sign-out and iCloud account changes across two devices.
- [ ] **F2** Sync local watchlists, collections, matches and file playback positions. Recognise a film from the same share on devices with different local connection IDs. Allow remapping of unavailable paths.
- [ ] **F3** Add optional [Trakt](https://support.firecore.com/hc/en-us/articles/4405098078743-Trakt-Sync) support for history, progress and ratings per profile. Prevent duplicate reports on retries. Each media server remains authoritative for its own content. Support unlinking and cancellation of pending transfers.
- [ ] **F4** Integrate OpenSubtitles with language selection, version-specific results, preview, timing offsets and removal. Keep embedded and local subtitles available independently.
- [ ] **F5** Query IntroDB.app and TheIntroDB.org only when suitable server markers are missing. Reject implausible time ranges. Provide independent intro and credits preferences.
- [ ] **F6** Display additional ratings such as IMDb and Rotten Tomatoes only from permitted sources. Include the source and scale. Retain the library rating when external access is unavailable.

**Acceptance.** Library and playback work without an additional account. With sync enabled, a favourite appears on the second device and remains deleted after an offline period following removal. Playback can start even when every optional service is down.

## G Cloud and offline access

- [ ] **G1** Model cloud access through the file interface from E2. Verify system browser authentication, minimum permissions, folder access, token refresh and revocation. Set up Apple TV access through a second device and open the selected folder.
- [ ] **G2** Implement Google Drive first, then OneDrive and Dropbox individually. For each provider, page through a large folder, search for a file, play it, seek far ahead and sign in again after access expires.
- [ ] **G3** Support authorised downloads on iPhone, iPad and Mac with space checks, progress, pause, resume, cancellation, integrity checks and deletion. Retain audio and subtitle choices. Manage downloads separately from temporary streaming buffers.
- [ ] **G4** Play an episode to 18:42 in Airplane Mode. Close the app, resume offline and later sync to the correct account. Test low storage, source removal and profile changes.
- [ ] **G5** Evaluate additional cloud providers individually. Start with Box, pCloud and MEGA, followed by Yandex Disk, Aliyun Drive, Baidu NetDisk, 115 Drive, 123 Drive and GuangYaPan. Record API access, terms, platforms and results for each. Flag missing access explicitly.

**Acceptance.** Each supported provider passes G2. An interrupted download can resume or be removed cleanly. If positions conflict after reconnection, both remain available for selection.

## H Additional integrations

- [ ] **H1** Add SFTP and UPnP/DLNA, then FTPS, FTPES and FTP. Document browsing, indexing, playback and download capabilities for each protocol. Label insecure connections clearly. Reuse the test folder from E.
- [ ] **H2** Distinguish direct STRM media links from [STRMLNK](https://support.firecore.com/hc/en-us/articles/31568155261207-STRMLNK-Files) handoffs to external apps. Show the destination, validate link types and handle loops and broken links. Record only confirmed progress after external playback.
- [ ] **H3** Test existing AirPlay and Picture in Picture support per player, subtitle type and source. Add Google Cast. Disconnect and resume locally. Provide direct episode access through Apple TV Top Shelf. Hide private titles for locked profiles.
- [ ] **H4** Offer AirDrop import and time-limited transfers over Wi-Fi with explicit approval and cancellation. Test incomplete files and duplicate names.
- [ ] **H5** Define app links to open, play, save and download titles. Document an [external interface modelled on Infuse](https://support.firecore.com/hc/en-us/articles/215090997-API-for-Third-Party-Apps-Services). Local access to Now Playing must be opt-in, read-only and revocable. Keep history and playback private without permission.
- [ ] **H6** Repeat the [CarPlay checks](ALPHA.md#4-carplay-in-parallel) for every eligible source. Test menus, audio, interruptions and changes in video availability. Report simulator results, entitlements and in-vehicle testing separately.

**Acceptance.** Another app can open a specific authorised title. Returning to local playback preserves the position. Denied permissions, unknown receivers and unavailable output devices leave normal playback unaffected.

## I Release

- [ ] **I1** Define the release candidate’s scope. Document sign-in, search, playback, progress, offline operation and known limitations by service and platform. Compare the [feature list](https://firecore.com/infuse) and [release notes](https://firecore.com/releases). Keep a separate task for each remaining service.
- [ ] **I2** Run the [test procedure](#test-procedure) on a fresh install and an update from the last distributed build. For full integration acceptance, repeat the opening scenario with all eight connections. Also test a single film source and a single IPTV source in isolation.
- [ ] **I3** Check the A4 player licence evidence, third-party notices, API rights, privacy declarations, credentials, permissions and actual network requests in the release build. Exclude real source addresses, accounts, private media and keys from the repository, reports and store images.
- [ ] **I4** Build and sign all three targets from a fresh checkout. Provide the open-source licence, reproducible instructions, known limitations and a tested recovery process for both the app and stored data. Identify the exact revision and build.
- [ ] **I5** Test the candidate with a second person through TestFlight. Reproduce issues using a sanitised report, fix them and repeat the affected checks. Provide a working, authorised test library and clear sign-in instructions for App Review.
- [ ] **I6** Once approved for release, submit the verified platforms. Record questions and corrections. After publication check store installation, update, sign-in and first playback. Tag the tested revision with release notes.

**Acceptance.** A tester without Xcode can install Kater from the store, connect a source, resume on another device and report a problem. Each outstanding integration has a clear list of remaining release requirements.

## Test procedure

**1. For every change**, extend the relevant tests and run the local suite from the repository root. Select full Xcode through `DEVELOPER_DIR` if needed.

```sh
scripts/test.sh
```

**2. For source or playback changes**, [set up the local test servers](docs/PLAYBACK.md#repeat-the-mac-experiment) first. For HD tests run `scripts/hd-fixtures.sh` before starting the local IPTV provider. Run the following commands in sequence while the test servers are idle. They change the state of the test account.

```sh
PLAYER_FIXTURES=1 scripts/test.sh
PLAYER_HD_FIXTURES=1 scripts/test.sh --filter pacedTransportBytes
scripts/check-tracks.sh
scripts/check-recovery.sh
scripts/check-starts.sh
python3 scripts/check-simulator.py phone --playback origin --settle 145
python3 scripts/check-simulator.py tv --playback resume
```

Repeat the [device handoff](docs/SIMULATORS.md#reproduce-the-handoff) in reverse and on iPad. For guide changes also run `scripts/check-scale.sh` and `python3 scripts/check-guide.py`. These checks cover the existing Jellyfin and IPTV paths. Add equivalent cases for each new provider.

**3. Before each release**, run the [hardware checks](docs/FIELD-TEST.md) on the actual candidate. Keep individual timings and the worst result alongside the median.

| Check | Alpha target for the candidate |
| --- | --- |
| First visible frame on a stable LAN | Median across five warm starts per device of at most 3 s for direct playback and 5 s for channel changes. Measure cold starts separately. |
| Device handoff | No more than 2 s of drift in either direction after an acknowledged pause at 18:42. Verify language and subtitles separately. |
| Live TV | Ten changes without overlapping streams, then 30 minutes without a crash or growing audio drift. Channels remain playable without guide data. |
| Controls | iPhone, Mac and Apple TV on hardware, iPad at two window sizes. Check remote, keyboard, touch, VoiceOver and large text. |
| Errors and privacy | No lost positions, writes to the wrong profile or exposed credentials. A provider outage leaves other sources usable. |

**Evidence per task.** Record the task ID, build and revision, device and OS, test or action, expected and observed results, and remaining discrepancies. Keep real credentials and raw logs outside the project.
