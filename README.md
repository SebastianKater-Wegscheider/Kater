# ![Kater](docs/images/kater.png)

**A free, open-source player for Jellyfin and live TV on iPhone, iPad, Mac and Apple TV.** Connect your own server or playlist. No Kater account, tracking or ads of our own.

[Using Kater](docs/GUIDE.md) · [Build it](#building-and-testing) · [Manifesto](MANIFESTO.md) · [Roadmap (German)](ROADMAP.md)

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

## What we’re building

**0.1.0 (29) · Private development build.** No public TestFlight or App Store release yet.

- **Jellyfin** remembers where you stopped. Kater uses language and track roles to match your audio and subtitle choices across episodes.
- **Live TV** works independently of Jellyfin. Connect an M3U playlist or Xtream account, add an XMLTV guide and save favourite channels.
- **Playback** defaults to keeping video and audio in their original formats. Kater can use AVPlayer for a compatible MP4 and mpv for an MKV. This helps a small home server keep up. Jellyfin may still repackage streams. [Direct Play only](docs/GUIDE.md#jellyfin-playback-on-a-low-power-server) rules that out too.

We started with a Swift player for a single Jellyfin library. Today you can connect one Jellyfin account, one M3U playlist and one Xtream account side by side. Our goal is a single search, watchlist and viewing history across all your sources. [Multiple connections, Emby and Plex](ROADMAP.md) are on the roadmap.

## Building and testing

Kater is a native Swift and SwiftUI app for iOS, iPadOS, macOS and tvOS 26 or later. To build it, use a Mac with full Xcode, Swift 6.3 or later and XcodeGen.

```sh
scripts/build-mac.sh release
open .local/Kater.app
```

For all three targets, run `xcodegen generate --spec project.yml`, open `Kater.xcodeproj` and choose `KaterMobile`, `KaterMac` or `KaterTV`. Run `scripts/test.sh` for offline tests.

The [development project](project.yml) pulls in a GPL build of libmpv. We have separate [AVPlayer-only](docs/TESTFLIGHT.md) and [hybrid](docs/LGPL-BUILD.md) projects for TestFlight preparation. The hybrid archives passed local checks on all three platforms. We still need distribution signing, hardware tests and [third-party licence checks](docs/PLAYER-LICENSES.md).

## Helping out

Try the [alpha scenario](ALPHA.md) with your own sources. Tell us where you lost your place, what you expected and whether it happens again. A [playback report](docs/GUIDE.md#sharing-a-playback-report) helps. Leave out account details, server addresses, stream URLs and tokens.

## Licence

Kater’s own source code uses the [Mozilla Public License 2.0](LICENSE). See [scope and credits](NOTICE.md), [why we chose the MPL](docs/KATER-LICENSE.md) and [Kater’s visual identity](docs/BRANDING.md).
