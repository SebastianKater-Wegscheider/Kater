# Using Kater

[About Kater](../README.md) · [Mac setup](#try-it-on-mac) · [Jellyfin](#jellyfin-quick-connect) · [Playback settings](#jellyfin-playback-on-a-low-power-server) · [Live TV](#live-tv-and-the-programme-guide) · [Builds](#building-and-testing)

These instructions cover Kater **0.1.4 (58)** from source. The [AVPlayer-only project](TESTFLIGHT.md) omits mpv. The [hybrid project](LGPL-BUILD.md) builds its own copy of mpv and FFmpeg. Run all commands from the repository root.

## Personal test devices

To keep Kater on the App Store update path, use [Kater Test](KATER-TEST.md) on iPhone, iPad, Apple TV and Mac. It has a separate icon and library. Configuring Kater Test disables the standalone Mac installer below in that checkout.

## Try it on Mac

The [development build](OLDER-MOBILE.md#mac-and-apple-tv) targets macOS 15 or later. The distribution build still requires macOS 26. The [source build](../README.md#building-and-testing) runs directly from the checkout. To install a local copy, use the installer below. From the repository root, run

```sh
scripts/install-mac.py
```

The installer builds a release, verifies its local signature, installs it in `~/Applications/Kater.app`, pins it to the Dock and opens it. Quit Kater before updating. To build without installing, run `scripts/build-mac.sh release`. Use `scripts/install-mac.py --built` to install that copy later.

This build is for the Mac that built it. It has no Developer ID signature, notarization or TestFlight approval. Build again from an earlier known-good checkout to roll back. By default, ad hoc signing can cause repeated Keychain prompts when the binary changes.

To reuse the same local signing identity, run `security find-identity -v -p codesigning` and choose the Apple Development certificate for local signing. Set its 40-character fingerprint once with `git config --local kater.macSigningIdentity "<fingerprint>"`. The setting stays in this checkout. Local builds and Mac snapshots use it. For a trusted build, choose **Always Allow** on the first macOS prompt for each saved connection. After certificate renewal, update the fingerprint. For builds outside Git, set `KATER_MAC_SIGN_IDENTITY` explicitly. Changing the signing identity or signing the finished app again with `-` can trigger another prompt.

To keep a known build, run `python3 scripts/snapshot-mac.py` from a clean Git checkout. It exports the committed app sources, builds in a temporary directory, verifies the signature and keeps the app and full Git revision in `.local/releases/<commit>/`. Existing snapshots stay untouched. Quit Kater before opening another snapshot. All versions use the same local account storage. Returning to an older app does not undo changes to saved data or server history.

## Connecting the first source

1. On first launch on Mac, choose **Connect Jellyfin**, enter the full server URL and choose **Continue**. Sign in with Quick Connect or a password. For live channels, choose **Set Up Live TV** and select **M3U playlist** or **Xtream Codes**. For M3U, paste the playlist URL. Add a separate XMLTV guide if the playlist doesn't advertise one. Use HTTPS where possible. HTTP exposes requests on the network.
2. Keep **Remember on this device** enabled to save the connection in Keychain and listings in encrypted local storage. Turn it off for a session-only test. Add further connections of the same type under **Manage Sources**. Give each a distinct name. Renew a login for the same account to retain pending positions.
3. On Home, choose **Resume** or start a channel directly. Star a channel to keep it on Home. Search covers movies, series, episodes, cast and crew, channels, and current and upcoming programmes. Choose a default under **Sources → Home & Search → Default Search Focus**. The guide uses the Mac's time zone. If a guide update fails, Kater keeps unexpired listings for matching channels. Choose **Retry guide** in Live TV to update them.
4. In **Library**, choose **Movies** or **TV Shows**. Choose a Jellyfin library or collection. Combine genre, year, minimum community rating and watch status in the filter menu. The sidebar on the Mac provides direct access to libraries and collections. Open a movie for its synopsis, or open a series and choose a season. Tap an episode to play it. The main button resumes the most recent unfinished episode or selects the first unwatched one. Specials follow the numbered seasons.
5. During playback, use **Audio & Subtitles** for Jellyfin track changes. New episodes can reuse the series’ last explicit track choice by language and role. A resumed item uses the server selection.
6. In **Manage Sources**, select a connection to refresh, replace or remove it. Removal clears local access and cached listings for that source. The app attempts to revoke the Jellyfin session when online. An offline server may still list the old session.

After you remove the last connection, choose **Profiles & Settings** below the list of providers on iPhone, iPad or Apple TV. You can also choose **Files & Folders** on iPhone or iPad, or **Network Folders** on Apple TV. The Mac sidebar remains available.

In **Search**, choose a category and, with multiple connections, a source. Choosing a source that cannot contain the current category clears the category. Choosing an incompatible category clears the source. **Reset Filters** keeps your search text and leaves your saved default unchanged.

On Apple TV, open **Settings**. **Playback & Display** includes language, playback, Home and search. **Profiles & Sources** includes profiles, optional iCloud and the **Sources** list for media servers, live TV, books and network folders. **Privacy & Support** includes services, privacy and the playback report.

Under **Sources → Language**, choose the language for Kater and, separately, the language to request for library titles and descriptions. Provider names and programme listings keep their supplied text. Audio and subtitle preferences are independent.

If a playing live channel loses its connection, Kater closes the old stream and tries once to reconnect. Close the player to stop that attempt. If the provider is busy, refuses access or no longer has the channel, Kater waits for a new selection. Switching channels closes the previous stream first.

Before connecting a source on iPhone or iPad, open **Profiles & Settings** to choose a profile or change playback and language preferences. Expand **Sources** there to see the available services. In a connected library, **Sources** still opens with the provider list.

On iPhone and iPad, choose **Media Server**, **Live TV** or **Files & Folders**. A Jellyfin connection alone also allows access to the [sample guide](#live-tv-and-the-programme-guide).

<p align="center">
  <a href="images/iphone-welcome.jpg"><img src="images/iphone-welcome.jpg" width="30%" alt="Choose Jellyfin, Emby, Plex, Live TV or Files &amp; Folders on the first launch"></a>
  <a href="images/iphone-library.jpg"><img src="images/iphone-library.jpg" width="30%" alt="The Library tab after connecting a sample Jellyfin library"></a>
</p>

## Profiles and library choices

Each local household profile has its own saved connections, lists, hidden titles and viewing preferences. Stop playback before changing profiles. Switching profiles clears the session queue. An optional PIN guards the profile picker. Five failed attempts delay further tries for a minute. A PIN does not change server permissions. Use separate server accounts for separate server histories.

Matching provider IDs can combine entries from different libraries. On the title page, open **More (…) → Sources & Versions** beside Play to compare the files for each server. Check the duration, format and playback method. For a different cut with a saved position, you can start over or carry the position across if it fits the new runtime. Movies with the same name alone remain separate. A local correction takes precedence over an automatic match. For series, episode numbers must agree. Each server keeps its own playback record.

## Audiobookshelf

The source build includes experimental listening on iPhone, iPad, Mac and Apple TV. Connect Audiobookshelf separately on each device in the profile you use for listening. Choose **Audiobookshelf** on the welcome screen or under **Sources**. On a new iPhone or iPad, open **Media Server** first. On Apple TV, existing profiles can find **Sources** in **Settings**. Enter the complete server URL, username and password. Prefer HTTPS. A server behind a reverse proxy may need a base path. Check the number of books, then choose **Show Audiobooks**. Cancel to leave the library unchanged.

Choose **Continue Listening** on Home to resume the last unfinished book. The link next to it opens the collection. Move the row under **Home & Search → Row Order**. On Apple TV, listening history stays out of the system Top Shelf.

Open **Library → Audiobooks**, or go straight to the books when there are no films or episodes. Choose **Continue Listening** or open a book and tap **Listen**. Search finds titles, authors and narrators with filters cleared. The player shows a chapter timeline when tags are available. The iPhone and iPad lock screen uses the whole book. Use the timer to pause after a number of minutes or at the end of the chapter. On iPhone, iPad and Mac, minimise to browse or close the small player to stop listening. On Apple TV, press Back to browse while listening. Use the player at the bottom to reopen the book, pause, resume or stop. Play/Pause also works with the remote. Starting video ends listening.

Use the same Audiobookshelf account on each device to share progress. A new session checks the server position. If the last local change could not be sent and the server also changed, choose the position to keep. Open **Sources → Audiobookshelf** to refresh the list or sign in again. Turning **Show Audiobooks** off keeps the connection and local progress. **Remove Source** deletes both from this profile, including any unsent positions.

On iPhone, iPad and Mac, open a book and choose **Download Audiobook** below the listening button. Confirm the size. On iPhone and iPad, you can switch apps while the audio downloads. On Mac, keep Kater open. The server must allow downloads of the original audio. You can pause, resume or cancel a transfer. Wait for **Available Offline** before leaving. iOS controls scheduling and Kater may finish checking the files when you return. If you force quit Kater, open Downloads and resume any unfinished transfers. A cover or chapter list alone does not mean the audio is on the device. If a file changed on the server, remove the partial download and start again.

**Listen** and chapter buttons use the finished copy even when the server is reachable. If you have no connection, the position stays on the device until the next sync. To remove a copy, close the player, choose **Delete Download** and confirm. Your listening position stays in this profile. Removing the source also removes downloads and unsent changes. As with videos, the audio files are private to the app without an additional layer of file encryption.

Kater accepts one Audiobookshelf login per profile and streams compatible original audio files with byte-range support. Apple TV requires a connection. Podcasts, ebooks, transcoding, single sign-on and Jellyfin books are outside this version. See the [iPhone review](../design/AUDIOBOOKS.md#iphone-implementation-review--variant-a) and [other devices](../design/LISTENING-PLATFORMS.md) for test coverage.

## Trakt

Open **Sources → Services & Privacy → Trakt** in the active household profile. Enter the public client ID and registered redirect URI of an authorised [Trakt application](https://developer.trakt.tv/docs/create-an-app). Select **Get Trakt Code**, visit the displayed Trakt address on a trusted device and approve the code. The password belongs on Trakt’s sign-in page. Kater never needs a Trakt password or client secret. A separate approval is needed for each profile.

**History**, **Progress** and **Ratings** load a page of Trakt activity on request. These views leave each media server’s watched flags, progress and track choices intact. Choose **Rate on Trakt** from an identified title’s menu or **Playback Info** to send a personal rating from 1 to 10 or remove it. Check the episode label before rating a series entry.

**Share Playback and History** starts off. When enabled, playback events from identified titles on remembered servers, including downloaded copies, can send a public media identifier, episode coordinates, playback percentage and watch time. Live channels and temporary server connections are excluded. **Include Identified Local Files** separately permits automatic sharing for supported local and WebDAV files. A local episode needs a confirmed series match. Name-only matches are skipped. An explicit rating can still be sent with automatic sharing off.

A pending transfer survives a restart in encrypted device storage. **Retry Transfers** checks for acknowledgements when delivery is uncertain. An unconfirmed transfer may require **Discard Unconfirmed Transfers**. **Cancel Pending Transfers** clears the whole queue. Turning playback sharing off clears pending playback events and leaves explicit ratings alone. A cancellation cannot recall activity that Trakt already received.

**Unlink Trakt** removes local access, the in-memory activity list and pending transfers, then requests remote revocation. If Trakt is unreachable, revoke access in the account’s connected apps. Manage past watches, ratings and their visibility directly on Trakt. The [build 35 checks](BUILD-35.md) used simulated service responses.

## Files and downloads

On Mac, iPhone and iPad, open **Files** and choose a file or folder. Mac also accepts drops. Select a location to rescan or reconnect it after moving a drive or changing permissions. File-provider content must be readable on the device. Removing the location clears its local history and leaves the originals in place. [Link files](LINKS.md#files-that-contain-links) require destination confirmation.

### Network folders

In **Files**, select **Connect SMB** or **Connect NFS**. Enter the server name or IP address, or use **Find Nearby Servers** to look for Bonjour advertisements on the local network. Discovery can require local network access. Verify the selected host before providing credentials.

- For SMB 2/3, provide an account, password and optional domain, or explicitly enable **Guest**. Use **List Shares** to request visible disk shares or enter a share name directly. A subfolder limits the scan. Use **Manage Location → Reconnect** to replace the password for the same account. SMB is available in the development and hybrid builds.
- For NFSv3, enter the absolute export path such as `/Media`. Leave the mount port blank for automatic discovery or supply the server’s fixed mount port. The export must allow read access for the anonymous user. Only use NFS on trusted networks because the traffic is unencrypted.

A first scan reads parts of each video and looks for matching metadata, artwork and subtitles. **Manage Location → Browse Folders** shows the directory hierarchy of indexed videos. Search and favourites span the whole index. **Rescan** refreshes a location. An interrupted scan retains the previous listing. Removing a location clears the saved access details and local history. Media files on the server remain untouched. Local playback needs an active connection to the share.

### WebDAV

**Connect WebDAV** accepts the full HTTPS folder address, a username and an app password. On [Nextcloud](https://docs.nextcloud.com/server/latest/developer_manual/client_apis/WebDAV/basic.html), use the WebDAV address for the intended files folder. Pick a narrow folder first. Indexing visits its subfolders and reads parts of each video, sidecar and metadata file. Credentials and listings are saved in the encrypted file index. **Manage Location → Reconnect** replaces an expired password. A different username or folder needs a new location.

Playback requires an online provider. The player reads the selected video through a temporary address on this device. That address expires when playback closes. Network link files are excluded from indexing. [Mac checks with Nextcloud 35.0.4](BUILD-35.md#nextcloud) covered folder indexing, password renewal, transfer recovery and seeking on both players.

### Jellyfin downloads

Save an original only when the server allows downloads and you have permission to copy the media and included tracks. Check the rights for the source, device and territory.

Choose the download arrow next to Play on a movie or series page, or next to a specific episode. Check the title and confirm. The same action is available in **More (…)** and in the episode context menu. Return to **More (…) → Download Options** to check progress or play a saved copy. This requires a saved Jellyfin connection, download permission and a directly playable original. On iPhone and iPad, you can switch apps during the transfer. On Mac, keep Kater open. **Pause** preserves verified blocks. An unfinished block may need to download again. **Resume** checks whether the server still offers the same version.

Open the download arrow on **Home** or choose **Library → Downloads** at any time. The count includes complete, playable books and videos. Transfers and unavailable copies are separate. Downloads are also available under **Files**. Choose **Play** under **Available Offline**, or use the usual play button on the title. Kater uses a matching copy even when the server is available. You can still select a specific server version. The original file determines which audio and subtitle tracks travel with it. Separate online tracks may be unavailable. A cached listing alone cannot play offline.

If one source fails, Home shows saved titles alongside the remaining sources. If all sources are unavailable, Home starts with playable local titles and gives you access to transfers. Choose **Try Again** to check failed sources. A working connection on your home network is enough. Expand **Saved playback positions** to inspect pending video changes. Kater asks you to choose when two devices have made conflicting changes.

Open the download’s **…** menu and confirm **Delete Download** to free space. The original video is stored in the app’s private directory and excluded from backup. The encrypted index and the profile PIN do not add a separate encryption layer to the video. A saved connection keeps pending positions until it can reach the same server again. Reconcile conflicting positions before removing a connection. Local folders and downloads are unavailable on Apple TV.

### Optional file identification

In **Files**, open the file’s options menu and choose **Identify with TMDB**. This applies to unlinked media without provider IDs. On Apple TV, use a network folder. Lookups start disabled. Enabling the displayed folder leaves subfolders private. **Manage Location → Disable TMDB for All Folders** turns off new searches for a location.

Use an authorised [TMDB API read token](https://developer.themoviedb.org/docs/authentication-application). Review the search title, choose Movie or TV Series, enter a language such as `fr-FR` and press **Search**. TMDB receives the token, search text, language and category. File paths, file contents, progress and library credentials stay local. No query runs on a rescan. The optional **Remember token** switch uses this profile’s Keychain. **Forget TMDB Token** removes it.

Review the alternatives, year and synopsis, then confirm **Save Match**. **Review TMDB Match** allows a different selection or removal. A saved match works offline for up to 180 days from the search. Expired and undated matches are discarded without a network request. In Files, **Clear All TMDB Matches** removes saved lookups and pending Trakt transfers using those matches for this profile, even without a saved token. This leaves files, manual edits, progress and independent provider IDs intact. Forgetting the token or disabling searches is separate. If access ends, stop searches, clear matches and forget the token on each profile and device. When you share local playback or rate a file, Trakt may receive the selected ID. Manual title corrections and sidecar descriptions take precedence. A newly discovered provider ID supersedes the cached match on rescan. A TV series search identifies the series and preserves the episode title.

Local NFO files can provide named ratings for IMDb, TMDB and Rotten Tomatoes. Each score shows its source and original scale. Unknown names or impossible values are ignored. A generic server score stays labelled **Library**. The player does not contact IMDb or Rotten Tomatoes.

## Plex

The [Plex integration](BUILD-33.md) is experimental. Choose **Sources → Plex → Get Plex Code**, open [plex.tv/link](https://plex.tv/link) on a trusted device and approve the code. Choose the Plex Home profile, supply its PIN if prompted, then select the expected HTTPS route for an owned or shared server. Prefer the local route on the home network. Check the displayed host before connecting. An unavailable library may need the server owner to grant access to that profile.

**Sign In Again** renews the same server and profile, including a change between local and remote routes. **Switch Plex Profile** pairs again and replaces the connection with a different Home profile on that server. Sync any pending position first. Use **Add Connection** to retain both sets of local choices. A protected Plex profile can remain signed in after pairing. Use a PIN on the local household profile to restrict access to remembered connections.

Playback uses direct single-part files and embedded tracks. Plex conversion, downloads, external subtitle streams and cloud watchlist changes are unavailable. A saved title stays on this device. Removing a connection clears local access. To revoke the paired device, also remove it from Plex’s authorised devices.

## Emby

Choose **Connect Emby** or **Sources → Emby**. For a manual connection, enter the server URL with its base path and use the local server credentials. Kater appends the Emby API path when needed.

For **Use Emby Connect**, open [Emby PIN](https://emby.media/pin) on another device, enter the displayed code and choose the expected HTTPS server address in Kater. The code flow stops after five minutes. It contacts Emby Connect with a temporary device identifier. Only the selected server’s access key and local session are saved when remembering a connection. Use a manual login for servers without an HTTPS address. Quick Connect is specific to Jellyfin. Emby playback is experimental and downloads are unavailable.

## Jellyfin Quick Connect

On iPhone or iPad, choose **Media Server → Jellyfin**. On Mac or Apple TV, choose **Connect Jellyfin** or **Jellyfin**. Enter the server URL including any base path, choose **Continue**, set **Remember on this device** and select **Use Quick Connect**. Leave the six-digit code on screen.

On a device already signed in to that server, open **Manage Sources → Jellyfin → Authorize Another Device**. Check the account, enter the displayed code and choose **Authorize Device**. Only approve a sign-in initiated on the intended device. Another option is [Quick Connect in another Jellyfin client](https://jellyfin.org/docs/general/server/quick-connect/).

Each device gets its own session. For an expired code, request another one. If the server has disabled Quick Connect, use the username and password fields. When renewing a session, approve it with the original Jellyfin account to keep pending progress associated with the right viewer.

Quick Connect signs in to Jellyfin only. Automatic setup from iCloud is still pending. The [local configuration tests](../Tests/MediaCoreTests/ConfigurationTests.swift) exercise merging, conflicts and interrupted imports without moving credentials between devices.

## Home and watching a series

Kater opens the saved library first, then reads the current Jellyfin catalogue. When you return to the app and every 15 minutes while it is in the foreground, Kater compares the total count and the newest 24 films and episodes with the saved list. A difference or a library change message from Jellyfin triggers a full refresh. Several messages arriving together share one refresh. The scheduled checks still work if the server blocks WebSockets. If a change only affects older entries and leaves the count unchanged, a missed message can delay that update. Use **Sources → Jellyfin → your connection → Refresh** to request a full read at any time.

Kater preloads Home artwork and a few upcoming posters while scrolling through Library. A saved Jellyfin connection can keep up to 14 first-screen images (4 MiB of image data) in an encrypted cache. Kater then stages versioned artwork for up to 500 titles, starting with recent arrivals. This additional preload skips cellular, expensive and constrained connections and pauses in the background. The encrypted image cache holds up to 128 MiB per connection and reserves space for images you open yourself. The system may reclaim cached files. Changed image tags cause Kater to fetch new artwork. Missing pictures use a neutral background. Temporary connections keep artwork in memory only. Removing the saved connection removes its artwork. To watch a video offline, download it separately.

Under **Sources → Home & Search**, reorder the rows or turn off highlight rotation. New Movies, New TV Shows and Recently Added Episodes have separate rows. For You ranks unwatched titles by the genres in the watchlist and viewing history on this device. Empty rows disappear. The title logo comes from Jellyfin when available. The next highlight preloads its logo and backdrop. Logos, text fallbacks and two lines of episode details have reserved space so the rows below stay put. Accessibility sizes keep natural text height and pause rotation. Use a title’s context menu to manage the watchlist, play from the beginning or mark a movie or episode watched.

Home puts the most recent unfinished title first. Tap **Resume** to continue or the information button for details. Continue Watching keeps one entry per show. Up Next follows Jellyfin’s order, with a fallback based on watched episodes. Recently Added groups new episodes by series. Only shelves with content appear.

Open a movie or series for its backdrop, synopsis, rating, genres, cast and similar titles where Jellyfin supplies them. Choose **More (…)** beside Play to add or remove a title from the current user’s watchlist. For Jellyfin, this updates favourites. Saved movies and series appear under Watchlist on Home. Live channel stars remain local.

## Episode playback

Open **More (…) → Playback Settings** in the player, **Sources → Playback** in the library or **Settings → Playback** on Apple TV. On iPhone and iPad, use the inline player for these controls. **Autoplay** contains the countdown, viewing limit and check-in interval. **Audio & Subtitles** contains track defaults, subtitles on skip back and caption appearance. **Player & Streaming** contains conversion, quality and the live buffer.

**Autoplay Next Episode** starts the next episode or queued item unless disabled. The countdown defaults to ten seconds and can run for 5, 10, 15 or 30 seconds. **Cancel Autoplay** stops it for this transition. **Play Next** starts the next item immediately. The timer pauses in the background. VoiceOver users can start the next item manually.

The regular episode order crosses seasons and ends after the final regular episode. Playing specials separately stays within specials.

On Apple TV, press **Select** on **Skip Recap** or **Skip Intro** to jump to the end of that section. **Next Episode** appears when the final credits start, even with autoplay off. A queued item takes priority. With no successor, **Skip Credits** lets you finish the episode. If a scene follows the credits, **Skip Credits** takes you to that scene. Without a credits marker, open the controls during the last 30 seconds to see the manual action.

Press **Back** to dismiss the prompt and keep watching. During final credits this also cancels autoplay for this transition. Open the controls to bring the action back. If the next episode fails to load, choose **Try Again** or **Back** to return to the previous position.

### Intros, recaps and credits

Each has its own **Off**, **Manual** and **Automatic** setting. Manual is the default. An existing automatic intro preference carries over. Manual skip buttons stay available when the other controls fade. Automatic skipping runs once per marker and allows a rewind without another jump.

Kater uses [Jellyfin media segments](https://jellyfin.org/docs/general/server/metadata/media-segments/) first. [Intro Skipper](https://github.com/intro-skipper/intro-skipper/wiki/Installation) analyzes your files on the server. [TheIntroDB](https://github.com/TheIntroDB/jellyfin-plugin) looks up community timings. Run Jellyfin’s media segment scan after analysis and try Manual first to check the timing against your edition. If intro markers are missing, a chapter named **Intro**, **Opening Credits** or **Vorspann** can supply the start time and the following chapter supplies the end. A final chapter named **Abspann** or **Outro** can also identify the credits. On Apple TV, Kater checks the connected Jellyfin server for missing [Intro Skipper timestamps](https://github.com/intro-skipper/intro-skipper/blob/10.11/IntroSkipper/Controllers/SkipIntroController.cs) before optional community lookups. Without a reliable end time, playback continues normally.

| Skip Credits | Countdown with autoplay enabled |
| --- | --- |
| Off | Wait for playback to end. |
| Manual | Count down over the last seconds of marked credits. Play through the final frame. |
| Automatic | Start at the final credits marker. Advance when the countdown ends. |

When a scene follows the credits, **Automatic** skips only to the end of the marked segment. A countdown that outlasts the video continues on the next item’s preview.

**Community Skip Buttons** has separate opt-ins for IntroDB.app and TheIntroDB.org. Kater checks server markers and chapters first. For eligible missing segments the selected service receives the series ID and episode numbers. TheIntroDB.org also receives the runtime. Missing identifiers, ambiguous versions and implausible ranges suppress the suggestion. Community markers always require confirmation, even with automatic skipping enabled.

### Stopping and resuming

- **Stop After** limits an uninterrupted run to the current item or up to ten items. The current item counts towards the limit. The default is **No Limit**.
- **Still Watching?** waits for confirmation after three unattended items by default. Choose two to five items or turn the prompt off.
- **More (…) → Sleep Timer** stops playback after 15, 30 or 60 minutes, or at the end of the current film or episode. The timer takes priority over autoplay. Live TV supports the timed options.
- **Finishes at** estimates the end time at the current playback speed. An active sleep timer shows a separate stop time.
- **Smart Resume** is optional. After a pause of at least 15 minutes, playback resumes ten seconds earlier. The same rule applies when reopening a title. Without a reliable last-played date, Kater uses the saved time. Explicit start positions take priority.

### Play queue

Use a movie or episode’s context menu to choose **Play Next** or **Add to Queue**. Each title appears once. The queue takes priority over the usual episode order and ends after the last queued item. Open **Play Queue** on Home or in the player’s **More** menu to play an item, move it up or down, remove it, shuffle the list or clear the queue. Select the title to play it now. The adjacent menu contains its move and remove actions. **Clear Queue** asks for confirmation and leaves the library intact. Closing the player preserves pending items. The queue is temporary and clears when the Jellyfin account changes or the app quits.

### Home and subtitles

In **Home & Search**, enable **Hide Spoilers** to blur unwatched episode stills and descriptions. The context menu’s **Remove from Continue Watching** hides a movie or series on this device. The saved position stays on Jellyfin. Use **Restore to Continue Watching** in the library or play the title again to restore it.

**Playback → Audio & Subtitles → Subtitle Appearance** previews the font, size, text colour and background. Choose a bottom, raised or top position. This style applies to text rendered by Kater. Bitmap subtitles and tracks rendered by a native player retain their own styling. Use **More → Playback Info → Subtitle timing** to adjust supported tracks in 100 ms steps. Each file version and track has its own offset. **Reset timing** clears that adjustment. Temporary connections keep these choices in memory for the session.

### Online subtitles

Build 40 disables OpenSubtitles searches and automatic downloads, including for previously configured profiles. You do not need an API key. Use **Audio & Subtitles** to choose a server or embedded track as usual.

If you saved a subtitle in an earlier build, open the same version of the film or episode and choose **Playback Info → Saved subtitle**. Select **Use Saved Subtitle** to check the file and use that copy. A direct file with a previously enabled matching track can still restore it automatically. A file check can read part of the media from your own server. No fingerprint goes to OpenSubtitles.

Adjust **Subtitle timing** in Playback Info in 100 ms steps. **Return to Original Subtitles** restores the original track. Confirm **Remove Subtitle** to delete that copy and its timing.

When playback has stopped, **Sources → Services & Privacy → Forget OpenSubtitles Access** clears the current profile’s old key, sign-in and automatic settings after confirmation. The option only appears for profiles with stored access. This keeps the saved tracks on this device. Manage any remote sessions and keys directly with the provider.

## Jellyfin playback on a low-power server

In **Playback**, choose languages under **Audio & Subtitles** and a bitrate under **Player & Streaming**. Explicit series choices and saved Jellyfin tracks take precedence over language defaults. When multiple tracks have the same language and role or the chosen track has no language tag, Kater remembers a manual audio switch on this device for that Jellyfin item, version, runtime and track list. It never carries the track number to another episode. If the file itself is replaced with identical metadata, verify the soundtrack again.

**Sources → Playback → Player & Streaming → Player** defaults to **Automatic**. Compatible MP4, M4V and MOV files use AVPlayer first. MPV opens supported MKV and WebM files directly and handles tracks such as DTS, TrueHD and embedded PGS subtitles. Jellyfin must allow Direct Play for that file. MPV requests VideoToolbox hardware decoding when available. Decoding still consumes device resources, especially if a codec requires software decoding. HLS uses AVPlayer. Continuous MPEG-TS uses MPV in automatic mode. Choose **AVPlayer only** to disable MPV on this device.

Under **Sources → Playback → Player & Streaming → Server Transcoding**, choose how much work this device can ask Jellyfin to do.

| Setting | What Kater requests |
| --- | --- |
| **Direct Play only** | Open the original file with the selected player. Stop before requesting HLS if the container or selected tracks require repackaging. |
| **Off** (default) | Play a compatible file directly or copy its video and audio into an HLS stream. Jellyfin can still use CPU, network and temporary storage to package the stream. |
| **Audio Only** | Keep the original video and allow Jellyfin to convert incompatible audio to AAC. |
| **When Needed** | Allow video conversion for unsupported codecs or a selected bitrate limit. The streaming quality picker appears here. |

For network files above 45 Mbit/s, MPV waits for more data after a buffer underrun. This threshold does not limit quality. For Dolby Vision Profile 7 with an HDR10 base, the local compatibility decoder can use Profile 8.1 and discard the enhancement layer. The original file stays unchanged. Profile 5 and 8 keep the standard policy. Rendering image subtitles can change the video output path.

If the original fails to start, Kater can try the same file once more with Jellyfin. **Audio Only** allows AAC with unchanged compatible video. **When Needed** also allows H.264 for incompatible video, Dolby Vision startup failures or a high-bitrate timeout. A server must confirm the same version, track list and timeline. Direct Play only never takes this path. ISO and disc folders require an approved server rendition or a separate playable version. Support depends on Jellyfin and the disc structure.

Kater compares the files Jellyfin lists for the same title before opening video. It prefers a directly playable file with matching audio language and role, followed by a stream that copies both tracks. It treats missing runtimes, a difference of more than one second or different recognised cut labels as ambiguous. Equal durations cannot prove that two edits are identical. When resuming an ambiguous title without a saved file, choose the file and either start over or confirm the position. Kater remembers the last successfully opened file on this device. Use **More → Playback Info → Versions** to switch, or **Choose Audio** when the preferred language needs conversion.

The HLS copy path uses H.264 or HEVC video and AAC, AC-3 or E-AC-3 audio. Direct MP4/M4V and MOV also check device support for MPEG-4 video and ALAC. Other candidates include FLAC and hardware-decoded AV1 in MP4, plus ProRes and 16- or 24-bit little-endian PCM in MOV. The container, profile and actual device matter. These additional codecs do not extend the HLS copy list. Kater has no local transcoder. The server settings and other clients are unaffected.

MPV reads embedded subtitles from the file. For a forced external image subtitle, automatic selection prefers a matching forced text or embedded track when available. Kater can load text from Jellyfin and MPV can import a separate PGS or Matroska subtitle supplied by Jellyfin, up to 16 MiB. A loose VobSub file pair requires server support. Only **When Needed** allows Kater to request an approved video stream with the selected bitmap rendered into the picture if it cannot retrieve the track locally. Change or turn off that track to reopen the video without those images. If neither route works, the subtitle may remain unavailable. **Playback Info** shows the selected player, playback path, tracks, buffer and chapters. Decoder or dropped-frame information depends on the player. When scrubbing, Kater uses Jellyfin trickplay images or chapter pictures where available. Under **Sources → Playback**, enable temporary subtitles for short backward jumps without changing the saved subtitle track.

**Playback Info** explains conversion decisions and offers compatible tracks or equivalent versions when available. A switch keeps the position and honours the conversion setting. In mpv, **Dialogue** emphasises speech frequencies and **Night** lowers volume and bass. Switch to **Original** to remove the filter.

## Live TV and the programme guide

Use a lawful provider that permits this player. Check replay, guide and logo use, buffering and simultaneous playback separately. Never share playlist links or access details.

[![Sample Guide on Mac showing six fictional channels and the programme timeline](images/mac-guide.png)](images/mac-guide.png)

The sample schedule supports time navigation and search without a live provider. These channels have no streams.

### Find a channel

Home shows only starred live channels. Removing the last star hides the **Favourite Channels** row and any featured live channel. You can still browse the entire lineup in **Live TV → All channels**.

Live TV favourites stay on the device where you starred the channel, in the selected Kater profile. If **Favourites** is empty on your iPhone, tap **Favourites → All channels** and use the star beside each channel you want on that device. Updating the guide does not copy stars from Apple TV.

Open **Live TV** and select the group name above the channels. Wider windows and Apple TV show groups beside the list. Use the pin beside a group for quick access on iPhone, iPad and Mac. The star saves an individual channel. A compact row shows the current programme and end time. With enough space, the next programme appears alongside the current one. **Recent** lists successfully opened stations. Selecting a station starts playback. Browsing groups or moving focus opens no video streams.

Use the magnifying glass to search all groups, channels and current or upcoming programmes. Select **This group** to narrow a search. A query such as `de league 3 uhd` matches a numbered channel even when the provider uses superscript lettering. Search results can include a matching group. The guide and channel controls use the selected list for stepping.

Choose **Guide** for the schedule and **Channels** to return. Hold a station or open its context menu for programme details. On Mac the information button opens the same details. Where supported, the next programme offers a reminder. A missing schedule leaves the station playable.

### Organise a playlist

On Apple TV, hold Select on a group for the pin and edit actions. **Manage groups** opens the local display settings. Repeated prefixes such as `DE|` form expandable folders within each source. A single group stays at the top level. Turn off **Group by prefix** for a flat list. Select a group to give it a custom name, move it or hide it. Leave the custom name empty to restore the provider label. Hidden groups remain available in the editor.

Repeated decorations around a label, such as `### League ###`, become a section heading. **Original playlist** temporarily restores provider names, order, dividers and individual streams, including hidden groups. This setting can expose groups previously hidden for convenience. Hiding a group provides no access control.

**Combine quality variants** is off by default. When enabled, matching SD, HD, FHD, 4K or 8K streams can share one row. Set **Preferred quality** or keep provider order. Open the channel context menu for a one-time alternative. Choose **Programme details** to save an individual preference. Search, saved favourites and recent stations can still show individual versions. Quality labels come from provider names. The player does not open a stream to verify its resolution while browsing.

On iPhone, iPad and Mac, use **Live TV → Refresh** to reload channels and the programme guide. Local settings stay separate from the provider playlist. A fresh guide stays available across launches until its next update is due. Larger guides are read incrementally and saved in compressed blocks inside the encrypted cache.

If a guide update fails, channels remain playable. Select **Reload** in the guide notice to try again. Kater schedules another attempt after 30 minutes while the app is active and playback is idle.

### Live playback

When an Xtream account allows one stream and offers both MPEG-TS and HLS, Kater chooses MPEG-TS. MPV receives the original bytes without re-encoding or local segmentation. Playback waits for a video frame. If decoding fails at startup, Kater can try the same station via advertised HLS or use the local AVPlayer relay. The AVPlayer-only setting uses the relay for MPEG-TS. Kater stops the previous stream before requesting another one. If the provider still counts the recently closed connection, Kater rechecks availability for up to 25 seconds. An occupied account on first tune still reports the conflict immediately.

### Switch channels during playback

Use **Previous channel** and **Next channel** to move through the list you started from. Start in **Favourites** to stay among your stars. Each press updates the station name immediately. With guide data, you can see how far the current programme has progressed and what follows.

- On iPhone and iPad, swipe up in the middle of the picture for the next channel or down for the previous one.
- On Apple TV, once the controls fade, press Down for the next station or Up for the previous one. Select brings the controls back.
- On Mac, use ↓ and ↑. Hold a key to move through several stations. Press R to return to the last channel you watched.

Keep stepping while a channel connects. Kater waits 220 milliseconds after the last step before requesting the stream. Stepping straight back during the preview keeps the original stream playing. Choosing a station from the guide starts the switch immediately. If a station fails, choose **Next channel** to move on, **Try Again** to retry or **Back** to return to the list.

**More** offers live seeking within the current stream’s seekable range, including the programme start when the guide and stream clock match. The optional extended MPEG-TS history keeps roughly one minute in memory, subject to segment size and bitrate. HLS history depends on the provider. Closing the stream discards the buffer.

In the player, use **Last Channel** to return to the previously opened station. The guide offers **Restart** and past programmes for playlists with a supported catch-up template and an advertised replay window. Kater uses at most seven days of available XMLTV history. A replay link must stay on the stream’s origin. Providers can expire an item early.

### Adjust live audio

On a direct MPEG-TS channel playing through mpv, open **More (…) → Audio timing**. If the whistle sounds before you see it, press **Later**. If the sound follows the picture, press **Earlier**. These buttons move the sound by 50 ms. For a larger mismatch, use **+1 s** to delay sound or **−1 s** to advance it. The range is 15 seconds either way. On Apple TV, move down from **Later** to reach **+1 s**.

After a large change, allow time for the picture and sound to settle. The picture can briefly hold or skip ahead. Choose **Done** or press Back on Apple TV or Escape on Mac to return. **Reset** clears this channel’s adjustment. A delay relative to another broadcast only needs correction if the sound and picture on this channel disagree.

The offset stays in the current profile on this device for saved sources. A temporary connection keeps it in memory. Different stream entries, including quality variants with distinct channel IDs, have separate adjustments. AVPlayer manages timing automatically for HLS and relay playback. Its controls omit manual timing.

**More → Playback Info** shows the local clock difference and the sample-buffer renderer’s displayed and dropped frames where available. Presentation delay measures how late frames appeared relative to their scheduled time. The player compensates for sustained late presentation separately from your channel offset. Measurements and automatic compensation expire with the session. A dash means no usable measurement. A TV or soundbar can introduce additional delay that the player cannot measure.

### Watch two live channels

While a compatible Xtream HLS station is playing, open the channel list and use the context menu on a second station from the same account. Choose **Watch Both Channels**. Kater requires an explicit spare provider slot, an active HD or smaller main picture, hardware decoding support and acceptable thermal conditions. The smaller tile has a speaker button to switch audio and a close button. Changing the main channel closes the second tile. A missing provider limit, external playback or a single allowed stream keeps playback on one channel.

## Watching on iPhone and iPad

Double-tap near either edge during on-demand playback to move ten seconds. Press and hold for temporary 2× playback, then release to return to the selected speed. Use the left edge for brightness and the vertical system volume control on the right. **Lock Controls** prevents accidental playback changes. **Unlock Controls** restores interaction. These gestures still need device and accessibility checks.

**Change episodes.** Start a Jellyfin episode. Tap the list button over the video to see the current season. Use the season picker to jump to another season or specials, then tap an episode. A saved position takes precedence when available. Tap the playing episode to dismiss the list.

**Explore the schedule.** In Live TV, choose a group or filter to favourites, then open **TV Guide**. Swipe across the grid or use the arrows to move through the schedule. Tap the date to jump ahead or **Now** to return. The list button shows the same time range as an agenda. Larger accessibility sizes use this layout automatically. Search covers channels and programme titles across the downloaded schedule, up to 48 hours. The provider determines the available listings, artwork and descriptions.

Tap a programme for its details. **Watch live** is available while it airs. Tapping the station name plays the live channel even when guide data is missing. During playback, the list button opens the original channel list for searching and switching. Closing playback returns to the guide.

With only Jellyfin connected, open **Live TV → Preview TV Guide** for a read-only sample schedule. Its stations have no streams, make no network requests and never enter the library.

Open **Search** to find titles and channels. With **All** selected, films and series appear first, followed by episodes, people, live channels and programmes. Select **Channels** to search only for stations.

With larger accessibility text, Home puts the play button ahead of the episode details. In Live TV select **Favourites** in the group list to narrow the guide. The current page stays visible as the stream opens. A small progress indicator with a cancel button appears for slower starts. On an upright iPhone, the title and current programme appear above the picture. Playback, seeking and volume stay visible below it unless the controls are locked. In landscape and on iPad, tap the picture to show or hide the controls. Use the speech bubble to change audio or subtitles directly over the video. A checkmark shows the active track. Double-tap or pinch to change the video fit. The More menu offers speed and Picture in Picture when available. Closing playback returns to the previous page.

Leaving the app during playback can keep the sound going. Pausing an episode keeps it paused. Use **Close** to end playback and release the live stream. The system media controls can show the title and programme or episode on the Lock Screen or another display. Episode controls support ten-second skips and scrubbing. Live TV controls step through the original channel list.

The [iOS playback checks](SIMULATORS.md#background-playback-and-carplay) cover the player and CarPlay menu logic in Simulator. The app has no CarPlay entitlements yet. A supported display, vehicle permissions and on-device checks are still needed.

## Watching on Apple TV

To see **Continue Watching** and **For You** before opening the app, put Kater in the top row of the Apple TV Home Screen. In Kater, open **Settings → Home & Search** and enable **Show Movies & Series on the Home Screen**. Check the message below the switch. Kater can use movies and series from your saved library even without viewing history or recent additions. Highlight Kater and move up to a title. Select resumes an in-progress item or opens the details of a suggestion. The Play button starts playback.

This option starts off. Everyone using the TV can see these titles when it is on. Only saved media servers in a single profile without a PIN are eligible. Multiple profiles, a locked profile or no eligible titles leave the static artwork. The extension reads local copies of the artwork, labels, progress and opaque links, with a 24-hour expiry. It cannot sign in to a server. Turning the option off removes the shared preview and requests a system refresh. tvOS controls when the Home Screen updates.

While watching a video, press **Select** to reveal the controls with **Play/Pause** in focus. Select the left or right button to jump ten seconds. **Audio & Subtitles** is beside **More (…)**. Open **More** for the subtitle toggle, **Chapters** when available and **Scrub** for compatible content. In **Scrub**, preview the position, then choose **Seek Here** to commit. Enable **More → Show Finish Time** to see when the video will end. Physical Siri Remote wheel behaviour and focus recovery remain unverified.

Open **Live TV → Guide**. The guide opens for the selected group. Select the magnifying glass to search. Move up and down to select a channel. Move left or right to shift the timeline by two hours. Select plays the live channel. Press Back to return to the guide. During an episode, choose **More (…) → Episodes** to browse the series.

## Mac keyboard controls

Under **Playback → Mac Controls**, customise available keys or choose **Restore Default Shortcuts**. **Seek with scroll wheel** is opt-in and uses five-second steps. **Use mouse side buttons** controls the forward and back actions. **Keep player on top** restores the host window’s prior level when playback closes. The table lists defaults.

| Task | Shortcut |
| --- | --- |
| Open Home, Library or Live TV | ⌘1, ⌘2 or ⌘3 |
| Focus the search field | ⌘F |
| Open a separate player window or dock it again | ⇧⌘P |
| Toggle the floating Mini Player | ⇧⌘M |
| Pause or resume | Space |
| Jump back or forward ten seconds in Jellyfin | ← or → |
| Previous or next live channel in the current list | ↑ or ↓ |
| Return to the last channel you watched | R |
| Toggle full screen | F |
| Close playback | Esc |

Press a seek key several times to jump further. The position appears briefly over the picture, including while paused. To step through favourites only, start a channel from the Favourites filter. Closing playback returns to the guide with the selected station in view.

## If playback stops syncing

With **Remember on this device** enabled, Kater saves pending positions in a separate encrypted file. If Jellyfin goes offline, keep watching live TV. Kater checks for pending updates on launch, on returning to the app and every 30 seconds while active and idle. For an expired login, choose **Sign In Again**. Enter the password for the displayed server and user. This preserves the existing storage choice and series language preferences. If another device has changed the position, **Home** offers both times. Choose **This Mac** to send the local position or **Jellyfin** to keep the server's version.

A session-only connection loses unsynced positions at quit. Removing Jellyfin deletes pending positions too. A forced exit can lose playback since the last saved checkpoint. A running player sends updates every ten seconds and on a change between playing and paused.

## Building and testing

Run `scripts/test.sh` for offline tests. See [playback checks](PLAYBACK.md) for the isolated integration environment, measurements and known gaps.

The full development build needs Swift 6.4 or later for SwiftSMB. The root package pins [MPVUI 0.11.0](https://github.com/LePips/MPVUI/tree/0.11.0). SwiftPM downloads its binary framework on the first build. The [dependency manifest](https://github.com/LePips/MPVUI/blob/0.11.0/Package.swift) identifies this build as Libmpv-GPL. Use this build for local development. See the [TestFlight configurations](TESTFLIGHT.md) and [player licensing review](PLAYER-LICENSES.md) for distribution work.

The shared MPVPlayback target provides the MPV surface on all three platforms. For AVPlayer, the Mac app uses AVPlayerView. iOS and iPadOS use AVPlayerLayer, SwiftUI controls, AVRoutePickerView and AVPictureInPictureController. Portrait controls on iPhone occupy the space above and below the video. tvOS uses AVPlayerViewController. With XcodeGen 2.49 and full Xcode configured, run `xcodegen generate` and open `Kater.xcodeproj`. Generated files stay local. Select KaterMac, KaterMobile or KaterTV. KaterMac includes CoreTests. KaterMobile and KaterTV include UI tests for disposable simulators. Deployment version 26 is provisional. The [build 39 device check](../design/FEATURE-JOURNEYS.md#iphone-hardware-follow-up) covered playback and title actions on iPhone 16. Physical Apple TV and distribution signing are still pending.

See [the simulator guide](SIMULATORS.md) to reproduce an iPhone to Apple TV handoff, check channel changes and run touch and remote tests. For local release builds of all three targets, run `python3 scripts/snapshot-mac.py --simulators` from a clean checkout before saving a Mac-only snapshot of that commit. Run [`python3 scripts/open-simulator.py phone`](SIMULATORS.md#open-a-release-in-simulator) to open the saved release. Use `pad` for iPad or `tv` for Apple TV. Keep the top-level `Kater.app` for Mac.

## Sharing a playback report

On Mac, choose **Help → Playback Report** while the issue is visible. On iPhone, iPad and Apple TV, open **Manage Sources → Playback Report** or use the button on a playback error. Review the snapshot. **Copy Report** is available on Mac, iPhone and iPad. On iPhone and iPad the copy stays on that device and expires after five minutes. Apple TV displays the report for transcription. The app includes the build, OS, source types, playback method and general error messages. It sends nothing. Include the steps taken, the outcome and whether the issue repeats. Leave out passwords, account names, server addresses, stream URLs, access tokens and unedited logs. The app sends no analytics. There is no public release yet.
