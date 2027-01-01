# Kater · Watch, Listen and Discover

## Work board

[Open the Kater board](https://github.com/users/SebastianKater-Wegscheider/projects/1) · [Open issues](https://github.com/SebastianKater-Wegscheider/Kater/issues) · [Milestones](https://github.com/SebastianKater-Wegscheider/Kater/milestones) · [Awaiting release](https://github.com/SebastianKater-Wegscheider/Kater/issues?q=is%3Aissue+is%3Aclosed+label%3Aawaiting-release)

| Backlog | Planned | In Progress | Testing | Done |
| --- | --- | --- | --- | --- |
| New requests and ideas | Scoped for a milestone | Design or implementation underway | Verifying the change | Completed or merged |

Use [issues](CONTRIBUTING.md#from-an-issue-to-a-pull-request) for individual tasks and acceptance criteria. The board tracks implementation. See [release notes](https://github.com/SebastianKater-Wegscheider/Kater/releases) and individual issue updates for availability.

- [0.1.0](https://github.com/SebastianKater-Wegscheider/Kater/milestone/1) includes [checking the shipped builds and publishing the matching sources and notes](https://github.com/SebastianKater-Wegscheider/Kater/issues/2).
- [0.1.2](https://github.com/SebastianKater-Wegscheider/Kater/milestone/3) covered audiobook series, progress and the sleep timer. The [Austrian store listing](https://apps.apple.com/at/app/kater/id6850197414) showed 0.1.2 on 31 December 2026. The listing gives no build number or source revision.
- [0.1.4](https://github.com/SebastianKater-Wegscheider/Kater/milestone/5) is the version for the next private [Kater Test](docs/KATER-TEST.md) installations. Test builds have their own identifier, storage and increasing build numbers.
- [0.2.0](https://github.com/SebastianKater-Wegscheider/Kater/milestone/2) is the product target for [Watch, Listen and Discover](https://github.com/SebastianKater-Wegscheider/Kater/issues/186). Distribution is a separate decision for each platform and capability.

## 0.1.4 · Launch and listening

Open [saved libraries and covers](https://github.com/SebastianKater-Wegscheider/Kater/issues/253) before refreshing the server. Measure the main thread separately from network time, including the compact interface. [Respect server music quality and optional personal limits](https://github.com/SebastianKater-Wegscheider/Kater/issues/261) and prepare the next track in order. In Kater Test, [wait for a requested recording](https://github.com/SebastianKater-Wegscheider/Kater/issues/255) or [start a configured stream](https://github.com/SebastianKater-Wegscheider/Kater/issues/256) without a write. [Keep discovery responsive](https://github.com/SebastianKater-Wegscheider/Kater/issues/258) with short-lived preparation. Measure time to first playback separately from title acquisition and indexing.

## 0.2.0 · Watch, Listen and Discover

A listener can begin with one music library. A household that also watches films and listens to books should be able to switch activities without losing its place. The three activities guide the design. Navigation follows the profile and device.

| Journey | Approach | What to check in Kater Test |
| --- | --- | --- |
| [Home](https://github.com/SebastianKater-Wegscheider/Kater/issues/188) | Start with unfinished items and recommendations drawn from this profile. Use widescreen previews for video, a large cover with remaining time for a book and a horizontal collection for recent music. | Read a long title with large text. Check that progress has space below the text and that a row with no items disappears. |
| [Library and Live TV](https://github.com/SebastianKater-Wegscheider/Kater/issues/196) | Offer new films, series and audiobooks at the same level with a route into each collection. Keep favourite channels close and remember guide position. | Return to a season or station after switching activities. Check that losing a source leaves the others usable. |
| [Music](https://github.com/SebastianKater-Wegscheider/Kater/issues/189) | Connect DroppedNeedle or Navidrome independently. Browse artists, albums and playlists. Keep versions distinct and choose a source for the same recording. | Repeat the [listening test](https://github.com/SebastianKater-Wegscheider/Kater/issues/200) with each provider and both together. Change Playing Next, switch to a book or video and resume the selected occurrence. |
| [Navigation](https://github.com/SebastianKater-Wegscheider/Kater/issues/195) | The mixed iPhone layout offers Home, Library, Live TV when configured and Music, plus a separate Search tab. Discovery lives in Search. A music-only profile has Home, Library and Search. | Choose a starting destination or reopen the last tab. Switch profiles and check that another person's paths and media stay private. Test the Mac Go menu and remote focus on Apple TV. |
| [Search and discovery](https://github.com/SebastianKater-Wegscheider/Kater/issues/198) | Group library matches in horizontal rows by media type. Leave empty groups out. Keep Saved for Later on the device. Offer a wider catalogue only through a deliberate action. | Search a name shared by a film, album and book. Return to the same query after playback. Check that saving locally leaves provider lists untouched. |
| [Requests](https://github.com/SebastianKater-Wegscheider/Kater/issues/201) | Show the selected service, account and edition before sending. Keep the service decision separate from current access in the playback library. | Cancel before sending. Check denial, repeated taps, a lost reply and delayed indexing. No request should start playback. |

### Optional services for requests

| Request | Service | When to offer Play |
| --- | --- | --- |
| One recording or album | [DroppedNeedle](https://github.com/SebastianKater-Wegscheider/Kater/issues/203) with a [separate catalogue session](https://github.com/SebastianKater-Wegscheider/Kater/issues/202) | The selected DroppedNeedle or Navidrome library resolves the requested version. |
| Film or selected seasons | [Seerr](https://github.com/SebastianKater-Wegscheider/Kater/issues/204) | Jellyfin grants access to the matching film or individual episode. Show partial seasons accurately. |
| Narrated edition | [ReadMeABook](https://github.com/SebastianKater-Wegscheider/Kater/issues/205) | Audiobookshelf resolves the recording. Ask before changing language, narrator or edition. |

A request account is optional. [Music catalogue access](docs/PERSONAL-MUSIC.md) uses separate device approval. [Seerr and ReadMeABook](docs/PERSONAL-SERVICES.md) each use a personal login paired with the corresponding playback library. A confirmed request can start work on the server immediately. These request paths are excluded from regular release builds.

The listening work also covers [offline music](https://github.com/SebastianKater-Wegscheider/Kater/issues/206) on eligible devices, [CarPlay audio](https://github.com/SebastianKater-Wegscheider/Kater/issues/207), [Siri and Shortcuts](https://github.com/SebastianKater-Wegscheider/Kater/issues/208) and [authorised lyrics](https://github.com/SebastianKater-Wegscheider/Kater/issues/209). See the [service decisions](docs/OPTIONAL-SERVICES.md) for the limits of each path and the [release checklist](docs/RELEASING.md) for distribution.

## Delivery and evidence

**Earlier baseline · 0.1.0 (44).** The first [Alpha 1](ALPHA.md) builds with AVPlayer, mpv and SMB reached TestFlight for iOS, tvOS and macOS. The [build 40 checklist](docs/PRIVATE-BETA.md) records an earlier AVPlayer trial.

The [GnuTLS 3.8.14 update](docs/PLAYBACK.md#gnutls-update-on-the-build-43-app-sources) passed all eight Mac playback comparisons. The next device checks must use the signed candidate with those libraries.

| Priority | What to finish | Evidence to move on |
| --- | --- | --- |
| Now · A4, I3 | Review remaining native dependencies, distribution rights, service terms and data flows. | Rebuilt and verified [hybrid libraries](docs/NATIVE-FROM-SOURCE.md), playback comparisons, notices, source package and decisions for the exact build. |
| Next · A3, P8, P10, I2, I4 | Sign the hybrid, verify the TV extension and repeat the [field test](docs/FIELD-TEST.md) with one library and one live source. | Installation, upgrade, recovery, visible 4K switching, audio, captions, resume and live results on the candidate. |
| First invitation · A5, I5 | One person installs through TestFlight, adds an authorised source and reports a problem unaided. | No unresolved crash, data exposure, playback regression or lost progress in the tested paths. |
| Wider testing | Repeat with Emby, Plex, file shares and offline access, then run all eight connections together. | Per-source and platform results before an App Store decision in I6. |

[Build 39](docs/BUILD-39.md) adds provider folders, editable groups, quality selection and search for large playlists. [Build 38](docs/BUILD-38.md) introduces the compact Live TV browser and saved navigation. [Build 37](docs/BUILD-37.md) covers playback recovery, route diagnostics, large files and upgrade checks. [Build 36](docs/BUILD-36.md) introduces SMB and NFS network folders. [Build 35](docs/BUILD-35.md) adds optional Trakt sharing and verifies Nextcloud playback. See [build 34](docs/BUILD-34.md) for OpenSubtitles, [build 33](docs/BUILD-33.md) for Plex, metadata and ratings and the [build 32 report](docs/ROADMAP-DELIVERY.md) for earlier work. Engineering checks use synthetic libraries, local servers and Simulator. External provider, physical device and distribution checks remain open.

**Final acceptance scenario.** Connect two Jellyfin servers, Emby, Plex, an SMB share on a NAS, Nextcloud over WebDAV and two IPTV providers simultaneously. A film with multiple versions appears once. Start on iPhone, pause at 18:42 and continue on Apple TV. If one server fails, every other source remains usable. A favourite live channel stays directly accessible on Mac.

The plan covers the [private alpha](ALPHA.md), release and additional integrations. It compares **sources and services** with [Infuse](https://firecore.com/infuse). The [playback checks](docs/PLAYBACK.md) and [player research](docs/PLAYER-RESEARCH.md) cover formats and decoders separately. Kater remains free and open source without a mandatory Kater account. YouTube is outside the current scope.

Two follow-up lists cover [player and library improvements](#player-and-library-improvements) and [live TV and discovery](#live-tv-and-discovery). They can ship incrementally alongside the source work.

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

Use the stages as dependencies for individual features. Work through the priorities above for Alpha 1. Record each result with the tested revision and a test name or anonymised device report. Keep hardware and provider checks open until verified. Repeat stage I for later releases.

## A Baseline

The [build 31 baseline](docs/PLAYBACK.md#build-31-viewing-controls) supported one connection per source type. Multiple Jellyfin, M3U and Xtream connections now coexist. Configuration import has [local tests](Tests/MediaCoreTests/ConfigurationTests.swift). iCloud transport and full hardware acceptance remain open.

- [x] **A1** Recheck the local baseline. On 20 December 2026, 234 of 252 tests ran in the main Mac pass. All 18 deferred cases passed in separate runs with isolated files, Plex, relay, live, Audiobookshelf and Jellyfin fixtures. See the [test procedure](#test-procedure).
- [x] **A2** On 14 December 2026, [restoreBuild31Storage and temporaryConnectionLeavesNoStorage](Tests/MediaCoreTests/StorageTests.swift) passed against the original build 31 Vault. A dedicated Keychain service restored the pending 18:42 stop, audio preference, file version and M3U and Xtream favourites twice. A temporary login left no persistent account or cache. Repeat with `PLAYER_STORAGE_FIXTURES=1 scripts/test.sh` before storage changes.
- [ ] **A3** Repeat the [alpha checks](ALPHA.md#5-decide-when-to-call-it-alpha) on the signed hybrid. Earlier [iPhone checks](docs/BUILD-35.md#physical-iphone-playback) and [simulator handoffs](docs/BUILD-37.md#simulator-upgrade-and-playback) provide comparisons. Include the build 43 Apple TV switch, HD seeks during an HDMI change, audible sync, captions, guide loss, 30 minutes of live TV and iPad delays.
- [ ] **A4** Verify the [source-built hybrid](docs/HYBRID-TESTFLIGHT.md) including its native binaries, licence and security updates, [MPL notice](NOTICE.md), source access and relinking materials. Review redistribution, codec rights and Apple terms against the signed build. Keep the [development package](Package.swift) and [AVPlayer CI archive](docs/TESTFLIGHT.md) separate from the distribution inputs.
- [ ] **A5** After A3, A4 and the candidate checks in I2–I4, give the first invited tester the verified build and [test instructions](ALPHA.md#scope-and-pacing). Observe first connection and issue reporting without assistance.

**Acceptance.** The previous data set is reproducible. Records distinguish completed device, player and distribution checks from outstanding checks. Stage B can begin after A2 while A3–A5 continue.

## B Multiple connections

A `Source` identifies the provider type. A `LibraryScope` combines the connection and profile. A connection identifies a particular login, share or playlist. A profile identifies the visible library and viewing history.

- [x] **B1** Separate source type, connection, profile and media ID in [Media.swift](Sources/MediaCore/Media.swift). Two test servers should both return episode `42` with different posters and positions. Repeat with two identically named channels sharing an XMLTV ID. Always combine media ID, connection and profile for history.
- [x] **B2** Extend [Vault](Sources/MediaCore/Vault.swift) to multiple records per type. Migrate the A2 data with its UUID and keys. Write, read back and compare the new records before completing migration. Test interruptions before and after each step, a second launch and recovery to the last readable state. Signed-out accounts must stay signed out after relaunch.
- [x] **B3** Version the [configuration import](Sources/MediaCore/ConfigurationSnapshot.swift). Read legacy data, import several connections of one type and map local IDs on the target device. Require confirmation for ambiguous matches. Exclude temporary connections, session tokens and protected IPTV URLs.
- [x] **B4** In [Library](Sources/MediaPlayer/Library.swift), scope accounts, catalogues, images, loading state, errors, active requests and [pending progress reports](Sources/MediaCore/ProgressJournal.swift) to each connection and profile. Ignore late responses after sign-out. Preserve pending positions when the same user signs in again.
- [x] **B5** Provide separate actions in [Sources](Sources/MediaPlayer/SourcesView.swift) for adding, naming, editing, reauthenticating and removing a connection. Warn about unsent positions before removal. Delete only the affected keys, data, images and favourites. Keep initial setup short for a single source.
- [x] **B6** Test search, Home, playback, channel lists and guide with two Jellyfin and two IPTV connections. Play from A while B loads slowly. Remove A, relaunch Kater and compare B with the fixtures. Close the previous connection before changing channels.

**Local checks on 14 December 2026.** [StorageTests](Tests/MediaCoreTests/StorageTests.swift) covers B1 in `scopedConnectionsSurviveRestart` and B2 in `migrationResumes` and `unreadableMigrationCopyRecovers`. Run with `PLAYER_STORAGE_FIXTURES=1 scripts/test.sh`. [ConfigurationTests](Tests/MediaCoreTests/ConfigurationTests.swift) covers B3 in `multiTransferRemapsLocalIDsAndReadsLegacyData` and `ambiguousMappingsRequireConfirmation`.

**B4–B6 local checks on 14 December 2026.** [check-connections.py](scripts/check-connections.py) ran the Mac player with two independent Jellyfin API fixtures and two M3U guides against the single-stream test provider. It checked Home, search, different posters and audio languages, tune order, delayed replies, removal, renaming and two restarts. A received one stop and B received none. [check-recovery.sh](scripts/check-recovery.sh) restored an interrupted pause after reauthentication against local Jellyfin. Interactive device checks remain in A3.

**Acceptance.** Episode `42` is at 18:42 on A and 06:10 on B. The position, poster and audio track remain correct after a restart, profile switch, disconnection and sign-in. Stopping on A produces one effective update on A and none on B. Channels with identical names retain separate schedules and favourites.

## C Media servers

- [x] **C1** Extract small shared interfaces for authentication, catalogue, playback and progress from Jellyfin. Decouple `Shelf` from `Jellyfin.Collection` and `ProgressServer` from `Jellyfin.Event`. Live TV and files should only implement capabilities they support. Run Jellyfin through the shared tests first.
  - On 14 December 2026, `PLAYER_FIXTURES=1 scripts/test.sh --filter jellyfinRoundTrip` passed authentication, catalogue, movie playback, track changes and server-side stop confirmation through the [shared interfaces](Sources/MediaCore/MediaServer.swift).
- [x] **C2** Connect [Emby](https://dev.emby.media/doc/restapi/index.html) by manual server address first. Play an episode from sign-in through an acknowledged stop. Add [Emby Connect](https://dev.emby.media/doc/restapi/Emby-Connect.html), server selection and TV sign-in next. Use dedicated Emby response fixtures. [EmbyFixture](scripts/check-connections.py) verified the manual connection, resume, playback and exactly one stop on Mac. [EmbyTests](Tests/MediaCoreTests/EmbyTests.swift) covers the optional code flow, HTTPS server selection and key renewal. Authorised server and real PIN checks remain in C4.
- [x] **C3** Integrate [Plex Media Server](https://developer.plex.tv/pms/) with account sign-in, TV code, server selection, shared libraries and profile switching. Test local and remote access separately. For missing permissions, identify the connection and the next step. [Build 33](docs/BUILD-33.md#plex) covers local and remote route selection, denial, profile switching and two loopback playback servers. Authorised Plex and remote network acceptance remain under C4.
- [ ] **C4** Run the matrix below on every server. Document differences by service and server version. Hide or explain unavailable actions. Check official API terms and required approvals before distribution. Local Jellyfin, [Emby](docs/BUILD-32.md) and [Plex fixtures](docs/BUILD-33.md#plex) passed their scoped checks. Live Emby and Plex acceptance remain open.

| Test per server | Expected result |
| --- | --- |
| Sign in, restart, change profile, revoke session | Only authorised libraries and matching history appear. Other sources remain accessible. |
| Film, series, season, special, collection, playlist | Order, posters, descriptions and search match the server. Large lists load in pages. |
| Two versions, multiple audio tracks and subtitles | Version selection works. Language and role survive track renumbering. Original playback takes priority within the transcoding policy. |
| Start, pause, seek back, stop, lose network | The second device shows the acknowledged position. Conflicts can be resolved explicitly. Watched status, favourites and ratings reach the correct profile. |
| Local access, remote access, server offline | Direct access and the cached catalogue work as availability permits. Other sources remain usable during outages. |

**Acceptance.** Jellyfin, Emby and Plex each have a reproducible fixture test and a completed run against an authorised server. Resume works in both directions between iPhone and Apple TV.

## D Unified library

- [x] **D1** Support direct access and local indexing per connection. Show valid data immediately and apply changes in the background. Hide affected content immediately after access is revoked. Remove index entries only after a complete sync or confirmed deletion. Distinguish cancellation from an empty response.
- [x] **D2** Model the title, version and playable file separately. Merge only with a reliable shared identifier, matching media type and an unambiguous episode for series. A title, year or duration alone is insufficient. Support manual separation and reassignment. [MatchTests](Tests/MediaCoreTests/MatchTests.swift) covers conflicting identifiers, manual grouping, remakes and ambiguous episodes in shuffled order.
- [x] **D3** Provide a single search, watchlist and Continue Watching row across authorised connections. Allow filtering by source. Show the source, cut, resolution, language and availability on the details page before playback. Keep duplicate channels individually selectable. [CheckConnections](scripts/check-connections.swift) verified source filtering, different positions and language tracks for the same ID, and independent schedules. [SourceChoices](Sources/MediaPlayer/CatalogueView.swift) lists the versions.
- [x] **D4** Prefer the last confirmed version. If offline, show available alternatives. When timelines may differ, offer a choice between starting over and carrying the position across. Send progress and ratings only to the selected connection and active profile. [FileChoices](Sources/MediaPlayer/CatalogueView.swift) checks playback availability separately for each copy and requests timeline confirmation. [The connection test](scripts/check-connections.py) verified one stop on A and none on B. No user ratings are submitted.
- [x] **D5** Test search, Home, next episode and manual corrections with different server response orders. For a large catalogue, compare load time, memory use and time to the first actionable result against A. [Ordering tests](Tests/MediaCoreTests/MatchTests.swift) and the [30,000-film benchmark](docs/BUILD-32.md#catalogue-benchmark) cover the shared library.

**D1 evidence, 14 December 2026.** [check-connections.py](scripts/check-connections.py) verified partial, cancelled, revoked and complete empty responses. [check-recovery.sh](scripts/check-recovery.sh) verified that the encrypted stop survives revocation while the affected library is hidden.

**Acceptance.** A film on three servers has one detail page listing all three sources. The theatrical and director’s cuts remain distinguishable. A remake with the same name appears separately. Switching sources during an outage preserves the unavailable server’s history.

## E Files and NAS

- [ ] **E1** Open files, folders, external drives and [iCloud Drive](https://support.firecore.com/hc/en-us/articles/33226933888151-Streaming-from-iCloud-Drive) through the system picker on Mac, iPhone and iPad. Handle access after relaunch, revoked permissions and disconnected drives. Check separately which files another device can make available to Apple TV. [Files](docs/GUIDE.md#files-and-downloads) supports picker and bookmark access. Reopening passed on Mac. External drives and provider revocation require further checks.
- [x] **E2** Create a common file interface for directories, metadata, reads from byte offsets, cancellation and resumption. Begin with local files and HTTP/HTTPS. Test forward and backward seeking with and without range requests. Stream large files without loading them entirely into memory. [check-files.py](scripts/check-files.py) exercised range, non-range and invalid responses, cancellation and resumption. [FileSourceTests](Tests/MediaCoreTests/FileSourceTests.swift) read a sparse file beyond 6 GB and rejected a symlink outside the root.
- [x] **E3** Build a scanner and local index for films, series, seasons, specials, external subtitles, local posters and NFO files. Test renaming, moving, deletion, interrupted scans and rebuilding. Preserve corrections, favourites and progress across a rebuild. [FileSourceTests](Tests/MediaCoreTests/FileSourceTests.swift) and [CheckConnections](scripts/check-connections.swift) verified rebuilds, a corrected title, a favourite and local resume at 18:42 after reopening the encrypted bookmark.
- [x] **E4** Add optional identification through [TMDB](https://developer.themoviedb.org/docs). Respect server metadata and manual matches. Support language selection, alternative matches, exclusion of private folders and offline operation. Transmit only necessary search data. [File identification](docs/GUIDE.md#optional-file-identification) is opt-in per folder on Mac, iPhone and iPad. [Fixture tests](Tests/MediaCoreTests/MetadataLookupTests.swift) cover manual review, private subfolders, credential removal, offline use and sidecar precedence. Live API approval remains under I3.
- [ ] **E5** Add SMB 2/3 for NAS, Mac and PC. Discover shares or enter them manually, test guest and authenticated reads, and reconnect after sleep. [Build 36](docs/BUILD-36.md) covers local guest and signed access, playback and server restart. LAN discovery and real sleep recovery remain open.
- [x] **E6** Test WebDAV over HTTPS on a Nextcloud instance. Cover special characters, large directories, expired access and interrupted transfers. [WebDAV](Sources/MediaCore/WebDAV.swift) and a temporary local stream endpoint are implemented. [Synthetic tests](Tests/MediaCoreTests/WebDAVTests.swift) cover names, 5,000 files, permission errors and seeking. [Nextcloud 35.0.4 on loopback](docs/BUILD-35.md#nextcloud) passed the listing, byte-exact transfer recovery, app password revocation and replacement, AVPlayer and mpv playback and seeking checks.
- [x] **E7** Add NFS. Verify read-only access, missing permissions and a disappearing share. Reuse the same test folder and search and playback tests across SMB, WebDAV and NFS. [Build 36](docs/BUILD-36.md) covers anonymous NFSv3, permission denial and server restart. [Build 37](docs/BUILD-37.md#local-results) passed the same search, subtitle and playback checks on all three protocols. Field acceptance remains separate.

**Acceptance.** After a scan, a fresh installation with only a NAS share displays posters, seasons and subtitles. A rescan finds a new episode. Disconnecting the NAS preserves the catalogue. Playback resumes at the same position after reconnection.

## F Sync and services

| Data | Authority | Conflict handling |
| --- | --- | --- |
| Server media | Server and active profile | Retain pending local changes and offer both positions. A backward seek is valid. |
| Files and shares | Local history per profile and version | Offer optional iCloud sync. Keep different cuts separate. |
| Sources, favourites and display options | Explicit user choices | Distinguish the initial import from later updates. Deleted entries must stay deleted. |
| Credentials and device options | Keychain or local device | Require authentication on a new device or provide a separately verified protected transfer. |

The [iCloud design walkthrough](design/ICLOUD-SYNC.md) covers [profile controls](https://github.com/SebastianKater-Wegscheider/Kater/issues/17), [second-device setup](https://github.com/SebastianKater-Wegscheider/Kater/issues/18), [preferences](https://github.com/SebastianKater-Wegscheider/Kater/issues/19) and [live favourites](https://github.com/SebastianKater-Wegscheider/Kater/issues/20) in F1, followed by [saved titles and corrections](https://github.com/SebastianKater-Wegscheider/Kater/issues/21) and [file progress](https://github.com/SebastianKater-Wegscheider/Kater/issues/22) in F2. These are proposals.

- [ ] **F1** Make iCloud sync opt-in. First transfer source mappings, favourites and settings from B3 to a fresh device. Then test changes, deletions, duplicate deliveries, offline periods, sign-out and iCloud account changes across two devices.
- [ ] **F2** Sync local watchlists, collections, matches and file playback positions. Recognise a film from the same share on devices with different local connection IDs. Allow remapping of unavailable paths.
- [x] **F3** Add optional [Trakt](https://support.firecore.com/hc/en-us/articles/4405098078743-Trakt-Sync) support for history, progress and ratings per profile. Prevent duplicate reports on retries. Each media server remains authoritative for its own content. Support unlinking and cancellation of pending transfers. [Build 35](docs/BUILD-35.md#trakt) covers device approval, profile storage, playback and rating transfers, cancellation and lost acknowledgements. Live account acceptance remains under I3.
- [ ] **F4** Restore online subtitle search only with a [registered Kater client](docs/LICENSE-REVIEW-40.md#services-and-content). [Build 34](docs/BUILD-34.md) exercised the earlier implementation. Build 40 preserves saved tracks, timing and removal alongside embedded and local subtitles. Verify the service under I3 before enabling it.
- [x] **F5** Query IntroDB.app and TheIntroDB.org only when suitable server markers are missing. Reject implausible time ranges. Provide independent intro and credits preferences. [Community markers](Sources/MediaCore/CommunityMarkers.swift) are off by default. [Tests](Tests/MediaCoreTests/MatchTests.swift) cover different episode IDs, invalid ranges, missing data and precedence.
- [x] **F6** Display additional ratings such as IMDb and Rotten Tomatoes only from permitted sources. Include the source and scale. Retain the library rating when external access is unavailable. [Source-labelled ratings](Sources/MediaCore/LibraryScore.swift) use local NFO records, provider-labelled Plex data or an explicit TMDB selection. Distribution rights remain under I3.

**Acceptance.** Library and playback work without an additional account. With sync enabled, a favourite appears on the second device and remains deleted after an offline period following removal. Playback can start even when every optional service is down.

## G Cloud and offline access

- [ ] **G1** Model cloud access through the file interface from E2. Verify system browser authentication, minimum permissions, folder access, token refresh and revocation. Set up Apple TV access through a second device and open the selected folder.
- [ ] **G2** Implement Google Drive first, then OneDrive and Dropbox individually. For each provider, page through a large folder, search for a file, play it, seek far ahead and sign in again after access expires.
- [x] **G3** Support authorised downloads on iPhone, iPad and Mac with space checks, progress, pause, resume, cancellation, integrity checks and deletion. Retain audio and subtitle choices. Manage downloads separately from temporary streaming buffers. [DownloadWriter tests](Tests/MediaCoreTests/FileSourceTests.swift) exercised interruption, corruption and insufficient space. [CheckConnections](scripts/check-connections.swift) verified denial, authenticated download, offline resume, embedded audio and deletion. Foreground transfers only, for the directly playable original on saved Jellyfin accounts.
- [ ] **G4** Play an episode to 18:42 in Airplane Mode. Close the app, resume offline and later sync to the correct account. Test low storage, source removal and profile changes. [The outage test](scripts/check-connections.swift) reopened the download at 18:42 offline and sent one stop on reconnect. Airplane Mode and storage pressure remain open.
- [x] **G5** Evaluate additional cloud providers individually. Start with Box, pCloud and MEGA, followed by Yandex Disk, Aliyun Drive, Baidu NetDisk, 115 Drive, 123 Drive and GuangYaPan. Record API access, terms, platforms and results for each. Flag missing access explicitly. [Cloud access review](docs/CLOUD.md) covers all nine providers, including unavailable agreements, credentials and platform tests. Each integration remains separately tracked in the candidate checklist.

**Acceptance.** Each supported provider passes G2. An interrupted download can resume or be removed cleanly. If positions conflict after reconnection, both remain available for selection.

## H Additional integrations

- [ ] **H1** Add SFTP and UPnP/DLNA, then FTPS, FTPES and FTP. Document browsing, indexing, playback and download capabilities for each protocol. Label insecure connections clearly. Reuse the test folder from E.
- [x] **H2** Distinguish direct STRM media links from [STRMLNK](https://support.firecore.com/hc/en-us/articles/31568155261207-STRMLNK-Files) handoffs to external apps. Show the destination, validate link types and handle loops and broken links. Record only confirmed progress after external playback. [Link handling](docs/LINKS.md#files-that-contain-links) requires confirmation. External handoff alone never updates history.
- [ ] **H3** Test existing AirPlay and Picture in Picture support per player, subtitle type and source. Disconnect and resume locally. Verify Top Shelf under P10. Evaluate Google Cast after the private alpha.
- [ ] **H4** Offer AirDrop import and time-limited transfers over Wi-Fi with explicit approval and cancellation. Test incomplete files and duplicate names.
- [x] **H5** Define app links to open, play, save and download titles. Document an [external interface modelled on Infuse](https://support.firecore.com/hc/en-us/articles/215090997-API-for-Third-Party-Apps-Services). Local access to Now Playing must be opt-in, read-only and revocable. Keep history and playback private without permission. [Local links and Shortcuts](docs/LINKS.md) document scope, confirmation, revocation and the signed-installation checks.
- [ ] **H6** Follow the [CarPlay plan](docs/CARPLAY.md) to verify the app icon and listening on a signed iPhone. Repeat the [CarPlay checks](ALPHA.md#4-carplay-in-parallel) for every eligible source. Test menus, audio, interruptions and changes in video availability. Report simulator results, entitlements and in-vehicle testing separately.

**Acceptance.** Another app can open a specific authorised title. Returning to local playback preserves the position. Denied permissions, unknown receivers and unavailable output devices leave normal playback unaffected.

## I Release

Follow the [Alpha 1 checklist](ALPHA.md#before-inviting-anyone) and the [hybrid archive procedure](docs/HYBRID-TESTFLIGHT.md). Record the results for each build. The eight-source scenario is a separate milestone for wider testing. I6 requires a public release decision.

- [x] **I1** Define the release candidate’s scope. Document sign-in, search, playback, progress, offline operation and known limitations by service and platform. Compare the [feature list](https://firecore.com/infuse) and [release notes](https://firecore.com/releases). Keep a separate task for each remaining service. [Candidate scope](docs/CANDIDATE.md) records the service matrix, platform limits, comparison and individual follow-up tasks.
- [ ] **I2** Test a fresh install and an in-place update with a disposable profile. Preserve sources, preferences, downloaded items and pending progress. Test the recovery path separately. For Alpha 1 run Jellyfin and live TV separately and together. Reserve the eight-connection scenario for wider integration testing.
- [ ] **I3** Check the A4 player licence evidence, third-party notices, API rights, privacy declarations, credentials, permissions and actual network requests in the release build. Exclude real source addresses, accounts, private media and keys from the repository, reports and store images. [Archive checks](scripts/testflight.py) now include the app link scheme and known fixture, playlist and secret-file markers. Signed network and API approval reviews remain open.
- [ ] **I4** Verify installation, update and recovery without losing stored data. The three signed TestFlight archives match [commit a7becee](https://github.com/SebastianKater-Wegscheider/Kater/tree/a7becee4ed26fd683215102ee8d74ca999742c3c). Build numbers, app and library symbols, checksums and source packages have been checked. Development installs on iPhone and Apple TV used build 43. The TV install omitted Top Shelf.
- [ ] **I5** Run the A5 session through TestFlight with one invited tester. Reproduce issues using a sanitised report, fix them and repeat the affected checks. Provide a working, authorised test library and clear sign-in instructions for App Review.
- [ ] **I6** Once approved for release, submit the verified platforms. Record questions and corrections. After publication check store installation, update, sign-in and first playback. Tag the tested revision with release notes.

**Acceptance.** A tester without Xcode can install Kater from the store, connect a source, resume on another device and report a problem. Each outstanding integration has a clear list of remaining release requirements.

## Player and library improvements

Build 31 adds [episode controls, a play queue and subtitle appearance](docs/GUIDE.md#episode-playback). The following items remain open. Track dependencies on existing roadmap tasks by their IDs.

### Playback and audio

- [ ] **P1** Offer dialogue enhancement and night mode where the output supports them. Compare dialogue and loud scenes across AVPlayer, mpv and external audio routes. mpv preset switching and [filter measurements](scripts/check-sound.py) passed. AVPlayer and listening comparisons remain open.
- [x] **P2** Add independent audio delay alongside the existing subtitle timing controls. Verify both offsets after seeking, switching tracks and returning to the same file.
- [ ] **P3** Keep automatic OpenSubtitles downloads disabled until [F4](#f-sync-and-services) is available. [Tests](Tests/MediaCoreTests/OpenSubtitleTests.swift) cover source languages, ambiguous releases, changed files, removal and cancellation with a simulated client. Verify real quotas and opt-in again before reintroduction.
- [x] **P4** Align subtitles automatically against a reference track. Decline uncertain matches and provide a reset to the original timing.
- [x] **P5** Add a forced-only subtitle rule based on the selected audio language. Preserve explicit subtitle choices when no matching forced track exists.
- [x] **P6** Remember playback speed per series alongside language preferences. Verify that a different series keeps its own defaults.
- [x] **P7** Add optional IntroDB lookups under [F5](#f-sync-and-services) after checking server markers and chapters. Verify the episode and cut, and retain playback without an external lookup. Only unambiguous single-source episodes with matching runtimes qualify. An exact edit cannot be inferred from duration, so community actions always require a tap.
- [ ] **P8** Verify frame-rate and dynamic-range matching with both players on Apple TV. Nine muted build 43 runs completed during the [4K switch investigation](docs/SIMULATORS.md#check-the-tvos-transition-from-avplayer-to-mpv). Repeat with sound, fractional rates, SDR, HDR, live sports, fast seeks and a return to the menu. Record the first visible frame separately from the playback clock.

**Playback checks on 14 December 2026.** [NativePlaybackTests](Tests/MediaCoreTests/NativePlaybackTests.swift) covers track choice, independent timing, series speed and confidence checks for reference dialogue. [check-viewing.py --lgpl](scripts/check-viewing.py) passed MP4 and MKV on Mac. Audio delay uses mpv for direct files. The MKV check restored +200 ms audio and −500 ms captions after seeking, toggling subtitles and reopening. Reference alignment needs two text tracks with enough shared dialogue.

### Library and discovery

- [x] **P9** Add household profiles with isolated history, queues, hidden titles and preferences, plus optional PINs. Check switching profiles while a library request is in flight. [CheckConnections](scripts/check-connections.swift) switched profiles during a delayed response, rejected an incorrect PIN and restored an isolated queue, hidden title and audio preference. Each profile adds its own sources. A shared server user still shares server-side history.
- [ ] **P10** Verify [Top Shelf](Sources/MediaPlayer/TVTopShelf.swift) with the signed app group on a shared Apple TV. [Tests](Tests/MediaCoreTests/HomeShelfTests.swift) cover consent, locked profiles and stale caches. Check removal after sign-out, then open the correct episode and version from the TV Home Screen.
- [x] **P11** Build smart collections and automatic franchise groups. Preserve manual groups and film order when the library refreshes. [localCollectionsSurviveGapsAndReordering](Tests/MediaCoreTests/MatchTests.swift) exercised rule updates, sequels and an ordered group across a missing item and a rebuild.
- [x] **P12** Present trailers, extras, deleted scenes and behind-the-scenes videos separately. Playing an extra must leave the feature’s position intact. [bonusFeaturesNeverReuseTheParent](Tests/MediaCoreTests/MatchTests.swift) rejected parent and duplicate IDs and checked independent timing. Only Jellyfin-hosted extras are supported.
- [x] **P13** Include IMDb, Rotten Tomatoes and TMDB ratings where permitted under [F6](#f-sync-and-services). Label each source and scale. [Rating tests](Tests/MediaCoreTests/MetadataLookupTests.swift) verify provenance, bounds, duplicate suppression, source scales and fallback. No standalone IMDb or Rotten Tomatoes service is queried.
- [x] **P14** Add **Surprise Me** with runtime, genre and unwatched filters. Allow a new pick and explain when the filters leave no results. [surpriseMeHonoursRuntimeGenreAndHistory](Tests/MediaCoreTests/NativePlaybackTests.swift) covers selection and exclusion. [SurpriseView](Sources/MediaPlayer/CatalogueView.swift) supports picking again and resetting empty filters.
- [x] **P15** Add per-profile viewing history with recently watched titles. Keep it separate from unfinished titles on Home. [CheckConnections](scripts/check-connections.swift) confirmed one recently watched title alongside two separate unfinished copies from different accounts.
- [x] **P16** Offer opt-in notifications for new episodes of followed shows. Suppress duplicate notifications after a library rescan. [followedShowsSurviveRemovalAndRescan](Tests/MediaCoreTests/MatchTests.swift) verified deduplication after removal, reordering and restart. Opt in on a saved show on Mac, iPhone or iPad. Detection runs on library refresh. OS delivery remains a manual check.

### Platform controls

- [ ] **P17 · iPhone and iPad** Add double-tap seeking at the screen edges, brightness and volume swipes, hold for 2× speed and a control lock. Preserve pinch to fit and accessible controls. Include [offline downloads](#g-cloud-and-offline-access) in travel tests. [Touch controls](Sources/MediaPlayer/MobilePlayer.swift) are implemented. Physical gesture, VoiceOver and travel checks remain open.
- [ ] **P18 · Apple TV** Support Siri Remote jog-wheel scrubbing, a single-action subtitle toggle, quick chapter selection, return to the last channel and profile switching. Test remote focus and Back during each action. [Remote controls](Sources/MediaPlayer/NowPlaying.swift) and wheel rotation tests are present. Siri Remote focus and Back checks remain open.
- [x] **P19 · Mac** Add configurable keyboard shortcuts, scroll-wheel seeking, mouse side buttons, always-on-top playback and drag-and-drop opening of local files. Reuse the [local file access rules](#e-files-and-nas). [Mac viewing check](scripts/check-viewing.swift) passed for key conflicts, resetting keys and restoring the previous window level. [Connection check](scripts/check-connections.swift) opened a bookmarked file after relaunch. Physical mouse buttons remain a manual check.

## Live TV and discovery

- [x] **L1** Switch immediately between the last two successfully tuned channels. Keep single-stream providers within their connection limit, including during rapid switches.
- [x] **L2** Add an in-player mini guide with current and upcoming programmes, favourites and channel switching while video continues.
- [x] **L3** Support provider catch-up TV and restart from programme start beyond the current live buffer. Show only available archive windows and handle expired programmes. [Replay tests](Tests/MediaCoreTests/MatchTests.swift) cover M3U default and append templates with XMLTV schedules. Cross-origin, expired and unsupported templates are excluded. Xtream replay is outside this implementation.
- [x] **L4** Add programme reminders and favourite sports events. Update or cancel reminders when the schedule changes and avoid revealing scores. [remindersRespectReschedulesRepeatsAndCancellations](Tests/MediaCoreTests/MatchTests.swift) checked delayed starts, repeats, guide outages and cancellations. Favourite an event including a sports broadcast on a saved source on Mac, iPhone or iPad. Alerts omit programme details and scores. Verify actual delivery with notification permission.
- [x] **L5** Add multiview with one selected audio source. Check provider concurrency and device decoding limits before opening another channel. Release each stream when its tile closes. [Multiview test](scripts/check-multiview.py) confirmed two active AVPlayer HLS channels, exclusive audio and teardown. One-slot accounts and third tiles generated no additional media requests. The initial scope is one Xtream account and up to two HD streams. Hardware capacity still needs device testing.
- [x] **L6** Extend existing search across all connected sources under [D](#d-unified-library). A single query should find movies, episodes, channels and upcoming broadcasts, with clear source labels and direct actions. [CheckConnections](scripts/check-connections.swift) queried two independent libraries and guides for the same term and found both episodes, both channel copies and upcoming programmes. Movie matching is covered by [discovery tests](Tests/MediaCoreTests/DiscoveryTests.swift).
- [x] **L7** Explain why a request would require server conversion. Offer compatible tracks or equivalent versions with a direct switch and retain the current playback position. Respect the configured conversion policy even when no alternative exists. [Playback details](Sources/MediaPlayer/PlaybackDetails.swift) offers direct alternatives for compatible tracks and equivalent timelines. See [policy tests](Tests/MediaCoreTests/NativePlaybackTests.swift).
- [x] **L8** Open Live TV directly on a compact channel list, preserve the current group, pin shortcuts, remember recent successful tunes and return from playback to the correct station. [Build 38](docs/BUILD-38.md) covers the platform layouts and reversible provider dividers.
- [x] **L9** Organise provider groups by repeated prefix. Support local labels, custom order, hiding, optional quality selection and combined channel, group and programme search. [Build 39](docs/BUILD-39.md) lists the matching rules, scale checks and real-device follow-up.

**L1–L2 evidence, 14 December 2026.** [check-connections.py](scripts/check-connections.py) passed A → B → A with four rapid return requests and no overlapping live connections. [PlayerBrowser](Sources/MediaPlayer/PlayerBrowser.swift) uses the same station index, schedule, favourites and tune path. Physical remote checks remain in A3.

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

### Audiobook covers on iPhone

Use the [local Audiobookshelf fixture](design/AUDIOBOOKS.md#reproducing-the-checks). Put two distinct fictional covers named `ferry.png` and `glass.png` in a temporary directory. Leave `salt.png` absent. Set `COVERS` to that directory, then run `python3 scripts/audiobookshelf-fixture.py --rotate --covers "$COVERS"`. In a second terminal run `KATER_AUDIOBOOK_FIXTURE=1 scripts/test.sh --filter localPlaybackRoundTrip` to check cover retrieval and saved progress.

In the iPhone simulator, pause and resume the first book, switch to the second, then quickly start the book without a cover. Check that Now Playing follows the active title and clears the previous image. Stop playback and verify that the book disappears from Now Playing. Repeat the [lock screen checks](design/AUDIOBOOKS.md#listening-with-a-locked-iphone) with an authorised test library on the signed iPhone build. Include background playback and a change of audio route.
