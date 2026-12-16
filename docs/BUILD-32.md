# Build 32 engineering checks

14–15 December 2026 · Kater 0.1.0 (32) · local development sources. The checks below were run during development. A later source change needs a further release pass. This page separates repeatable engineering results from [device acceptance](FIELD-TEST.md) and [distribution evidence](LGPL-BUILD.md).

## Final local test pass

On 15 December the combined run used `PLAYER_FIXTURES=1 PLAYER_HD_FIXTURES=1 PLAYER_STORAGE_FIXTURES=1 scripts/test.sh -j 3 --disable-automatic-resolution --no-parallel`. Of 136 core tests, 135 passed and the HTTP fixture test skipped. Both mpv tests passed. The skipped test passed separately with `python3 scripts/check-files.py`. Across the two runs all 138 distinct tests passed. The app sources passed arm64 type checking against both the iOS and tvOS SDKs. See the [implementation inventory](ROADMAP-DELIVERY.md).

### Packaging checks

On 15 December the unsigned hybrid archive set `20261215T120933Z` passed `python3 scripts/testflight.py --lgpl` and a separate `--verify` pass. All three reported version 0.1.0 (32) and revision `a8b0e34a3dac-modified`. iOS and tvOS contained arm64. macOS contained x86_64 and arm64. The frozen inputs and per-platform hashes in the local archive directory identify the build. The Git revision alone cannot reproduce the uncommitted changes. No signing, upload or Apple validation took place.

All 12 files in the staged player source manifest passed `shasum -a 256 -c SHA256SUMS` in the archive set’s `PlayerSources` directory. This covers the packaged MPVUI, mpv and FFmpeg sources, recipe and supporting scripts. The source hashes establish the contents of the local bundle. Redistribution and signing remain separate [release checks](LGPL-BUILD.md#before-testflight-distribution).

## Catalogue benchmark

Run `python3 scripts/benchmark-library.py` from the repository root with full Git history. The script compiles the baseline and the working sources with optimisation, alternates run order and checks that searching for a unique title returns the expected playable item. These are medians of three trials on the same Mac, with 30,000 in-memory films. Results include index construction and grouping in the current build. They exclude authentication, network time, artwork, SwiftUI rendering and player startup.

| Sources | Index | Search | Start of indexing to actionable result | Peak resident memory |
| --- | ---: | ---: | ---: | ---: |
| `dc17aca` | 281.32 ms | 22.64 ms | 303.96 ms | 168.67 MiB |
| Build 32 with grouping | 300.62 ms | 23.05 ms | 323.67 ms | 169.00 MiB |

The additional 19.71 ms was concentrated in indexing. Results vary with host load. [Ordering tests](../Tests/MediaCoreTests/MatchTests.swift) swap server response order and check home, search, next episode and manual decisions. A separate [large-guide check](../scripts/check-scale.sh) covers channel and programme indexing.

## Mac playback and recovery

Set up the two isolated servers in [Playback](PLAYBACK.md#repeat-the-mac-experiment). The tests use synthetic titles and disposable accounts. Run the scripts sequentially so the one-stream provider can detect overlap.

| Command | Observed result |
| --- | --- |
| `PLAYER_STORAGE_FIXTURES=1 scripts/test.sh --filter StorageTests` | Build 31 account and shelf data restored. Interrupted migration resumed with the original encryption keys. Temporary connections left no saved entries. The scoped storage test also verified that renewal retained local copies, removal cleared that account’s download directory, and a peer’s complete and partial files survived. |
| `python3 scripts/check-connections.py` | Two Jellyfin-shaped services and two playlists with guides kept separate artwork, language choices, favourites and positions. A fifth Emby-shaped service resumed an episode in AVPlayer at 62 seconds, acknowledged one stop and disconnected independently. |
| Same connection check | A delayed response could not restore a removed source. Revocation hid the affected index. A partial response preserved it. A completed empty response cleared it. A rapid return to the last channel caused no overlapping live streams. |
| Same connection check | An incorrect profile PIN preserved the active profile. A switch isolated pending work, queue, settings and hidden titles. A bookmarked file reopened at the saved position. Removing the location preserved the file. |
| Same connection check | A provider denied and then allowed one download. With that provider unavailable, a new library instance resumed the copy at 18:42. Reconnection delivered exactly one stop to its owner. Deletion removed the local copy. |
| `scripts/check-tracks.sh` | Audio probes measured 880 Hz with captions and 440 Hz without captions. Rapid seeks returned to the paused point with the selected subtitles. |
| `scripts/check-recovery.sh` | A fresh process restored a pending stop after token revocation. Live HLS and a sanitised report remained available. Renewing the login reconciled progress with the local Jellyfin server. |
| `python3 scripts/check-viewing.py --lgpl` | Both MP4 and MKV completed the episode, queue, skip, countdown and sleep checks. The mpv path exercised dialogue and night controls, +200 ms audio and −500 ms captions, seek, subtitle toggle and reopening at 1.25× speed. The Mac host verified key conflicts and window level restoration. |
| `python3 scripts/check-files.py` | Ranged and sequential reads, a sparse 6 GiB file, cancellation, an interrupted copy, checksum failure, symlink rejection and rescanning with local edits passed. |

The audio preset test checks uninterrupted playback and selection. [The filter response check](../scripts/check-sound.py) used the host FFmpeg executable and the same filter graphs as the app. Dialogue measured −2.99 dB at 90 Hz and 0.00 dB at 2.4 kHz relative to the unfiltered signal. Night measured −12.00 dB and −6.03 dB at those frequencies. Loudness, audibility and external routes need listening tests. The download test simulates a service outage. Airplane Mode, forced termination on iOS, low device storage, sleep, external drives and cloud file providers remain field checks.

### Live TV and network files

- `scripts/check-starts.sh` measured warm medians of 0.262 s for Jellyfin MP4, 0.684 s for Xtream HLS and 2.652 s for HD MPEG-TS. Ten switches kept the stream count at one. Teardown left zero active connections.
- `python3 scripts/check-sync.py` generated 30 minutes of synthetic flashes and tones and checked 30 marker pairs after segmentation. The peak offset was 0.02 ms. The change from input measured 0.00 ms at the script’s precision.
- `scripts/check-live.sh` timed out during the last HD tune while other builds ran. The isolated HD check and a full sequential rerun passed. The full rerun displayed HD video in 3.605 s, detected an occupied account without opening a stream and passed reconnect, cancellation and repeated-outage checks.
- `python3 scripts/check-multiview.py` exercised two local HLS channels. A denied slot produced no second media request. With two slots available, the test checked exclusive audio, third-tile refusal, independent close and full teardown.
- `scripts/check-scale.sh` loaded 10,000 channels in 0.624 s and 240,000 programmes in 0.973 s. Future programme search took 0.053 s. `python3 scripts/check-guide.py` retained favourites across an outage and recovered from a failed refresh.
- [WebDAV and byte-range tests](../Tests/MediaCoreTests/WebDAVTests.swift) used synthetic DAV responses and a real loopback socket. They covered 5,000 files, non-ASCII names, reserved URL characters, missing permissions, invalid XML, escaped folder paths, a client seeking across multiple chunks and closing the listener. Nextcloud HTTPS acceptance requires a live instance. Test an expired app password, an interrupted read, playback and seeking with both players.

## Simulator

An interim tvOS 27.2 run saved 18:42 on the local Jellyfin server, switched between live channels and recovered from an outage. A fresh iOS 27.2 Simulator resumed the episode at 18:42 with the expected language and captions. The first live stream became ready in 7.992 seconds. The iPhone run then reported offline while switching. The provider reported a peak of one stream and no busy responses. The initial result does not establish a successful iPhone live switch.

## External services and privacy

- [Emby user authentication](https://dev.emby.media/doc/restapi/User-Authentication.html) and [Emby Connect](https://dev.emby.media/doc/restapi/Emby-Connect.html) describe the two sign-in paths. The [reference client](https://github.com/MediaBrowser/Emby.ApiClient.Javascript/blob/master/connectionmanager.js) documents PIN creation, status and exchange. Test with an authorised account before distribution. The loopback server and deterministic pairing responses cannot establish live compatibility.
- [IntroDB.app](https://api.introdb.app/reference/get-segments/) and [TheIntroDB.org](https://theintrodb.org/docs) are independent opt-ins for missing episode markers. The lookup excludes local files, ambiguous versions and mismatched runtimes. Only manual jumps are offered. Check service [conditions](https://theintrodb.org/docs/faq) and attribution again before distribution.
- [File links, custom URLs and Shortcuts](LINKS.md) describe the information exposed by each interface. [Cloud provider checks](CLOUD.md) identify remaining registration and authorisation work. No production service keys are included.
