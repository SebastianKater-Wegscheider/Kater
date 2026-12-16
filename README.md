# ![Kater](docs/images/kater.png)

**A free, open-source player for Jellyfin and live TV on iPhone, iPad, Mac and Apple TV.** Kater connects directly to a media server or playlist. It requires no Kater account and adds no advertising or tracking.

[Using Kater](docs/GUIDE.md) · [Build it](#building-and-testing) · [Manifesto](MANIFESTO.md) · [Roadmap](ROADMAP.md)

## Screenshots

<p align="center">
  <a href="docs/images/iphone-home.jpg"><img src="docs/images/iphone-home.jpg" width="20%" alt="iPhone Home with a Resume button for North Lake"></a>
  <a href="docs/images/apple-tv-home.jpg"><img src="docs/images/apple-tv-home.jpg" width="77%" alt="Apple TV Home with Resume focused on the same episode of North Lake"></a>
</p>

Home on iPhone and Apple TV.

<p align="center">
  <a href="docs/images/mac-home.png"><img src="docs/images/mac-home.png" width="66%" alt="Kater on Mac with North Lake, Continue Watching and a sidebar for switching sources"></a>
  <a href="docs/images/ipad-library.jpg"><img src="docs/images/ipad-library.jpg" width="31%" alt="Film posters in the iPad library"></a>
</p>

Mac Home and the movie library on iPad. Captured in a local preview build and Simulator with fictional media and original artwork. [See the programme guide](docs/GUIDE.md#live-tv-and-the-programme-guide).

## Features and project status

**0.1.0 (39) · Private development build.** No public TestFlight or App Store release yet.

- **Jellyfin** stores playback progress. Kater uses language and track roles to preserve audio and subtitle preferences across episodes.
- **[Files and downloads](docs/GUIDE.md#files-and-downloads)** keep selected local videos and permitted Jellyfin originals available on Mac, iPhone and iPad.
- **[Network folders](docs/BUILD-36.md)** support read-only SMB 2/3 and NFSv3. Browse folders, search episodes and resume files from a NAS on iPhone, iPad, Mac or Apple TV.
- **[Playback details](docs/BUILD-37.md)** explain the selected player, direct playback, stream copying, audio conversion and video conversion. Interrupted network reads can retry from the same byte offset.
- **[WebDAV](docs/BUILD-35.md#nextcloud)** supports read-only browsing and playback from HTTPS folders. Local Nextcloud checks covered seeking, password renewal and interrupted transfers.
- **Household profiles** separate saved connections, lists and playback choices. A local PIN is optional.
- **[Plex](docs/GUIDE.md#plex)** supports experimental code pairing, Plex Home profiles and direct files on shared or owned servers. Live account validation is pending.
- **[File identification](docs/GUIDE.md#optional-file-identification)** can use a TMDB read token for an explicit title search. Local ratings show their sources and scales.
- **Emby** supports manual connection and code pairing in the development build. [Fixture checks](docs/BUILD-32.md) cover episode playback and server selection. Real-account testing is pending.
- **[Trakt](docs/GUIDE.md#trakt)** offers optional playback sharing, history, progress and personal ratings for each household profile. The development build uses a supplied application client ID. Live account testing is pending.
- **[OpenSubtitles](docs/GUIDE.md#online-subtitles)** supports manual previews, timing adjustments and optional automatic downloads for matching files. Access requires an authorised API key. Live account testing is pending.
- **[Episode playback](docs/GUIDE.md#episode-playback)** includes a play queue, a sleep timer and a configurable countdown. Intros, recaps and credits have separate skip controls. Home can hide spoilers and remove unfinished titles without losing progress.
- **[Live TV](docs/GUIDE.md#live-tv-and-the-programme-guide)** opens on a compact channel list. Pin provider groups, search current and upcoming programmes, or choose a preferred quality. M3U and Xtream work independently of Jellyfin. Compatible playlists also support catch-up.
- **Playback** uses AVPlayer or mpv to play compatible files locally, reducing the load on small home servers. By default, Jellyfin may repackage streams without re-encoding audio or video. [Direct Play only](docs/GUIDE.md#jellyfin-playback-on-a-low-power-server) also prevents repackaging.

Kater began as a Swift player for a single Jellyfin library. Several Jellyfin libraries, M3U playlists and Xtream accounts can now share one Home screen. Search spans the connected sources, while each login keeps its own artwork, favourites and playback positions. [Changes in builds 32–39](docs/ROADMAP-DELIVERY.md) list the new features and their limits. [Live TV checks](docs/BUILD-39.md) cover large playlists and remaining hardware tests. The [vision](MANIFESTO.md) and [roadmap](ROADMAP.md) cover the next steps toward a single library across servers and files.

## Building and testing

Kater is a native Swift and SwiftUI app for iOS, iPadOS, macOS and tvOS 26 or later. To build it, use a Mac with full Xcode, Swift 6.4 or later and XcodeGen.

```sh
scripts/build-mac.sh release
open .local/Kater.app
```

For all three targets, run `xcodegen generate --spec project.yml`, open `Kater.xcodeproj` and choose `KaterMobile`, `KaterMac` or `KaterTV`. Run `scripts/test.sh` for offline tests.

The [development project](project.yml) pulls in a GPL build of libmpv. Separate [AVPlayer-only](docs/TESTFLIGHT.md) and [hybrid](docs/LGPL-BUILD.md) projects support TestFlight preparation. The hybrid archives passed local checks on all three platforms. Distribution signing, hardware tests and [third-party licence checks](docs/PLAYER-LICENSES.md) remain open.

## Testing and feedback

The [alpha scenario](ALPHA.md) covers playback across devices. A useful [playback report](docs/GUIDE.md#sharing-a-playback-report) includes steps to reproduce the issue, expected and actual behaviour, and how often the issue occurs. Reports should exclude account details, server addresses, stream URLs and tokens.

## Licence

Kater’s own source code uses the [Mozilla Public License 2.0](LICENSE). See [scope and credits](NOTICE.md), [the licensing rationale](docs/KATER-LICENSE.md) and [Kater’s visual identity](docs/BRANDING.md).
