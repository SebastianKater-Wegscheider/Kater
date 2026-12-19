# Privacy in Kater

[App privacy policy in English and German](https://player.kater.cloud/app-privacy.html) · [Website and email](https://player.kater.cloud/privacy.html) · [Contact and support](https://player.kater.cloud/support.html)

Kater works with your existing accounts. It has no separate Kater account, analytics service or advertising SDK. Open **Privacy in Kater** before signing in or from the services settings to read the in-app summary offline. The information below describes the current source build. Features depend on the platform and selected player.

## What stays on the device

- Remembered connections use Keychain for access details. The [local store](../Sources/MediaCore/Vault.swift) encrypts saved listings and pending playback updates. You can connect for one session instead. Household profiles keep separate libraries and preferences. A profile PIN is an access control inside the app.
- A [download](../Sources/MediaCore/Downloads.swift) stores the original media file in the app’s private directory and excludes it from backup. The file receives no additional encryption from Kater. Delete the local copy from Downloads to reclaim storage. The server original stays in place.
- Removing a source clears its saved access and cached listings. Local preferences may remain. Server accounts and their history are managed separately by the server operator.
- Now Playing, notifications, connected displays and enabled system integrations can show the title being played. If you grant Shortcuts access, a shortcut can read the current title. Check what is visible before sharing a screenshot.

## Where requests go

| Action | Recipient and information |
| --- | --- |
| Connect a server or play a stream | The selected server, playlist provider and hosts of media, images and programme guides receive requests and can see your network address. A playlist may point to several hosts. Use trusted sources and HTTPS where available. |
| Sign in and watch | Jellyfin and Emby receive account and device information, media requests, progress and supported changes to favourites. Plex handles pairing and profile selection. Its media server receives playback and watched activity. Saved Plex titles in Kater stay local. |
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

The [playback report](../Sources/MediaCore/PlaybackReport.swift) uses a fixed set of fields. These include the app build, OS version, playback state and route, engine, recovery, connection types and issue categories. It omits watched titles, stream links, account identifiers and raw error logs. You choose whether to copy or share it. Read the text first. Pasting it into a public issue makes those details public.

Use fictional titles for screenshots. Remove server names, local paths, IP addresses, personal names, account codes and signed links. Never attach a real playlist, full device log or app data folder. Report an exposed credential through [the private process](../SECURITY.md).

## Release checks

The [privacy manifest](../Config/PrivacyInfo.xcprivacy) declares no tracking and records reasons for app preferences, file timestamps and disk space queries. [Archive verification](../scripts/testflight.py) checks this file in each packaged app. Before distribution, inspect Xcode’s combined privacy report for the exact build, confirm the practices of enabled services and dependencies, and complete [Apple’s privacy disclosures](https://developer.apple.com/app-store/app-privacy-details/). TestFlight feedback and crash reporting follow Apple’s separate process.
