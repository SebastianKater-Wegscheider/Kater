# ![Kater](docs/images/kater.png)

**Kater is a free, open-source media player for iPhone, iPad, Mac and Apple TV.**

**[Download Kater on the App Store](https://apps.apple.com/app/id6850197414)** for iPhone, iPad and Apple TV. Requires iOS 26, iPadOS 26 or tvOS 26 or later.

Resume a Jellyfin episode, continue an audiobook, watch live TV or play your own files. [Kater Test](#inside-kater-test) adds music libraries, discovery and optional media requests. Kater connects directly to your sources, with no ads, in-app analytics or Kater account.

[See what’s new in Kater Test](#inside-kater-test) · [Build the native Mac app from source](#building-and-testing)

Connect your own files or a lawful source that permits third-party players. You bring the media, subscriptions and credentials. The guide preview uses fictional listings.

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

## Inside Kater Test

**[Kater Test](docs/KATER-TEST.md) is a private development build.** The 0.1.4 builds explore the [0.2.0 roadmap](ROADMAP.md). They install alongside the App Store app and keep their own accounts, settings and downloads. The features below describe this development work. Availability in the store varies by version and platform.

<p align="center">
  <a href="design/native/personal-mixed.png"><img src="design/native/personal-mixed.png" width="23%" alt="Home with Continue Watching, an audiobook with time left and a film recommendation"></a>
  <a href="design/native/compact-albums.png"><img src="design/native/compact-albums.png" width="23%" alt="Music with recent albums, playlists and artists"></a>
  <a href="design/native/media-rows-top.png"><img src="design/native/media-rows-top.png" width="23%" alt="Library search for Harbour Lights with separate rows for films and series"></a>
  <a href="design/native/music-iphone-player.png"><img src="design/native/music-iphone-player.png" width="23%" alt="Now Playing with album artwork, playback controls and Playing Next"></a>
</p>

*Home, Music, Search and Now Playing on iPhone, using fictional libraries in English and German.*

### Find something to play

On an iPhone with a mixed collection, **Home**, **Library**, **Live TV** and **Music** sit beside a separate **Search** button. With a music library alone, Home, Library and Search cover the whole collection. Choose a starting tab for each profile or reopen the last one you used.

- **Home** brings together widescreen previews for unfinished videos, a book cover with time left, recent music and suggestions from your collection. Jump straight to all audiobooks or a favourite channel.
- **Library** puts new movies, shows and audiobooks on equal footing. Open the full collection from its heading. Downloads and personal files stay within reach.
- **Live TV** lets you return to your station and place in the programme guide. On Apple TV, use the remote to move between stations and time slots.
- **Search** doubles as Discover. Browse suggestions before typing. Search across sources or narrow the results to a media type. Each matching group gets a horizontal row on iPhone. Empty groups disappear.
- **[Saved for Later](design/FIND-AND-SAVE.md)** keeps private bookmarks on this device for the current profile. Save a film, episode, recording, channel, programme or music collection. Removing a bookmark leaves the original and the server's watchlist untouched.

### Set up another device

Each household member can use a separate profile. With [optional iCloud sync](design/ICLOUD-SYNC.md), choose a profile and review which sources, preferences, favourite channels and library choices to bring over. You can also sync playback positions for matching files. Sign in to your media sources on the new device. Passwords, PINs and downloads stay on the original device. Switching Apple Accounts pauses sync until you review the connection again.

### Listen to music

Connect [DroppedNeedle or Navidrome](docs/PERSONAL-MUSIC.md) through OpenSubsonic. Either can be your only source. Browse artists, albums, discs and playlists. When two libraries carry the same recording, [choose which one to play](design/SONG-SOURCES.md). Live performances and other editions stay separate.

- Online playback uses the server’s quality by default. Local Kater Test builds can opt into a DroppedNeedle bitrate limit. The player can start while the server is encoding and prepares one upcoming track. [Server setup and limits](docs/MUSIC-PROVIDERS.md#online-playback) explain which conversions are needed.
- Expand the mini-player to **Now Playing**. Reorder [Playing Next](design/PLAYING-NEXT.md), shuffle, repeat or return to an earlier song. A book keeps its own chapter and position when you switch back to music.
- [Favourite songs and edit playlists](docs/PERSONAL-MUSIC.md#favourite-songs-and-playlists-in-kater-test) on a connected server that allows changes. Neither action requests new music.
- [Save authorised albums and playlists offline](design/DOWNLOADED-MUSIC.md) on iPhone, iPad and Mac. Resume interrupted saves and play verified originals. Music on Apple TV is streaming only.
- On supported setups, use [CarPlay, Siri and Shortcuts](design/LISTENING-ON-THE-GO.md) to start an album or playlist or continue an audiobook. The car shares the phone's playback session. [Plain or timed lyrics](design/SONG-LYRICS.md) require a supported library and permission to display the text.

### Discover and request missing titles

**Start with your own library.** A separate request account is optional. Choose a wider catalogue explicitly to send a search there. For example, an empty music library can still explore an artist's releases once the DroppedNeedle catalogue is connected.

| What you want | Where to request it | Where it plays |
| --- | --- | --- |
| A song or album | [DroppedNeedle catalogue](docs/PERSONAL-MUSIC.md#optional-catalogue-in-kater-test) with separate device approval | The chosen DroppedNeedle or Navidrome library |
| A film or selected missing seasons | [Seerr](docs/PERSONAL-SERVICES.md) with a personal login | The paired Jellyfin library, one accessible episode at a time |
| A particular audiobook recording | [ReadMeABook](docs/PERSONAL-SERVICES.md) with a personal token | The paired Audiobookshelf library, with a choice if another edition arrives |

In the connected music catalogue, [choose a song to listen](design/PLAY-WHEN-READY.md) or open an album and choose **Play Album**. Kater checks your libraries first. DroppedNeedle can also stream a missing recording through a configured, authorised streaming source. Opening a result never submits a request.

If the title needs importing, choose **Send Request** to follow it later or **Request & Play** to wait on this page for up to two minutes. **Stop Waiting** or leaving the page prevents a later automatic start. The server keeps the request. A download service alone cannot provide instant playback.

Check the account and version before confirming. A server may begin processing immediately. Follow progress in **My Requests**. If the service has finished but the library is still indexing, check again later. Kater offers playback when the selected library can open the item. These [optional services](docs/OPTIONAL-SERVICES.md) have separate permissions and distribution requirements.

## What works today

The table describes the current source tree. Features and platforms can differ from the [App Store version](https://apps.apple.com/app/id6850197414).

| Source | What you can do |
| --- | --- |
| [Jellyfin](docs/GUIDE.md#jellyfin-quick-connect) | Connect with Quick Connect or credentials, resume playback and save permitted [original files](docs/GUIDE.md#jellyfin-downloads) on iPhone, iPad and Mac. |
| [DroppedNeedle and Navidrome](docs/PERSONAL-MUSIC.md) | Browse and stream a personal music library through OpenSubsonic in the development build. [Wider discovery and requests](#discover-and-request-missing-titles) need a separate connection in Kater Test. |
| [Audiobookshelf](docs/GUIDE.md#audiobookshelf) | Experimental on iPhone, iPad, Mac and Apple TV. Stream books with chapters, a sleep timer and listening progress. Save permitted books for offline use on iPhone, iPad and Mac. |
| [Live TV](docs/GUIDE.md#live-tv-and-the-programme-guide) | Use M3U or Xtream independently of Jellyfin. Search stations, groups, versions and programmes. Open the guide or use catch-up where supported. |
| [Files and folders](docs/GUIDE.md#files-and-downloads) | Open local files and browse read-only SMB, NFSv3 or WebDAV libraries. The [build guide](#building-and-testing) explains which builds include SMB. |
| [Plex](docs/GUIDE.md#plex) and [Emby](docs/GUIDE.md#emby) | Experimental pairing and playback. Live account verification is still open. |

AVPlayer handles compatible media. The development and hybrid builds also include mpv for formats such as MKV. [Playback details](docs/BUILD-37.md) distinguish local playback, remuxing and server conversion. See [running a low-power server](docs/GUIDE.md#jellyfin-playback-on-a-low-power-server) for the trade-offs.

Contributors can [rebuild and replace native player libraries](docs/LGPL-BUILD.md#rebuild-two-support-libraries-and-compare-playback) in a private hybrid build and compare rendered frames and decoded audio against the original. The comparison runs locally with generated media. Distribution review and device checks remain open.

Optional integrations include [TMDB identification](docs/GUIDE.md#optional-file-identification) and [Trakt](docs/GUIDE.md#trakt). Use only authorised service access. [Service verification](docs/CANDIDATE.md) is in progress. Online subtitle search is disabled. Embedded tracks, local files and [previously saved subtitles](docs/GUIDE.md#online-subtitles) remain available.

Kater uses Trakt but is not endorsed or certified by Trakt. This product uses TMDB and the TMDB APIs but is not endorsed, certified, or otherwise approved by TMDB.

## Building and testing

The current project builds **0.1.4 (59)**. Check the [App Store listing](https://apps.apple.com/app/id6850197414) for the version available on your device. The [release checklist](docs/RELEASING.md) explains how to match each build to its sources.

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
