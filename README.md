# ![Kater](docs/images/kater.png)

**Kater is a free, open-source media client for Jellyfin, Audiobookshelf, live TV and your own files.**

**[Download Kater on the App Store](https://apps.apple.com/app/id6850197414)** for iPhone, iPad and Apple TV. Requires iOS 26, iPadOS 26 or tvOS 26 or later.

Resume a Jellyfin episode, listen to an audiobook or check what’s on live TV. Kater connects directly to your sources, with no ads, in-app analytics or Kater account.

[Build the native Mac app from source](#building-and-testing). Some screenshots below show development builds.

Connect your own files or a lawful source that permits third-party players. Kater supplies no movies, playable TV channels, subscriptions or credentials. The guide preview uses fictional listings.

Check permission for replay, simultaneous streams and offline copies separately. A server setting alone cannot establish those rights. We do not recommend sellers or host shared playlists.

## Get started

- **[Connect your first source](docs/GUIDE.md#connecting-the-first-source)** or explore the [device screenshots](https://player.kater.cloud/#devices).
- **[Build from source](#building-and-testing)** or [try two demo channels](CONTRIBUTING.md#play-two-demo-channels-locally) on a Mac or simulator without a server account.
- **[Help develop Kater](CONTRIBUTING.md)** with tests, translations or code. [Tell us where you got stuck](https://github.com/SebastianKater-Wegscheider/Kater/issues/new/choose).

Select **Watch → Custom → Releases** on GitHub to get notified about future releases.

[User guide](docs/GUIDE.md) · [App privacy](https://player.kater.cloud/app-privacy.html) · [Data flows](docs/PRIVACY.md) · [Support and rights reports](https://player.kater.cloud/support.html) · [Roadmap](ROADMAP.md) · [Design principles](MANIFESTO.md)

## Screenshots

<p align="center">
  <a href="docs/images/iphone-home.jpg"><img src="docs/images/iphone-home.jpg" width="20%" alt="Resume North Lake from the iPhone Home tab"></a>
  <a href="docs/images/apple-tv-home.jpg"><img src="docs/images/apple-tv-home.jpg" width="77%" alt="The same episode on Apple TV with Resume in focus"></a>
</p>

**Pick up where you left off.** Jellyfin keeps your position. Kater remembers audio and subtitle preferences, queues episodes and can hide spoilers. [Watching a series](docs/GUIDE.md#home-and-watching-a-series)

<p align="center">
  <a href="docs/images/mac-home.png"><img src="docs/images/mac-home.png" width="66%" alt="Home and Continue Watching alongside the Mac sidebar"></a>
  <a href="docs/images/ipad-live.png"><img src="docs/images/ipad-live.png" width="31%" alt="Live TV on iPad with groups beside the channel list"></a>
</p>

**Browse your libraries and TV channels.** Filter films and shows across Jellyfin servers or choose a channel group in the iPad sidebar. Each household profile has its own watchlist and preferences. [Profiles and library choices](docs/GUIDE.md#profiles-and-library-choices)

<p align="center">
  <a href="docs/images/iphone-live.jpg"><img src="docs/images/iphone-live.jpg" width="23%" alt="Live TV with channel groups and current programmes"></a>
  <a href="design/native/iphone-episode-menu-en.jpg"><img src="design/native/iphone-episode-menu-en.jpg" width="23%" alt="More beside Resume with actions for the current episode"></a>
  <a href="design/native/iphone-versions-en.jpg"><img src="design/native/iphone-versions-en.jpg" width="23%" alt="Compare two edits and select an original to download"></a>
  <a href="design/native/iphone-downloads.png"><img src="design/native/iphone-downloads.png" width="23%" alt="Paused and active transfers above a playable offline movie"></a>
</p>

**Take media offline.** Open [Downloads](design/DOWNLOADS.md) from Home or Library. When sources go offline, Home prioritizes verified copies and keeps reachable libraries available.

**Find a station or save an episode.** Live TV opens on channels. In portrait on iPhone, the station and controls sit [above and below the video](design/native/iphone-portrait.png). On a Jellyfin title page, use the download arrow beside Play or a specific episode. **More (…)** opens the watchlist, download and version choices. The synopsis and episodes stay together.

These are app captures with fictional media and original artwork. The iPhone menu and download examples use an isolated test library. Media titles can keep their original language when the interface is in English. [Design walkthroughs](design/FEATURE-JOURNEYS.md)

## What works today

The table describes the current source tree. Features and platforms can differ from the [App Store version](https://apps.apple.com/app/id6850197414).

| Source | What you can do |
| --- | --- |
| [Jellyfin](docs/GUIDE.md#jellyfin-quick-connect) | Connect with Quick Connect or credentials, resume playback and save permitted [original files](docs/GUIDE.md#jellyfin-downloads) on iPhone, iPad and Mac. |
| [Audiobookshelf](docs/GUIDE.md#audiobookshelf) | Experimental on iPhone, iPad, Mac and Apple TV. Stream books with chapters, a sleep timer and listening progress. Save permitted books for offline use on iPhone, iPad and Mac. |
| [Live TV](docs/GUIDE.md#live-tv-and-the-programme-guide) | Use M3U or Xtream independently of Jellyfin. Search stations, groups, versions and programmes. Open the guide or use catch-up where supported. |
| [Files and folders](docs/GUIDE.md#files-and-downloads) | Open local files and browse read-only SMB, NFSv3 or WebDAV libraries. The [build guide](#building-and-testing) explains which builds include SMB. |
| [Plex](docs/GUIDE.md#plex) and [Emby](docs/GUIDE.md#emby) | Experimental pairing and playback. Live account verification is still open. |

AVPlayer handles compatible media. The development and hybrid builds also include mpv for formats such as MKV. [Playback details](docs/BUILD-37.md) distinguish local playback, remuxing and server conversion. See [running a low-power server](docs/GUIDE.md#jellyfin-playback-on-a-low-power-server) for the trade-offs.

Contributors can [rebuild and replace native player libraries](docs/LGPL-BUILD.md#rebuild-two-support-libraries-and-compare-playback) in a private hybrid build and compare rendered frames and decoded audio against the original. The comparison runs locally with generated media. Distribution review and device checks remain open.

Optional integrations include [TMDB identification](docs/GUIDE.md#optional-file-identification) and [Trakt](docs/GUIDE.md#trakt). Use only authorised service access. [Service verification](docs/CANDIDATE.md) is in progress. Online subtitle search is disabled. Embedded tracks, local files and [previously saved subtitles](docs/GUIDE.md#online-subtitles) remain available.

Kater uses Trakt but is not endorsed or certified by Trakt. This product uses TMDB and the TMDB APIs but is not endorsed, certified, or otherwise approved by TMDB.

## Building and testing

The development projects target iOS and iPadOS 26, macOS 15 and tvOS 18 or later. The [compatibility guide](docs/OLDER-MOBILE.md) also describes a mobile build that pairs the compact iOS 15 interface with the current interface in one app. The distribution projects still target 26 on every platform. Older systems still need device testing. The full build requires Swift 6.4 or newer. We tested with Xcode 27.2 and Swift 6.4.2. Run these commands from a fresh clone on a Mac.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
scripts/build-mac.sh release
open .local/Kater.app
```

The first build downloads pinned dependencies. For iPhone, iPad and Apple TV, run `xcodegen generate --spec project.yml`, then open `Kater.xcodeproj`. Select `KaterMobile`, `KaterMac` or `KaterTV`. Run `scripts/test.sh` for the Swift tests.

- **Try it without an account.** [Browse a sample library](CONTRIBUTING.md#explore-the-app-without-an-account) or [play two generated TV channels](CONTRIBUTING.md#play-two-demo-channels-locally) on your Mac or a simulator. This AVPlayer build omits mpv and SMB.
- **Develop locally** with the standard project for mpv and SMB. It includes a GPL build of libmpv. Keep compiled development builds local.
- **Prepare a release candidate** with the [hybrid archive guide](docs/HYBRID-TESTFLIGHT.md). The default archive includes AVPlayer, mpv and SMB. It requires the [reviewed source build of the native player libraries](docs/NATIVE-FROM-SOURCE.md). The [local archive check](docs/LOCAL-APPLE-CHECKS.md) uses the separate [AVPlayer-only profile](docs/TESTFLIGHT.md).
- **Check a candidate** against the [test plan](ALPHA.md) and [hybrid release checklist](docs/HYBRID-TESTFLIGHT.md). See [release verification](https://github.com/SebastianKater-Wegscheider/Kater/issues/2) for the status of each platform.

## Feedback and contributions

Describe what you tried, the device and the result. Review the [playback report](docs/GUIDE.md#sharing-a-playback-report) before sharing it. Keep real media, credentials, server addresses and logs out of public issues. Follow [Security](SECURITY.md) for private reports.

[Contribution guide](CONTRIBUTING.md) · [Work board](https://github.com/users/SebastianKater-Wegscheider/projects/1) · [Milestones](https://github.com/SebastianKater-Wegscheider/Kater/milestones) · [Release process](docs/RELEASING.md) · [Design principles](MANIFESTO.md) · [Changes in builds 32–39](docs/ROADMAP-DELIVERY.md)

## Licence

Kater’s original code uses the [Mozilla Public License 2.0](LICENSE). Dependencies, artwork and marks have [separate terms](NOTICE.md).

[Download the source package for build 0.1.0 (44)](https://github.com/SebastianKater-Wegscheider/Kater/releases/download/v0.1.0-build.44/Kater-0.1.0-44-sources.tar.gz) (149 MiB). It includes Kater, mpv, FFmpeg and SMB sources, patches, licenses and build recipes. See the [checksums](https://github.com/SebastianKater-Wegscheider/Kater/releases/tag/v0.1.0-build.44) and [instructions for replacing the player libraries](https://github.com/SebastianKater-Wegscheider/Kater/blob/a7becee4ed26fd683215102ee8d74ca999742c3c/docs/RELINKING.md#source-only-archive). For a different build, [request the matching source](https://player.kater.cloud/support.html#licenses) with the version, build and platform.
