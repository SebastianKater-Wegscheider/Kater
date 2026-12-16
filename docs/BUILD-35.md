# Build 35 engineering checks

15 December 2026 · Kater 0.1.0 (35) · local development sources

## Trakt

[Sources → Trakt](GUIDE.md#trakt) uses [device approval](https://developer.trakt.tv/docs/authentication-oauth) with a supplied public client ID. The profile stores the application ID, registered redirect URI, rotating token pair and pending transfers in one encrypted file. The device-only Keychain holds a separate key for each profile. Account activity fetched for display is held in memory. The [client](../Sources/MediaCore/Trakt.swift) does not ask for a password or client secret.

A linked account has playback sharing disabled by default. Enabling it permits scrobbling for matched titles on remembered media servers and their downloaded copies. A separate setting includes identified local files and WebDAV. An episode requires a series identifier, season and episode. The client rejects conflicting IDs and duplicate search hits. An explicit rating or removal affects only the selected Trakt movie or episode. The activity viewer pages through Trakt history, playback progress and ratings. It does not copy those values into server journals.

The [delivery queue](../Sources/MediaCore/TraktSession.swift) writes an attempt to encrypted storage before sending it. A successful response removes that attempt. A lost acknowledgement allows only a read to reconcile it. An inconclusive read leaves a transfer available for review or cancellation. Explicit rejection and a known failure before sending allow a new request. A delayed completion uses the original watch time. Duplicate stops for one playback are coalesced. Trakt writes are spaced by at least a second. A rate-limit response postpones further transfers for the requested interval.

| Local check | Result |
| --- | --- |
| [Eight isolated Trakt tests](../Tests/MediaCoreTests/TraktTests.swift) | Approval, slow polling, denial, expiry, token rotation, credential separation, correct movie and episode matching, ratings, progress, privacy defaults and unlinking passed. |
| Interrupted delivery | A simulated timeout after a committed watch survived a restart. A history read confirmed the watch without repeating the POST. An unconfirmed watch remained pending while an independent rating succeeded. Cancellation cleared the pending record. |
| Offline playback | A completion delayed by two hours used its original timestamp. An immediate retry after a rate limit sent no second playback request. |
| [Mac viewing harness](../scripts/check-viewing.swift) | AVPlayer with MP4 and mpv with MKV both advanced during credits. The simulated Trakt service received one completion at 100% for the previous episode on each run. The [test service](../scripts/fixture-trakt.swift) is compiled only into the disposable harness. |

Reproduce the client tests with `PLAYER_STORAGE_FIXTURES=1 scripts/test.sh -j 3 --disable-automatic-resolution --filter trakt`. The playback command is `python3 scripts/check-viewing.py --lgpl`.

Live Trakt account approval, service errors, device sign-in and release settings still need [acceptance](TESTFLIGHT.md#additional-checks-for-build-35). Review the [Trakt use policy](https://developer.trakt.tv/docs/api-use-policy), [request limits](https://developer.trakt.tv/docs/rate-limiting) and [API contracts](https://github.com/trakt/trakt-api/tree/8c538f69119d338abfed8488bad092996db50424/projects/api/src/contracts) before distribution.

## Nextcloud

The [WebDAV harness](../scripts/check-nextcloud.py) installed Nextcloud 35.0.4 with SQLite, a disposable user and two separate app passwords. PHP 8.4.28 ran on loopback in CI mode on macOS. An HTTPS gateway used a temporary local certificate authority. Only the test copy of the network delegate trusts it, and only for the loopback address. The system trust store and distribution targets were unchanged. This setup exercises a local server and does not establish compatibility with a particular hosted deployment.

The [Mac playback probe](../scripts/check-nextcloud.swift) ran the following checks.

| Check | Observed result |
| --- | --- |
| Listing and indexing | Read 5,000 distinct entries. Indexed both videos in a folder containing spaces, Unicode, an ampersand, a hash, a plus and a percent sign. |
| Transfer recovery | Compared three nonsequential byte ranges with the source. The gateway interrupted the transfer after the client had accepted data. The clean run resumed at byte 524,288 and matched the complete MP4 byte for byte. |
| Revocation | Revoked the first app password on the server. Access failed and the second password restored the same library and video identifiers. |
| Playback | Played the MKV in mpv and the MP4 in AVPlayer. Each player paused, sought forward to 61 seconds and returned to 7 seconds while paused. |

Use a staged [LGPL player](LGPL-BUILD.md), Python 3.11 or later, OpenSSL, a standalone PHP CLI with SQLite, XML, ZIP, GD and mbstring enabled without a configuration file, and the [Nextcloud 35.0.4 archive](https://download.nextcloud.com/server/releases/nextcloud-35.0.4.tar.bz2). The harness checks the archive digest before extraction. Use the [published checksum](https://download.nextcloud.com/server/releases/nextcloud-35.0.4.tar.bz2.sha256) to verify the download independently.

```sh
scripts/fixtures.sh
python3 scripts/check-nextcloud.py --php /path/to/php --archive /path/to/nextcloud-35.0.4.tar.bz2
```

An initial rerun closed the stream before the client committed any data. The gateway now waits for a receipt from the first complete block before closing the response. The transfer interruption is deliberate and separate from the seek checks. Mobile playback, network transitions during viewing and a remote deployment with a public certificate still need field testing.

## Regression checks

The main suite discovered 157 core tests. It passed 155 and skipped the HTTP range and Plex playback cases that require dedicated servers. The six-test file run and three-test Plex run passed both cases. With two passing mpv tests, the combined result was **159 distinct passing tests**. The connection and viewing checks below are separate from that count.

With the [local providers](BUILD-32.md) running and the hybrid player staged, run the checks in sequence.

```sh
PLAYER_FIXTURES=1 PLAYER_HD_FIXTURES=1 PLAYER_STORAGE_FIXTURES=1 scripts/test.sh -j 3 --disable-automatic-resolution --no-parallel
python3 scripts/check-files.py
python3 scripts/check-plex.py
python3 scripts/check-connections.py
python3 scripts/check-viewing.py --lgpl
```

The Mac connection checks passed restart, separate credentials and positions, failed PIN handling, slow refresh isolation, credential revocation, removal during refresh, bookmark reopening and offline playback with one stop on reconnect. Both Mac players passed the viewing checks, including countdowns, queue order, manual and automatic skip controls, saved subtitle timing after seeking and Trakt completion during credits.

The [iPhone Simulator live switch](BUILD-32.md#simulator) remains open. Successful playback in the Mac checks does not resolve the Simulator result.

## Archive verification

The unsigned hybrid Release archives from `20261215T133648Z` passed the initial checks and a second run of `python3 scripts/testflight.py --lgpl --verify .local/testflight/20261215T133648Z`. All three report 0.1.0 (35). The iOS and tvOS archives contain arm64. The macOS archive contains arm64 and x86_64. All 12 entries in `PlayerSources/SHA256SUMS` matched. All 83 Swift files in MediaCore, MediaPlayer and MPVPlayback matched the staged source files byte for byte.

The tvOS archive skipped App Intents metadata extraction. The Shortcuts action is limited to iOS and macOS. Distribution signing, Apple validation, service approval, full device acceptance and redistribution review remain open. No upload took place.

## Physical iPhone playback

15 December 2026 · iPhone 16 · iOS 26.6.2 · Xcode 27.2 · hybrid build 35

The phone initially had build 29. A temporary development-signed Debug copy of the frozen build 35 sources opened the app’s SwiftUI player with generated local media, a separate test vault and a loopback TV provider. The entry point and test harness were the only app source differences. Playback was muted. The test did not connect to a personal media library. Timings below are individual observations, measured from a playback request to the first observed ready video surface, with 50 ms polling. The clock had to advance by at least 0.55 seconds after readiness.

| File | Player | First frame | Pause, seek and resume |
| --- | --- | ---: | --- |
| H.264 MP4, 426 × 240 | AVPlayer | 301 ms | Passed |
| H.264 MKV, two AAC tracks and embedded subtitles | mpv with VideoToolbox | 162 ms | Passed |
| H.264 MP4, 1920 × 1080 | AVPlayer | 164 ms | Passed |
| HEVC Main 10 MKV, 1920 × 1080 | mpv with VideoToolbox | 161 ms | Passed |

All four files entered 2× speed, restored 1×, paused, sought to 12 seconds and back to 4 seconds, then resumed with video. The two MKV runs switched sound presets and set and cleared an audio offset. The smaller MP4 loaded an NFO title and an SRT cue. After encoding, decoding and rescanning the file library, a saved position of 1,122 seconds opened with the expected second cue. This was a local bookmark check within one process.

### Live TV

The local provider supplied two HLS channels and two continuous MPEG-TS channels. The first HLS tune took 186 ms. The following ten switches all produced advancing video, including two returns to the previous channel and transitions between AVPlayer and mpv. The measured times in milliseconds were 537, 533, 805, 879, 844, 637, 632, 791, 863 and 582. The median was **714 ms**. The provider observed five transport stream opens, a peak of one simultaneous transport stream and zero after teardown.

### Installed app and limits

After the checks reported zero failures, a separately signed Release build from the unchanged build 35 inputs replaced the test app in place. The regular app passed signature verification, launched and remained running at the follow-up check. The installed version was 0.1.0 (35). The test harness and media are absent from that build.

These checks exercised player commands programmatically. Audible output, switching spoken languages, perceived subtitle appearance, HDR display, actual touch gestures, background transitions, external routes, remote servers, outages and cross-device handoff still need testing. The loopback result on hardware is independent of the earlier [Simulator failure](BUILD-32.md#simulator).
