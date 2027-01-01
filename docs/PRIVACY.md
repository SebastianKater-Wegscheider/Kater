# Privacy in Kater

[App privacy policy in English and German](https://player.kater.cloud/app-privacy.html) · [Website and email](https://player.kater.cloud/privacy.html) · [Contact and support](https://player.kater.cloud/support.html)

Kater works with your existing accounts. It has no separate Kater account, analytics service or advertising SDK. Open **Privacy in Kater** before signing in or from the services settings to read the in-app summary offline. The information below describes the current source build. Features depend on the platform and selected player.

For the personal development client see [music data flows](PERSONAL-MUSIC.md) and [the service review](OPTIONAL-SERVICES.md). A library password only connects the music library. Optional catalogue sign-in authorises a separate general session with that account’s permissions. Searches may be forwarded. The device keeps the credential and up to eight recent submission records with the music connection in Keychain. Disconnecting the catalogue removes these local records. The server may retain its own history and continue processing a confirmed request. Revoke the session there to end remote access.

## What stays on the device

- Remembered connections use Keychain for access details. The [local store](../Sources/MediaCore/Vault.swift) encrypts saved listings and pending playback updates. You can connect for one session instead. Household profiles keep separate libraries and preferences. A profile PIN is an access control inside the app.
- Enabling Audiobookshelf saves a session token and, when provided, a refresh token in Keychain. Kater does not store the password. The catalogue and listening checkpoints are encrypted per profile and connection. Cover images are requested when displayed. Hiding the collection retains its data. Removing the source deletes the local sign-in and listening state and attempts a server logout. A failed logout can leave the remote session active.
- A [download](../Sources/MediaCore/Downloads.swift) stores the original media file in the app’s private directory and excludes it from backup. On iPhone and iPad, iOS handles the authenticated download requests and may temporarily store them and the transferred bytes while Kater is suspended. The file receives no additional encryption from Kater. Delete the local copy from Downloads to reclaim storage. The server original stays in place.
- For a saved Jellyfin connection, Kater can preload posters, logos and backgrounds. The encrypted artwork cache is separate for each connection and profile. Temporary connections use memory only. In the foreground, Kater listens for library changes from the connected Jellyfin server and periodically checks for new items.
- Saved video, audiobook and music sources can reuse encrypted artwork. Kater checks unversioned covers again after a day. Each audio connection has up to 24 MiB for covers and previews, with a limit of 256 files. Music previews include up to 30 recent albums, 18 artists and 18 playlists. Kater can show these rows for up to seven days while reconnecting. These limits govern reuse. The system can evict cached data earlier and expired files can remain until cleanup.
- Removing a source clears its saved access, artwork and cached listings. Local preferences may remain. Server accounts and their history are managed separately by the server operator.
- Now Playing, notifications, connected displays and enabled system integrations can show the title being played. If you grant Shortcuts access, a shortcut can read the current title. Check what is visible before sharing a screenshot.

- On Apple TV, Top Shelf starts off. A single unlocked, unprotected profile can opt in. The extension can read local labels, images, progress and random action references in the app group. Anyone who can see the Home Screen may see them. Turn it off on shared screens. The 24-hour validity check limits display and does not guarantee deletion at that instant.
- TMDB matches expire after 180 days from the query. Missing or future dates invalidate a match. Kater checks use and cleans encrypted indexes and pending match-based Trakt transfers when the profile loads and while active. Physical cleanup requires the app to run, the profile to be opened and a successful write. Reopen each profile on each device when withdrawing access. Older queued local TMDB identifiers with no verifiable origin are discarded.

## Where requests go

| Action | Recipient and information |
| --- | --- |
| Connect a server or play a stream | The selected server, playlist provider and hosts of media, images and programme guides receive requests and can see your network address. A playlist may point to several hosts. Use trusted sources and HTTPS where available. |
| Sign in and watch | Jellyfin and Emby receive account and device information, media requests, progress and supported changes to favourites. Plex handles pairing and profile selection. Its media server receives playback and watched activity. Saved Plex titles in Kater stay local. |
| Listen to audiobooks | The chosen Audiobookshelf server receives sign-in requests, a random connection identifier, the client name and device family, catalogue and cover requests, audio ranges, listening time and playback positions. Kater does not send this history to Trakt or use it for video recommendations. |
| Browse or play a music library | Your chosen DroppedNeedle or Navidrome server receives the OpenSubsonic client name, a username with proof of sign-in or an API key, search terms, library and item identifiers, cover requests and audio ranges. The server and its proxy can infer playback. The operator controls logging, retention and access. Kater keeps the queue, recent collections and saved music selections on this device for the selected profile. Saving a title locally does not edit a server playlist. Removing a connection clears the saved Keychain credential for the active profile on this device. Revoke access on the server and contact the operator about its logs. See the [music library guide](PERSONAL-MUSIC.md#library-playback). |
| Prepare music in Kater Test | Opening an album or playlist can request the beginning of its first song. During playback Kater Test can also request the start of the next song. The music server can see those requests even if you never play the song. Preparation keeps a few seconds in memory and creates no persistent audio cache. |
| Browse a network folder | The selected host sees the requested folders and files. Restrict access to the folders you intend to use. Read the [network folder notes](BUILD-36.md) before using a shared network. |
| Identify a file | An explicit TMDB search sends the entered title, language, category and access token. Review the proposed title for private filenames before sending it. Kater does not submit the file itself or the folder permission. A selected TMDB ID can reach Trakt through local playback sharing or an explicit rating. [Removing a match](GUIDE.md#optional-file-identification) is separate from forgetting a token. |
| Connect Trakt | Playback sharing starts off. If enabled, Kater can submit title IDs, episode numbers, playback percentages and times. Ratings are sent on request. Unlinking removes local access and pending transfers. Manage existing activity at Trakt. |
| Use a previously saved subtitle | Search and automatic downloads are disabled. The player can read ranges from the selected media source to verify a file locally. It sends nothing to OpenSubtitles. [Clear old access](GUIDE.md#online-subtitles) in the current profile independently of the encrypted subtitle files. This does not revoke a remote session. |
| Enable community markers | The selected service receives the series ID and episode coordinates. TheIntroDB also receives the running time. Opening an external media link contacts its destination. |

Discovery can send local network requests. Media, guide and image URLs can contact further hosts. Xtream credentials may appear directly in URLs. Keep addresses out of screenshots and issues.

The provider controls retention of requests and account records. Review the [user guide](GUIDE.md) for individual service settings and removal options.

## Trakt access and deletion

Kater uses Trakt credentials to authorise requests for the active profile. The encrypted local record uses a Keychain key. Unlink the account to clear local access. The activity list is held in memory. Pending updates can remain in encrypted storage across restarts until acknowledged or cancelled. No separate Kater server holds this activity.

Open **Sources → Services & Privacy → Trakt** for the relevant profile. Cancel pending transfers to stop a queued update, or use **Unlink Trakt** to clear local access, activity and pending transfers. Kater requests revocation. If the service is unreachable, withdraw access through Trakt’s connected apps. Repeat on other devices with saved access. Remove existing watches or ratings at Trakt and direct requests concerning retained account data to [Trakt](https://trakt.tv/privacy). Read the [Trakt instructions](GUIDE.md#trakt) for controls and recovery.

## Sharing a report

When a saved connection is removed, Kater tries to remove its downloads and partial files. If cleanup is interrupted, the app can retry at the next opening of that profile's storage. A pending removal records only the connection identifier. Kater checks that the saved credential is gone before retrying. Cleanup depends on accessible storage and a successful write. Deleting a connection cannot remove copies exported to another app.

The [playback report](../Sources/MediaCore/PlaybackReport.swift) uses a fixed set of fields. These include the app build, OS version, playback state and route, engine, recovery, connection types and issue categories. It omits watched titles, stream links, account identifiers and raw error logs. You choose whether to copy or share it. Read the text first. Pasting it into a public issue makes those details public.

Use fictional titles for screenshots. Remove server names, local paths, IP addresses, personal names, account codes and signed links. Never attach a real playlist, full device log or app data folder. Report an exposed credential through [the private process](../SECURITY.md).

## Invitations and diagnostics

For private tests, request an invitation only if you want to be contacted. Provide a contact address privately and give permission to use it for the invitation via Apple. You can withdraw that request through [support](https://player.kater.cloud/support.html). Public issues are unsuitable for contact details or test logs.

During participation Apple automatically collects and shares usage and crash information with the developer. This cannot be turned off separately. Feedback and screenshots are voluntary. Use test media and remove personal information before sending feedback. Stop testing in TestFlight to end participation. See [TestFlight and Privacy](https://www.apple.com/legal/privacy/data/en/test-flight/) for Apple's processing.

## Release checks

The [privacy manifest](../Config/PrivacyInfo.xcprivacy) declares no tracking and records app preferences, container and user-selected file timestamps, free space and elapsed retry intervals. [TV](../Config/TV/PrivacyInfo.xcprivacy) has no local file picker. [Top Shelf](../Config/TopShelf/PrivacyInfo.xcprivacy) has no declared required-reason API use. [Archive verification](../scripts/testflight.py) checks this file in each packaged app. Before distribution, inspect Xcode’s combined privacy report for the exact build, confirm the practices of enabled services and dependencies, and complete [Apple’s privacy disclosures](https://developer.apple.com/app-store/app-privacy-details/). TestFlight feedback and crash reporting follow Apple’s separate process.
