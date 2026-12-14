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

**0.1.0 (29) · Private development build.** No public TestFlight or App Store release yet.

- **Jellyfin** stores playback progress. Kater uses language and track roles to preserve audio and subtitle preferences across episodes.
- **Live TV** works independently of Jellyfin. An M3U playlist or Xtream account provides channels, with support for XMLTV schedules and favourites.
- **Playback** uses AVPlayer or mpv to play compatible files locally, reducing the load on small home servers. By default, Jellyfin may repackage streams without re-encoding audio or video. [Direct Play only](docs/GUIDE.md#jellyfin-playback-on-a-low-power-server) also prevents repackaging.

Kater began as a Swift player for a single Jellyfin library. It now supports one Jellyfin account, one M3U playlist and one Xtream account side by side. The [goal](MANIFESTO.md) is a single search, watchlist and viewing history across all connected sources. [Multiple connections, Emby and Plex](ROADMAP.md) are on the roadmap.

## Building and testing

Kater is a native Swift and SwiftUI app for iOS, iPadOS, macOS and tvOS 26 or later. To build it, use a Mac with full Xcode, Swift 6.3 or later and XcodeGen.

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
