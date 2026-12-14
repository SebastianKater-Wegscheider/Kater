# Player

A native Swift player for a Jellyfin library and live TV. Build 14 plays Jellyfin video and audio without server transcoding by default. This is a private development build. The [manifesto](MANIFESTO.md) and [alpha criteria](ALPHA.md) describe the rest of the product.

## Try it on Mac

Use a Mac with macOS 26 or later. The local builds use Swift 6.3 or 6.4 and a macOS 26 or 27 SDK. From the repository root, run

```sh
scripts/build-mac.sh release
open .local/Player.app
```

The script verifies the local signature. This build is for the Mac that built it. It has no Developer ID signature, notarization or TestFlight approval. Build again from an earlier known-good checkout to roll back. Quit Player before replacing it. By default, ad hoc signing can cause repeated Keychain prompts when the binary changes.

To reuse the same local signing identity, run `security find-identity -v -p codesigning` and choose your Apple Development certificate. Set its 40-character fingerprint once with `git config --local kater.macSigningIdentity "<fingerprint>"`. The setting stays in this checkout. Local builds and Mac snapshots use it. If you trust the newly signed app, choose **Always Allow** on the first macOS prompt for each saved connection. After certificate renewal, update the fingerprint. For builds outside Git, set `KATER_MAC_SIGN_IDENTITY` explicitly. Changing the signing identity or signing the finished app again with `-` can trigger another prompt.

To keep a known build, run `python3 scripts/snapshot-mac.py` from a clean Git checkout. It exports the committed app sources, builds in a temporary directory, verifies the signature and keeps the app and full Git revision in `.local/releases/<commit>/`. Existing snapshots stay untouched. Quit Player before opening another snapshot. All versions use the same local account storage. Returning to an older app does not undo changes to saved data or server history.

1. Choose **Jellyfin**, **M3U playlist** or **Xtream Codes**. Enter the complete server URL, including any base path. For M3U, paste the playlist URL. Add a separate XMLTV guide if the playlist doesn't advertise one. Use HTTPS where possible. HTTP exposes requests on the network.
2. Keep **Remember on this device** enabled to save the connection in Keychain and listings in encrypted local storage. Turn it off for a session-only test. Each source type has one connection slot.
3. On Home, choose **Resume** or start a channel directly. Star a channel to keep it on Home. Search covers movies, series, episodes, cast and crew, channels, and current and upcoming programmes. Choose a default under **Sources → Home & Search → Default Search Focus**. The guide uses the Mac's time zone. If a guide update fails, Player keeps unexpired listings for matching channels. Choose **Retry guide** in Live TV to update them.
4. In **Library**, choose **Movies** or **TV Shows**. Choose a Jellyfin library or collection. Combine genre, year, minimum community rating and watch status in the filter menu. The sidebar on the Mac provides direct access to libraries and collections. Open a movie for its synopsis, or open a series and choose a season. Tap an episode to play it. The main button resumes the most recent unfinished episode or selects the first unwatched one. Specials follow the numbered seasons.
5. During playback, use **Audio & Subtitles** for Jellyfin track changes. New episodes can reuse the series’ last explicit track choice by language and role. A resumed item uses the server selection.
6. In **Manage Sources**, select a connection to refresh, replace or remove it. Removal clears local access and cached listings for that source. The app attempts to revoke the Jellyfin session when online. An offline server may still list the old session.

If a playing live channel loses its connection, Player closes the old stream and tries once to reconnect. Use **Close** on iPhone or iPad, or **Cancel** on Mac or Apple TV, to stop that attempt. If the provider is busy, refuses access or no longer has the channel, Player waits for you to take action. Switching channels closes the previous stream first.

## Home and watching a series

Player preloads the Home artwork and a few upcoming posters as you scroll through Library. Reopening a title reuses available images. When an image is missing, a neutral background stays in place. Saved Jellyfin accounts can keep up to 14 first-screen images (4 MiB of image data) in an encrypted cache. Temporary connections keep artwork in memory only. Removing the saved account removes its artwork.

Under **Sources → Home & Search**, reorder the rows or turn off highlight rotation. New Movies, New TV Shows and Recently Added Episodes have separate rows. For You ranks unwatched titles by the genres in your watchlist and viewing history on this device. Empty rows disappear. The title logo comes from Jellyfin when available. The next highlight preloads its logo and backdrop. Logos, text fallbacks and two lines of episode details have reserved space so the rows below stay put. Accessibility sizes keep natural text height and pause rotation. Use a title’s context menu to manage the watchlist, play from the beginning or mark a movie or episode watched.

Home puts the most recent unfinished title first. Tap **Resume** to continue or the information button for details. Continue Watching keeps one entry per show. Up Next follows Jellyfin’s order, with a fallback based on watched episodes. Recently Added groups new episodes by series. Only shelves with content appear.

Open a movie or series for its backdrop, synopsis, rating, genres, cast and similar titles where Jellyfin supplies them. The **+** and checkmark on this page add and remove Jellyfin favourites for the current user. Saved movies and series appear under Watchlist on Home. Live channel stars remain local.

During the last 30 seconds or a marked outro, **Next Episode** goes straight to the following episode. At the end, choose Play Next Episode or Close. The queue crosses season boundaries and stops before specials. Playing specials separately stays within specials. A marked intro or outro also enables **Skip Intro** or **Skip Credits**. Use the inline player for these app actions on iPhone and iPad.

Under **Sources → Playback**, turn on automatic continuation if desired. The ten-second countdown starts after playback finishes and can be cancelled. It pauses outside the foreground and waits for manual selection with VoiceOver. Use this same screen to set the language, subtitle and bitrate preferences for this device. Explicit series choices and saved Jellyfin tracks take precedence over language defaults.

## Jellyfin playback on a low-power server

Under **Sources → Playback → Server Transcoding**, choose how much work this device can ask Jellyfin to do.

| Setting | What Player requests |
| --- | --- |
| **Off** (default) | Play a compatible file directly or copy its video and audio into an HLS stream. Jellyfin can still use CPU, network and temporary storage to package the stream. |
| **Audio Only** | Keep the original video and allow Jellyfin to convert incompatible audio to AAC. |
| **When Needed** | Allow video conversion for unsupported codecs or a selected bitrate limit. The streaming quality picker appears here. |

With transcoding off, Player looks for H.264 or HEVC video and AAC, AC-3 or E-AC-3 audio. If an automatic selection points to an incompatible track, Player first looks for a compatible version in the same language and role. Use **Choose Audio** to select another available language yourself. Some files have no compatible tracks. The server settings and other clients are unaffected.

Text subtitles load separately. Toggling them keeps the current video open. Image-based subtitles that require burning text into the picture are unavailable. The playback report distinguishes direct play, copied streams and conversion.

## Watching on iPhone and iPad

**Change episodes.** Start a Jellyfin episode. Tap the list button over the video to see the current season. Use the season picker to jump to another season or specials, then tap an episode. A saved position takes precedence when available. Tap the playing episode to dismiss the list.

**Explore the schedule.** In Live TV, choose a group or filter to favourites, then open **TV Guide**. Swipe across the grid or use the arrows to move through the schedule. Tap the date to jump ahead or **Now** to return. The list button shows the same time range as an agenda. Larger accessibility sizes use this layout automatically. Search covers channels and programme titles across the downloaded schedule, up to 48 hours. The provider determines the available listings, artwork and descriptions.

Tap a programme for its details. **Watch live** is available while it airs. Tapping the station name plays the live channel even when guide data is missing. During playback, the list button lets you search and switch within the channel list you started from. Closing playback brings you back to the guide.

With only Jellyfin connected, open **Live TV → Preview TV Guide** for a read-only sample schedule. Its stations have no streams, make no network requests and never enter your library.

Open **Search** to find both channels and titles. With larger accessibility text, Home puts the play button ahead of the episode details. In Live TV use **Favourites only** to narrow the guide. The current page stays visible as the stream opens. A small progress indicator with a cancel button appears for slower starts. Tap the picture to show or hide all controls together. Use the speech bubble to change audio or subtitles directly over the video. A checkmark shows the active track. Double-tap or pinch to change the video fit. The More menu offers speed and Picture in Picture when available. Closing playback returns you to the page you opened it from.

Leaving the app during playback can keep the sound going. Pausing an episode keeps it paused. Use **Close** to end playback and release the live stream. The system media controls can show the title and programme or episode on your Lock Screen or another display. During an episode you can skip ten seconds or scrub. During live TV you can step through the channel list you started from.

The [iOS playback checks](docs/SIMULATORS.md#background-playback-and-carplay) cover the player and CarPlay menu logic in Simulator. The app has no CarPlay entitlements yet. A supported display, vehicle permissions and on-device checks are still needed.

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

With **Remember on this device** enabled, Player saves pending positions in a separate encrypted file. If Jellyfin goes offline, keep watching live TV. Player checks for pending updates on launch, on returning to the app and every 30 seconds while active and idle. For an expired login, choose **Sign In Again**. Enter the password for the displayed server and user. This preserves the existing storage choice and series language preferences. If another device has changed the position, **Home** offers both times. Choose **This Mac** to send the local position or **Jellyfin** to keep the server's version.

A session-only connection loses unsynced positions at quit. Removing Jellyfin deletes pending positions too. A forced exit can lose playback since the last saved checkpoint. A running player sends updates every ten seconds and on a change between playing and paused.

## Building and testing

Run `scripts/test.sh` for offline tests. See [playback checks](docs/PLAYBACK.md) for the isolated integration environment, measurements and known gaps.

The Swift package contains the shared MediaCore library, the app and a local playback probe. There are no external Swift package dependencies. The Mac app uses AVPlayerView. iOS and iPadOS use AVPlayerLayer with a single SwiftUI overlay, AVRoutePickerView and AVPictureInPictureController. tvOS uses AVPlayerViewController. With XcodeGen 2.49 and full Xcode configured, run `xcodegen generate` and open `Player.xcodeproj`. Generated files stay local. Select PlayerMac, PlayerMobile or PlayerTV. PlayerMac includes CoreTests. PlayerMobile and PlayerTV include UI tests for disposable simulators. Deployment version 26 is provisional. A Personal Team build launched on [an iPhone 16](docs/PLAYBACK.md#build-8-on-a-physical-iphone). Physical Apple TV and distribution signing are still pending.

See [the simulator guide](docs/SIMULATORS.md) to reproduce an iPhone to Apple TV handoff, check channel changes and run touch and remote tests. For local release builds of all three targets, run `python3 scripts/snapshot-mac.py --simulators` from a clean checkout before saving a Mac-only snapshot of that commit. Run [`python3 scripts/open-simulator.py phone`](docs/SIMULATORS.md#open-a-release-in-simulator) to open the saved release. Use `pad` for iPad or `tv` for Apple TV. Keep the top-level `Player.app` for Mac.

On Mac, choose **Help → Playback Report** while the issue is visible. On iPhone, iPad and Apple TV, open **Manage Sources → Playback Report** or use the button on a playback error. Review the snapshot. **Copy Report** is available on Mac, iPhone and iPad. On iPhone and iPad the copy stays on that device and expires after five minutes. Apple TV displays the report for transcription. The app includes the build, OS, source types, playback method and general error messages. It sends nothing. Add what you tried, what happened and whether it repeats. Leave out passwords, account names, server addresses, stream URLs, access tokens and unedited logs. The app sends no analytics. There is no public release yet.

To regenerate the [app icons](https://developer.apple.com/documentation/Xcode/configuring-your-app-icon) and [Apple TV assets](https://developer.apple.com/library/archive/documentation/Xcode/Reference/xcode_ref-Asset_Catalog_Format/BrandAssetsType.html) from the original Swift drawing, run the following commands.

```sh
swift scripts/icon.swift .local/Player.iconset
iconutil -c icns .local/Player.iconset -o Config/Player.icns
swift scripts/icon.swift --assets
```
