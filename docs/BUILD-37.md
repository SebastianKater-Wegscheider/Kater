# Build 37 · Playback reliability

16 December 2026 · Kater 0.1.0 (37) · local development

## Changes

- [Network folders](BUILD-36.md) can request visible SMB disk shares after a server and login have been selected. Hidden, administrative and printer shares are excluded. Servers that disallow enumeration still accept direct entry.
- [File indexing](../Sources/MediaCore/FileIndex.swift) builds a subtitle lookup per folder and reuses shared `movie.nfo` metadata. The complete listing avoids recomputing display titles when no filter is active. Search covers paths, original names and corrected titles.
- [The file relay](../Sources/MediaCore/FileRelay.swift) retries an offline read twice at the same byte position after 300 and 900 ms. It rechecks length and the available modification date between attempts. Permission denials, short responses and detected replacements stop the request. This check cannot prove byte identity if a server supplies stale attributes.
- [The player](../Sources/MediaPlayer/Playback.swift) can reopen a dropped, established network file once at the last position or pending seek target. A temporary offline response during an active channel change gets one new attempt after the old stream closes. A busy service, missing channel or rejected login needs an explicit action.
- Playback Details and the [sanitised report](../Sources/MediaCore/PlaybackReport.swift) describe the decoder, requested route and recovery path with fixed messages. Direct access, repackaging, audio conversion and video conversion are distinguished. Only a provider can confirm what its server actually encoded.

## Local results

The [NAS checks](../scripts/check-nas.py) listed the test disk as guest and as a named user. The signed server rejected a wrong password. Folder browsing and title search passed on all three connections. The signed SMB and anonymous NFS checks requested a range while the server was down. After restart the request returned the exact bytes from the original player URL. MP4 and MKV playback and seeks passed on both protocols.

The same [generated folder](../scripts/network_media.py) and [player probe](../scripts/network-playback.swift) ran on signed SMB, NFS and local Nextcloud 35.0.4. All three passed NFO and episode search, SRT text lookup, playback in both engines and paused forward and backward seeking. On Nextcloud, the 5,000-entry listing, interrupted transfer, password revocation and reconnection checks passed as well.

The main run discovered 168 MediaCore tests, including the [network](../Tests/MediaCoreTests/NetworkShareTests.swift), [recovery](../Tests/MediaCoreTests/PlaybackReliabilityTests.swift) and [upgrade](../Tests/MediaCoreTests/StorageTests.swift) cases. Two required dedicated HTTP and Plex servers and passed in separate runs. Both mpv tests passed. This gives **170 distinct passing tests**. The upgrade fixture used a fresh Keychain service and independently encoded the encrypted build 35 property list. The original location ID, corrected title, subtitle reference, favourite and playback position survived a load, save and second load. Removing the library returned an empty index.

### Playback and memory

The [muted Mac probe](../scripts/check-soak.py) opened a two-file library in 43 ms and used the app’s actual viewing surface. It sought six times while paused in each file, shifted a sidecar cue out of view, restored it, and checked a further four minutes of playback per engine. The mpv path also set and cleared an audio delay. Both players released their active item at teardown.

| Test file | Player | Request to ready and advancing | Observed seek range |
| --- | --- | --- | --- |
| 2,313,645,722-byte MKV, 2,282 s | mpv | 1.849 s | 0.109–0.281 s |
| MP4, 1,500 s | AVPlayer | 0.717 s | 0.050–0.056 s |

The MKV repeats a synthetic HD source without re-encoding. Its first seek was to 2,270 seconds. Seek measurements poll every 50 ms. Process resident memory sampled every two seconds had a median of 31.4 MiB and a peak of 101.5 MiB. This was a single run under concurrent build load. RSS excludes some decoder and GPU allocations. Longer device runs and thermal measurements remain open.

[The 30-minute timing fixture](../scripts/check-sync.py) exercised 1,799 parts, 449 finished segments and 30 flash/tone pairs. The largest measured audio/video offset was 0.02 ms with no measurable change from input at the reported precision. This is a decoded-media measurement. Perceived sync through a display, speakers or Bluetooth needs separate acceptance.

### Live TV and continuity

The [live test](../scripts/check-live.swift) received a temporary HTTP 503 on a channel change and recovered with a new picture. A disconnected playing channel resumed once. A second drop stopped playback, closing the player cancelled reconnection, and a paused channel stayed stopped. Busy, missing and rejected streams required explicit action. Rapid switches reached a peak of one active stream with zero left after teardown.

The [recovery test](../scripts/check-recovery.swift) restored an unacknowledged stop after a process restart and kept HLS available during a revoked Jellyfin session. The sanitised report excluded fixture names, addresses and credentials. A new login synchronised the saved position. The [track probe](../scripts/check-tracks.swift) measured the selected 880 Hz and 440 Hz tracks, checked subtitle selection and verified rapid seeks while paused.

The [offscreen Mac startup check](../scripts/check-starts.swift) observed the selected AVPlayer item through the viewing surface. Detaching, floating and docking the window preserved that item. Each warm median covers five starts. Ten successive HD transport-stream changes took 2.587–2.621 s each. The provider observed 11 stream opens, a peak of one active stream, no new busy responses and zero streams left open.

| Loopback source | Initial start | Warm median |
| --- | ---: | ---: |
| Jellyfin MP4 | 0.727 s | 0.171 s |
| Xtream HLS | 0.370 s | 0.642 s |
| HD transport stream | 2.305 s | 2.600 s |

### Library scaling

[The catalogue benchmark](../scripts/benchmark-library.py) compared three alternating optimised runs with 30,000 generated films, using the original roadmap baseline `dc17aca`. Median time to the first actionable result was 587.03 ms versus 583.47 ms. Search alone took 31.26 ms versus 36.98 ms. Median peak RSS was 163.94 MiB versus 152.08 MiB. Other builds were active during this run. These figures measure the in-memory catalogue separately from rendering, disk access, login and player startup.

The [scale fixture](../scripts/check-scale.swift) indexed 10,000 synthetic file entries and matched 20,000 subtitle sidecars in 0.546 s. A unique filename search took 17 ms. The same run loaded 10,000 channels in 0.623 s, processed 240,000 listings in 1.000 s and searched future programmes in 53 ms. The file fixture generates bytes in memory. An initial NAS scan also pays for directory access, metadata and fingerprint reads over the network.

### Simulator upgrade and playback

The initial iPhone Simulator boot timed out during system migration with other builds active. An isolated retry completed first boot in 165 s. A fresh, AVPlayer-only debug build from build 35 opened the fixture Home screen. The current development build installed in place, retained the Application Support receipt and reached Home. The elapsed times from the Simulator launch command to the fixture Home signal were 50.759 s and 41.109 s respectively. These include startup, fixture login and harness overhead. Different player variants, first-boot activity and host memory pressure preclude a performance comparison.

On iPhone 17 Pro Simulator, iOS 27.2, the episode paused at 1,123.067 seconds with the expected sound and caption. Direct-play MP4 took 9.278 s initially. Five warm starts took 1.892, 3.057, 2.822, 0.961 and 1.437 s. The first live tune took 4.890 s. Ten changes took 7.266, 6.283, 4.548, 3.234, 3.842, 3.636, 3.860, 3.638, 3.022 and 3.284 s, a median of 3.740 s. All 11 transport streams closed. The provider observed a peak of one and no new busy responses. HLS, playback without guide data, credential rejection, recovery and report privacy passed. This run completed the switch that failed during [build 32](BUILD-32.md#simulator).

On Apple TV 4K Simulator at 1080p, tvOS 27.2, a new session resumed at the same 1,123.067 seconds with the expected tracks and cue. The Home signal took 6.203 s. The initial MP4 start took 2.730 s. Five warm starts took 1.304, 0.460, 0.346, 0.319 and 0.218 s. The first live tune took 2.048 s. Ten changes took 4.084, 4.211, 3.352, 3.009, 2.634, 3.035, 2.359, 2.551, 2.926 and 2.562 s, a median of 2.968 s. All 11 streams closed, with no overlap or new rejections. Recovery passed.

A second Apple TV session paused the episode at 1,122.000 seconds. A fresh iPad Pro 11-inch (M4) Simulator on iOS 27.2 resumed at that same position with the expected audio and subtitle cue. Both passed live playback and recovery. The TV Home signal took 5.024 s, the first live tune 3.412 s and the change 4.931 s. On iPad the Home signal took 106.217 s, the first tune 8.134 s, the switch 7.254 s and the stream without a guide 29.666 s. These delays warrant investigation. The run did not isolate the cost of the app, fixture server and Simulator. Repeat on hardware before treating the launch or tuning times as representative.

### Packaging

Local verification passed for all three unsigned hybrid archives, including both architectures of the macOS binary and the dynamic SMB and mpv frameworks. All 16 source-bundle checksums matched. No upload, distribution signing or Apple validation was attempted.

## Reproduction

Use the [local playback fixtures](PLAYBACK.md#repeat-the-mac-experiment), including the HD media. Keep the loopback services isolated and run player probes one at a time. The large-file probe needs at least 2.4 GB of free scratch space in addition to its build dependencies.

```sh
PLAYER_HD_FIXTURES=1 PLAYER_FIXTURES=1 PLAYER_STORAGE_FIXTURES=1 scripts/test.sh -j 2 --disable-automatic-resolution --no-parallel
python3 scripts/check-files.py
python3 scripts/check-plex.py
python3 scripts/check-sync.py
python3 scripts/check-soak.py --seconds 240
scripts/check-live.sh
scripts/check-recovery.sh
scripts/check-tracks.sh
scripts/check-starts.sh
python3 scripts/benchmark-library.py
scripts/check-scale.sh
python3 scripts/check-simulator.py phone --playback origin --upgrade-35 --measure --boot-timeout 1200 --settle 55
python3 scripts/check-simulator.py tv --playback resume --measure --boot-timeout 1050 --settle 32
python3 scripts/check-simulator.py tv --skip-build --playback origin --boot-timeout 1050 --settle 32
python3 scripts/check-simulator.py pad --skip-build --playback resume --boot-timeout 1200 --settle 70
```

See [build 36](BUILD-36.md#reproduction) for disposable SMB and NFS servers. [TestFlight acceptance](TESTFLIGHT.md#additional-checks-for-builds-36-and-37) remains separate from these local checks.
