# Build 34 engineering checks

> Historical report. [Build 40](GUIDE.md#online-subtitles) disables online search and automatic downloads. Do not generate a personal API key to configure the player.

15 December 2026 · Kater 0.1.0 (34) · local development sources

Build 34 adds [online subtitles](GUIDE.md#online-subtitles) for F4 and P3. The saved build 31 working tree had one checked entry. [Build 32](ROADMAP-DELIVERY.md) added 41 and [build 33](BUILD-33.md) added four. With two more in this build, the [roadmap](../ROADMAP.md) has **48 of 76 entries checked**. The count includes engineering checks and research. It does not imply service approval or release readiness.

## OpenSubtitles

The [client](../Sources/MediaCore/OpenSubtitles.swift) implements language and release search, optional account access, preview and quota handling. The [player](../Sources/MediaPlayer/PlaybackDetails.swift) exposes the workflow on iOS, macOS and tvOS. The service uses a supplied application key. The account password is used only for the sign-in request. The profile’s device-only Keychain stores the key and optional session. Download requests carry the client name and omit both the application key and the session token. The [service API overview](https://blog.opensubtitles.com/opensubtitles/how-to-build-a-movie-subtitle-finder-cli-with-python-and-the-opensubtitles-api) and [file hash reference](https://opensubtitles.github.io/oshash/) describe the lookup.

The [fingerprint](../Sources/MediaCore/SubtitleFingerprint.swift) uses file size and two 64 KiB blocks. Remote reads require a matching byte range, total length and consistent version metadata where available. Files smaller than 128 KiB and sources without reliable ranges require manual title search. The fingerprint is a lookup hint. Local storage also separates profile, source, item and file version. A title-only selection without a fingerprint requires manual activation on replay.

[Automatic lookup](../Sources/MediaCore/SubtitleSession.swift) starts disabled. Each enabled source has a separate language. The player checks for an existing selection, a saved track or an earlier removal before making a request. A download requires a direct file and one eligible exact match. Incomplete result pages, foreign-parts-only releases and machine translations are excluded. The player rechecks the file before activation. The downloaded track and timing are encrypted together. Disconnecting OpenSubtitles clears access while retaining saved tracks. Removing the media source clears its subtitle storage.

## Local evidence

| Check | Outcome |
| --- | --- |
| [Service and session tests](../Tests/MediaCoreTests/OpenSubtitleTests.swift) | A reference fingerprint matched. Simulated responses tested host restrictions, credentials, quota failures, language isolation, ambiguous and incomplete results, cancellation, replay, replacement and removal. |
| [File tests](../Tests/MediaCoreTests/FileSourceTests.swift) | A local HTTP server supplied correct ranges, ignored requests and sent incorrect ranges. Only complete, matching ranges produced a fingerprint. |
| [Mac playback harness](../scripts/check-viewing.swift) | A generated MP4 played through AVPlayer and an MKV through mpv. A saved cue appeared after a seek with a +300 ms offset. Changing it to +650 ms preserved the original track’s timing. Restoring the original returned to zero on AVPlayer and −500 ms on mpv. Reselecting the downloaded track restored +650 ms. Removal succeeded on both engines. |

The playback harness injects a saved test track into a temporary copy of MediaCore. The [fixture helper](../scripts/fixture-subtitle.swift) stays outside the app targets. No live OpenSubtitles credentials or customer media are used.

## Regression results

The [local service setup](BUILD-32.md) and the [build 33 commands](BUILD-33.md#reproduction) ran against the build 34 source files. The main run passed 147 core tests and both mpv tests. Two additional cases required dedicated servers. The six-test file suite and the three-test Plex suite covered those cases. Counting each test name once gives **151 distinct passing tests**.

The separate connection harness verified two media libraries and two live providers, independent Emby playback, restart, profile switching and offline progress. Reconnecting produced one stop for the correct server. The viewing harness also passed on both engines with `python3 scripts/check-viewing.py --lgpl`.

## Remaining acceptance

Run [the service checks](TESTFLIGHT.md#additional-checks-for-build-34) with an authorised application key and account. Verify real language identifiers, download hosts, character encoding, account expiry, attribution and permitted distribution. Manual search currently shows the first page and supports single-file UTF-8 text releases. Automatic matching needs a direct file. External playback, Picture in Picture, Siri Remote focus and hardware playback still need checks. The [iPhone Simulator live switch](BUILD-32.md#simulator) remains unresolved.

## Archive verification

The unsigned hybrid Release archives in `20261215T130310Z` passed the initial checks and a second run of `python3 scripts/testflight.py --lgpl --verify .local/testflight/20261215T130310Z`. Each reports 0.1.0 (34). iOS and tvOS contain arm64. macOS contains arm64 and x86_64. All 12 entries in `PlayerSources/SHA256SUMS` matched. All 79 Swift files in the three app source directories matched their staged copies byte for byte. The separate playback probe and test scripts are outside those directories.

The tvOS archive skipped App Intents metadata extraction. The Shortcuts action is limited to iOS and macOS. No distribution signing, Apple validation or upload took place.
