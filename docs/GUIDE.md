# Using Kater

[About Kater](../README.md) · [Mac setup](#try-it-on-mac) · [Jellyfin](#jellyfin-quick-connect) · [Playback settings](#jellyfin-playback-on-a-low-power-server) · [Live TV](#live-tv-and-the-programme-guide) · [Builds](#building-and-testing)

These instructions cover the private development build. The [AVPlayer-only project](TESTFLIGHT.md) omits mpv. The [hybrid project](LGPL-BUILD.md) builds its own copy of mpv and FFmpeg. Run all commands from the repository root.

## Try it on Mac

Use a Mac with macOS 26 or later and Xcode 26 or later for the layered icon. The local builds use Swift 6.3 or 6.4 and a macOS 26 or 27 SDK. From the repository root, run

```sh
scripts/install-mac.py
```

The installer builds a release, verifies its local signature, installs it in `~/Applications/Kater.app`, pins it to the Dock and opens it. Quit Kater before updating. To build without installing, run `scripts/build-mac.sh release`. Use `scripts/install-mac.py --built` to install that copy later.

This build is for the Mac that built it. It has no Developer ID signature, notarization or TestFlight approval. Build again from an earlier known-good checkout to roll back. By default, ad hoc signing can cause repeated Keychain prompts when the binary changes.

To reuse the same local signing identity, run `security find-identity -v -p codesigning` and choose your Apple Development certificate. Set its 40-character fingerprint once with `git config --local kater.macSigningIdentity "<fingerprint>"`. The setting stays in this checkout. Local builds and Mac snapshots use it. If you trust the newly signed app, choose **Always Allow** on the first macOS prompt for each saved connection. After certificate renewal, update the fingerprint. For builds outside Git, set `KATER_MAC_SIGN_IDENTITY` explicitly. Changing the signing identity or signing the finished app again with `-` can trigger another prompt.

To keep a known build, run `python3 scripts/snapshot-mac.py` from a clean Git checkout. It exports the committed app sources, builds in a temporary directory, verifies the signature and keeps the app and full Git revision in `.local/releases/<commit>/`. Existing snapshots stay untouched. Quit Kater before opening another snapshot. All versions use the same local account storage. Returning to an older app does not undo changes to saved data or server history.

## Connecting your first source

1. On first launch on Mac, choose **Connect Jellyfin**, enter the full server URL and choose **Continue**. Sign in with Quick Connect or a password. For live channels, choose **Set Up Live TV** and select **M3U playlist** or **Xtream Codes**. For M3U, paste the playlist URL. Add a separate XMLTV guide if the playlist doesn't advertise one. Use HTTPS where possible. HTTP exposes requests on the network.
2. Keep **Remember on this device** enabled to save the connection in Keychain and listings in encrypted local storage. Turn it off for a session-only test. Each source type has one connection slot.
3. On Home, choose **Resume** or start a channel directly. Star a channel to keep it on Home. Search covers movies, series, episodes, cast and crew, channels, and current and upcoming programmes. Choose a default under **Sources → Home & Search → Default Search Focus**. The guide uses the Mac's time zone. If a guide update fails, Kater keeps unexpired listings for matching channels. Choose **Retry guide** in Live TV to update them.
4. In **Library**, choose **Movies** or **TV Shows**. Choose a Jellyfin library or collection. Combine genre, year, minimum community rating and watch status in the filter menu. The sidebar on the Mac provides direct access to libraries and collections. Open a movie for its synopsis, or open a series and choose a season. Tap an episode to play it. The main button resumes the most recent unfinished episode or selects the first unwatched one. Specials follow the numbered seasons.
5. During playback, use **Audio & Subtitles** for Jellyfin track changes. New episodes can reuse the series’ last explicit track choice by language and role. A resumed item uses the server selection.
6. In **Manage Sources**, select a connection to refresh, replace or remove it. Removal clears local access and cached listings for that source. The app attempts to revoke the Jellyfin session when online. An offline server may still list the old session.

If a playing live channel loses its connection, Kater closes the old stream and tries once to reconnect. Use **Close** on iPhone or iPad, or **Cancel** on Mac or Apple TV, to stop that attempt. If the provider is busy, refuses access or no longer has the channel, Kater waits for you to take action. Switching channels closes the previous stream first.

On iPhone and iPad you can start with any of the three sources. With just Jellyfin connected, you can still explore the [sample guide](#live-tv-and-the-programme-guide).

<p align="center">
  <a href="images/iphone-welcome.jpg"><img src="images/iphone-welcome.jpg" width="30%" alt="Kater welcome screen with Jellyfin, M3U playlist and Xtream Codes options"></a>
  <a href="images/iphone-library.jpg"><img src="images/iphone-library.jpg" width="30%" alt="The Library tab after connecting a sample Jellyfin library"></a>
</p>

## Jellyfin Quick Connect

On the new device, choose **Jellyfin** or **Connect Jellyfin**, enter the server URL including any base path, choose **Continue**, set **Remember on this device** and select **Use Quick Connect**. Leave the six-digit code on screen.

On a device already signed in to that server, open **Manage Sources → Jellyfin → Authorize Another Device**. Check the account, enter the displayed code and choose **Authorize Device**. Only approve a sign-in you started. You can also use [Quick Connect in another Jellyfin client](https://jellyfin.org/docs/general/server/quick-connect/).

Each device gets its own session. For an expired code, request another one. If the server has disabled Quick Connect, use the username and password fields. When renewing a session, approve it with the original Jellyfin account to keep pending progress associated with the right viewer.

Quick Connect signs in to Jellyfin only. Automatic setup from iCloud is still pending. The [local configuration tests](../Tests/MediaCoreTests/ConfigurationTests.swift) exercise merging, conflicts and interrupted imports without moving credentials between devices.

## Home and watching a series

Kater preloads the Home artwork and a few upcoming posters as you scroll through Library. Reopening a title reuses available images. When an image is missing, a neutral background stays in place. Saved Jellyfin accounts can keep up to 14 first-screen images (4 MiB of image data) in an encrypted cache. Temporary connections keep artwork in memory only. Removing the saved account removes its artwork.

Under **Sources → Home & Search**, reorder the rows or turn off highlight rotation. New Movies, New TV Shows and Recently Added Episodes have separate rows. For You ranks unwatched titles by the genres in your watchlist and viewing history on this device. Empty rows disappear. The title logo comes from Jellyfin when available. The next highlight preloads its logo and backdrop. Logos, text fallbacks and two lines of episode details have reserved space so the rows below stay put. Accessibility sizes keep natural text height and pause rotation. Use a title’s context menu to manage the watchlist, play from the beginning or mark a movie or episode watched.

Home puts the most recent unfinished title first. Tap **Resume** to continue or the information button for details. Continue Watching keeps one entry per show. Up Next follows Jellyfin’s order, with a fallback based on watched episodes. Recently Added groups new episodes by series. Only shelves with content appear.

Open a movie or series for its backdrop, synopsis, rating, genres, cast and similar titles where Jellyfin supplies them. The **+** and checkmark on this page add and remove Jellyfin favourites for the current user. Saved movies and series appear under Watchlist on Home. Live channel stars remain local.

During the last 30 seconds or a marked outro, **Next Episode** goes straight to the following episode. At the end, choose Play Next Episode or Close. The queue crosses season boundaries and stops before specials. Playing specials separately stays within specials. A marked intro or outro also enables **Skip Intro** or **Skip Credits**. Use the inline player for these app actions on iPhone and iPad.

Under **Sources → Playback**, turn on automatic continuation if desired. The ten-second countdown starts after playback finishes and can be cancelled. It pauses outside the foreground and waits for manual selection with VoiceOver. Use this same screen to set the language, subtitle and bitrate preferences for this device. Explicit series choices and saved Jellyfin tracks take precedence over language defaults.

## Jellyfin playback on a low-power server

**Sources → Playback → Player** defaults to **Automatic (AVPlayer + MPV)**. Compatible MP4, M4V and MOV files use AVPlayer first. MPV opens supported MKV and WebM files directly and handles tracks such as DTS, TrueHD and embedded PGS subtitles. Jellyfin must allow Direct Play for that file. MPV requests VideoToolbox hardware decoding when available. Decoding still consumes device resources, especially if a codec requires software decoding. HLS uses AVPlayer. Continuous MPEG-TS uses MPV in automatic mode. Choose **AVPlayer only** to disable MPV on this device.

Under **Sources → Playback → Server Transcoding**, choose how much work this device can ask Jellyfin to do.

| Setting | What Kater requests |
| --- | --- |
| **Direct Play only** | Open the original file with the selected player. Stop before requesting HLS if the container or selected tracks require repackaging. |
| **Off** (default) | Play a compatible file directly or copy its video and audio into an HLS stream. Jellyfin can still use CPU, network and temporary storage to package the stream. |
| **Audio Only** | Keep the original video and allow Jellyfin to convert incompatible audio to AAC. |
| **When Needed** | Allow video conversion for unsupported codecs or a selected bitrate limit. The streaming quality picker appears here. |

Kater compares the files Jellyfin lists for the same title before opening video. It prefers a directly playable file with matching audio language and role, followed by a stream that copies both tracks. It treats missing runtimes, a difference of more than one second or different recognised cut labels as ambiguous. Equal durations cannot prove that two edits are identical. When resuming an ambiguous title without a saved file, choose the file and either start over or confirm the position. Kater remembers the last successfully opened file on this device. Use **More → Playback Info → Versions** to switch, or **Choose Audio** when the preferred language needs conversion.

The HLS copy path uses H.264 or HEVC video and AAC, AC-3 or E-AC-3 audio. Direct MP4/M4V and MOV also check device support for MPEG-4 video and ALAC. Other candidates include FLAC and hardware-decoded AV1 in MP4, plus ProRes and 16- or 24-bit little-endian PCM in MOV. The container, profile and actual device matter. These additional codecs do not extend the HLS copy list. Kater has no local transcoder. The server settings and other clients are unaffected.

MPV reads embedded subtitles from the file. The app can also load text subtitles from Jellyfin. Image subtitles that require server burn-in remain unavailable. **Playback Info** shows the selected player, playback path, tracks, buffer and chapters. Decoder or dropped-frame information depends on the player. When scrubbing, Kater uses Jellyfin trickplay images or chapter pictures where available. Under **Sources → Playback**, enable temporary subtitles for short backward jumps without changing the saved subtitle track.

## Live TV and the programme guide

[![Sample Guide on Mac showing six fictional channels and the programme timeline](images/mac-guide.png)](images/mac-guide.png)

The sample schedule lets you try time navigation and search without a live provider. These channels have no streams.

On iPhone, iPad and Mac, use **Live TV → Refresh** to reload channels and the programme guide. Search live channels by name, group or a combination of words in any order. When there are more than 16 groups, the group selector opens a searchable list with channel counts. Stepping through stations keeps the order of your filtered list. A fresh guide stays available across launches until its next update is due. Larger guides are read incrementally and saved in compressed blocks inside the encrypted cache.

When an Xtream account allows one stream and offers both MPEG-TS and HLS, Kater chooses MPEG-TS. MPV receives the original bytes without re-encoding or local segmentation. Playback waits for a video frame. If decoding fails at startup, Kater can try the same station via advertised HLS or use the local AVPlayer relay. The AVPlayer-only setting uses the relay for MPEG-TS. Kater stops the previous stream before requesting another one. If the provider still counts the recently closed connection, Kater rechecks availability for up to 25 seconds. An occupied account on first tune still reports the conflict immediately.

Quick channel steps update the pending station immediately and tune after 95 ms without further input while playback is running. Direct picks start immediately. **More** offers live seeking within the current stream’s seekable range, including the programme start when the guide and stream clock match. The optional extended MPEG-TS history keeps roughly one minute in memory, subject to segment size and bitrate. HLS history depends on the provider. Closing the stream discards the buffer.

## Watching on iPhone and iPad

**Change episodes.** Start a Jellyfin episode. Tap the list button over the video to see the current season. Use the season picker to jump to another season or specials, then tap an episode. A saved position takes precedence when available. Tap the playing episode to dismiss the list.

**Explore the schedule.** In Live TV, choose a group or filter to favourites, then open **TV Guide**. Swipe across the grid or use the arrows to move through the schedule. Tap the date to jump ahead or **Now** to return. The list button shows the same time range as an agenda. Larger accessibility sizes use this layout automatically. Search covers channels and programme titles across the downloaded schedule, up to 48 hours. The provider determines the available listings, artwork and descriptions.

Tap a programme for its details. **Watch live** is available while it airs. Tapping the station name plays the live channel even when guide data is missing. During playback, the list button lets you search and switch within the channel list you started from. Closing playback brings you back to the guide.

With only Jellyfin connected, open **Live TV → Preview TV Guide** for a read-only sample schedule. Its stations have no streams, make no network requests and never enter your library.

Open **Search** to find both channels and titles. With larger accessibility text, Home puts the play button ahead of the episode details. In Live TV use **Favourites only** to narrow the guide. The current page stays visible as the stream opens. A small progress indicator with a cancel button appears for slower starts. Tap the picture to show or hide all controls together. Use the speech bubble to change audio or subtitles directly over the video. A checkmark shows the active track. Double-tap or pinch to change the video fit. The More menu offers speed and Picture in Picture when available. Closing playback returns you to the page you opened it from.

Leaving the app during playback can keep the sound going. Pausing an episode keeps it paused. Use **Close** to end playback and release the live stream. The system media controls can show the title and programme or episode on your Lock Screen or another display. During an episode you can skip ten seconds or scrub. During live TV you can step through the channel list you started from.

The [iOS playback checks](SIMULATORS.md#background-playback-and-carplay) cover the player and CarPlay menu logic in Simulator. The app has no CarPlay entitlements yet. A supported display, vehicle permissions and on-device checks are still needed.

## Watching on Apple TV

Open **Live TV → TV Guide**. Move up and down to select a channel. Move left or right to shift the timeline by two hours. Select plays the live channel. Press Back to return to the guide. During an episode, use the list button to browse seasons and episodes.

## Mac keyboard controls

| Task | Shortcut |
| --- | --- |
| Open Home, Library or Live TV | ⌘1, ⌘2 or ⌘3 |
| Focus the search field | ⌘F |
| Open a separate player window or dock it again | ⇧⌘P |
| Toggle the floating Mini Player | ⇧⌘M |
| Pause or resume | Space |
| Jump back or forward ten seconds in Jellyfin | ← or → |
| Previous or next live channel in the current list | ↑ or ↓ |
| Toggle full screen | F |
| Close playback | Esc |

Press a seek key several times to jump further. The position appears briefly over the picture, including while paused. To step through favourites only, start a channel from the Favourites filter. Closing playback returns you to the guide with the selected station in view.

## If playback stops syncing

With **Remember on this device** enabled, Kater saves pending positions in a separate encrypted file. If Jellyfin goes offline, keep watching live TV. Kater checks for pending updates on launch, on returning to the app and every 30 seconds while active and idle. For an expired login, choose **Sign In Again**. Enter the password for the displayed server and user. This preserves the existing storage choice and series language preferences. If another device has changed the position, **Home** offers both times. Choose **This Mac** to send the local position or **Jellyfin** to keep the server's version.

A session-only connection loses unsynced positions at quit. Removing Jellyfin deletes pending positions too. A forced exit can lose playback since the last saved checkpoint. A running player sends updates every ten seconds and on a change between playing and paused.

## Building and testing

Run `scripts/test.sh` for offline tests. See [playback checks](PLAYBACK.md) for the isolated integration environment, measurements and known gaps.

The Swift package requires Swift 6.3 or later and pins [MPVUI 0.11.0](https://github.com/LePips/MPVUI/tree/0.11.0). SwiftPM downloads its binary framework on the first build. The [dependency manifest](https://github.com/LePips/MPVUI/blob/0.11.0/Package.swift) identifies this build as Libmpv-GPL. Use this build for local development. See the [TestFlight configurations](TESTFLIGHT.md) and [player licensing review](PLAYER-LICENSES.md) for distribution work.

The shared MPVPlayback target provides the MPV surface on all three platforms. For AVPlayer, the Mac app uses AVPlayerView. iOS and iPadOS use AVPlayerLayer with a single SwiftUI overlay, AVRoutePickerView and AVPictureInPictureController. tvOS uses AVPlayerViewController. With XcodeGen 2.49 and full Xcode configured, run `xcodegen generate` and open `Kater.xcodeproj`. Generated files stay local. Select KaterMac, KaterMobile or KaterTV. KaterMac includes CoreTests. KaterMobile and KaterTV include UI tests for disposable simulators. Deployment version 26 is provisional. A Personal Team build launched on [an iPhone 16](PLAYBACK.md#build-8-on-a-physical-iphone). Physical Apple TV and distribution signing are still pending.

See [the simulator guide](SIMULATORS.md) to reproduce an iPhone to Apple TV handoff, check channel changes and run touch and remote tests. For local release builds of all three targets, run `python3 scripts/snapshot-mac.py --simulators` from a clean checkout before saving a Mac-only snapshot of that commit. Run [`python3 scripts/open-simulator.py phone`](SIMULATORS.md#open-a-release-in-simulator) to open the saved release. Use `pad` for iPad or `tv` for Apple TV. Keep the top-level `Kater.app` for Mac.

## Sharing a playback report

On Mac, choose **Help → Playback Report** while the issue is visible. On iPhone, iPad and Apple TV, open **Manage Sources → Playback Report** or use the button on a playback error. Review the snapshot. **Copy Report** is available on Mac, iPhone and iPad. On iPhone and iPad the copy stays on that device and expires after five minutes. Apple TV displays the report for transcription. The app includes the build, OS, source types, playback method and general error messages. It sends nothing. Add what you tried, what happened and whether it repeats. Leave out passwords, account names, server addresses, stream URLs, access tokens and unedited logs. The app sends no analytics. There is no public release yet.
