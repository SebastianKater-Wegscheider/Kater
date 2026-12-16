# Build 33 engineering checks

15 December 2026 · Kater 0.1.0 (33) · local development sources

[Build 32](ROADMAP-DELIVERY.md) accounted for 41 newly checked items against the saved build 31 tree. This build adds C3, E4, F6 and P13. With A1 already present in the baseline, **46 of 76 entries** have engineering evidence. The [roadmap](../ROADMAP.md) keeps 30 open. Provider acceptance and distribution review are distinct from fixture coverage.

## Plex

The [pairing flow](../Sources/MediaCore/PlexPairing.swift) implements the [Plex PIN and device JWT flow](https://developer.plex.tv/pms/), server discovery and [Plex Home user selection](https://www.plexopedia.com/plex-media-server/api-plextv/users/). A temporary signing key proves the device request. A successful profile switch must identify the selected user. Routes are labelled local, remote or relay. Only HTTPS routes without embedded credentials or query parameters are offered. Kater checks the server’s machine identifier before sending a token.

When **Remember** is enabled, the access token returned for the selected resource is stored with its account in Keychain. The original device private key and pairing session are discarded. Expired access requires fresh pairing. Signing in again preserves the same server and profile across a change of address. Switching to a different profile creates a fresh connection scope. Unsent positions block replacement across identities.

The [Plex client](../Sources/MediaCore/PlexServer.swift) loads movie and TV sections, checks pagination and normalises provider IDs, versions, tracks, artwork, episodes, watched state, chapters and markers. The player receives a temporary loopback URL for one file. An upstream byte-range request carries the Plex token as a header. Playback selects AVPlayer or mpv using the existing direct-play rules. Stacked files, server conversion, Plex downloads, external Plex subtitles and cloud watchlist writes are outside this build. Saved titles are local to the connection.

| Check | Observed outcome |
| --- | --- |
| [Pairing fixture](../Tests/MediaCoreTests/PlexTests.swift) | Verified the Ed25519 signature, waiting state, PIN rejection, profile change, owned or shared route filtering, denial on the simulated remote address and rejection of an unexpected server identity. |
| [Direct playback](../scripts/check-plex.py) | Two isolated loopback endpoints used the same episode ID. Each AVPlayer session resumed at 7.5 seconds, advanced, sought to 32 seconds and sent one stop. Each server received only its own credentials. Watched and unwatched actions passed. |
| Version and timing | MP4 selected AVPlayer. A second MKV version selected the mpv route. A bitrate limit too low for direct play blocked playback. An intro and the second chapter were available. An invalid credits marker was rejected. |
| Remaining acceptance | Use authorised Plex accounts on local and remote networks, including a shared library and a protected Home profile. Check PIN approval on TV, access expiry, relay restrictions, permissions and restart. Repeat actual playback on both engines and all platforms. The synthetic MKV check verifies route selection only. |

## File identification and ratings

[File identification](GUIDE.md#optional-file-identification) uses an explicit [movie](https://developer.themoviedb.org/reference/search-movie) or [TV](https://developer.themoviedb.org/reference/search-tv) search. No shared API credential ships in Kater. The [TMDB client](../Sources/MediaCore/TMDB.swift) accepts a user-supplied read token. Saving it in the profile’s device-only Keychain is optional. The app uses the [TMDB attribution notice](https://developer.themoviedb.org/docs/faq) and the unmodified [official blue short logo](https://www.themoviedb.org/about/logos-attribution) in the identification sheet. The logo belongs to TMDB and is outside Kater’s code licence.

[Metadata tests](../Tests/MediaCoreTests/MetadataLookupTests.swift) verified isolation of a private subfolder, query contents, alternative results, duplicate suppression, language selection, offline persistence, manual edits, NFO precedence, rejection of path-like queries and Keychain replacement and removal. No real TMDB requests were used for these tests.

[Rating display](../Sources/MediaCore/LibraryScore.swift) accepts named local NFO ratings with explicit scales, labelled Plex ratings and TMDB results saved by the viewer. A generic library rating stays generic. No direct IMDb or Rotten Tomatoes connection is made. Check authorised service use, attribution and distribution rights before release.

## Reproduction

With the isolated provider and Jellyfin services from the [previous local test setup](BUILD-32.md) available, run the following checks sequentially.

```sh
PLAYER_FIXTURES=1 PLAYER_HD_FIXTURES=1 PLAYER_STORAGE_FIXTURES=1 scripts/test.sh -j 3 --disable-automatic-resolution --no-parallel
python3 scripts/check-files.py
python3 scripts/check-plex.py
python3 scripts/check-connections.py
```

The main run discovered 142 core tests. It passed 140 and skipped the two requiring dedicated servers. Both mpv tests passed. The six-test file suite and three-test Plex suite ran the two skipped cases with their own servers. **144 distinct tests passed** across the runs. The separate Mac connection harness also passed restart, slow-server isolation, removal, profile PIN, offline recovery and single-stop checks.

The unresolved [build 32 iPhone Simulator live switch](BUILD-32.md#simulator) still needs a repeat. A successful compile or Mac test supplies no evidence of that scenario on a phone.

## Release preparation

The local archive command is `python3 scripts/testflight.py --lgpl`. It freezes the current input files and builds without an Apple team. Verify that exact archive directory with `python3 scripts/testflight.py --lgpl --verify <directory>`. A successful result covers packaging and local checks. Signing, API and licensing review, device testing, App Store Connect upload and Apple validation remain separate.

On 15 December, archive set `20261215T124133Z` passed both the initial checks and the separate verification command. The three unsigned Release archives report 0.1.0 (33). iOS and tvOS contain arm64. macOS contains arm64 and x86_64. All 12 entries in `PlayerSources/SHA256SUMS` matched. The 76 Swift files in the three staged source directories matched the local tree byte for byte. The tvOS build skipped App Intents metadata extraction. The Shortcuts action is compiled only on iOS and macOS. No upload took place.
