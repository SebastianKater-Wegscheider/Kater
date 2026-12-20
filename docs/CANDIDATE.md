# First release candidate

Build 43 · The [private alpha](../ALPHA.md) focuses on one evening across devices. The [hybrid build](HYBRID-TESTFLIGHT.md) retains AVPlayer, mpv and SMB. This matrix covers the wider release. A check in the [roadmap](../ROADMAP.md) records the specified engineering evidence. Nothing on this page constitutes release approval. Signing, redistribution review, device acceptance and the second-person field test remain open.

[Live TV browsing](BUILD-38.md) and [large playlist organisation](BUILD-39.md) are included. Check the original playlist switch, hidden groups, manual stream choice, saved navigation and remote focus during a real provider refresh.

## Acceptance by source

| Source | Sign-in and search | Playback and history | Offline and limits |
| --- | --- | --- | --- |
| Jellyfin | Enter a server address and credentials or approve Quick Connect. Search films, series, episodes and people. Choose a connection to distinguish libraries. | Choose a version on the detail page. Direct playback takes priority. The connection that owns the file receives its progress. A conflict requires a choice. | An encrypted index can remain visible during an outage. A rejected login hides that library. A permitted original can be downloaded on Mac, iPhone and iPad. A cached poster alone cannot play offline. |
| [Audiobookshelf on iPhone](GUIDE.md#audiobookshelf-on-iphone), experimental | Connect a server and choose whether to show the books. | Check single and multi-file playback, progress conflicts and [Now Playing with and without covers](../ROADMAP.md#audiobook-covers-on-iphone). | Recheck after locking the phone, changing audio routes and reopening the app. |
| Emby, experimental | Manual server address or Emby Connect code. Connect offers HTTPS servers only. | Scoped episode resume and acknowledged stop on an Emby-shaped test server. | Online playback. Live account and server-version checks remain open. |
| Plex, experimental | Pair by code, choose a Home profile, then an owned or shared HTTPS server. | Direct single-part files, embedded tracks, chapters, skip markers and progress in [fixtures](BUILD-33.md#plex). | Local saved titles only. No downloads, stacked files, external tracks or server conversion. Real Plex acceptance is outstanding. |
| M3U with optional XMLTV | Add a playlist and guide. Search stations, current shows and scheduled programmes. Identical channels retain their source labels. | Tune one live stream at a time. Return to the last successfully opened channel. No server film progress is sent. | Listings and favourites can survive an outage. Live streams and eligible catch-up programmes require the provider. A guide outage can leave old listings visible. |
| Xtream | Enter the server and account. Use the same channel and programme search. | Live TV only. Use the in-player guide or favourites to change channels. | Same network and guide limits as M3U. Provider catch-up and concurrent playback require separate acceptance. |
| Files & Folders | Select a readable file or directory through the system picker. Browse the local index separately and correct a title if needed. | Open an indexed file with supported sidecars. Keep its position with the local library. Removing a location leaves the originals in place. | Requires a readable, locally available file. Reconnect a moved folder or drive and rescan. A file-provider placeholder can require a network connection. |
| [SMB and NFS](BUILD-36.md) | Enter a share or export, browse folders and search indexed files. SMB supports a named account or guest. NFSv3 uses anonymous access. | Direct playback through a local byte-range endpoint with saved favourites, corrections, subtitles and resume. | Online access is required. Verify discovery, sleep, network permission prompts, a real NAS and device playback before release. |
| WebDAV | Connect an HTTPS folder with a username and app password. Index and browse files alongside other file locations. | Play one selected file through a temporary local address. Reconnecting the same account preserves its file identifiers. | Requires network access. Local Nextcloud playback passed on Mac. Remote deployments and mobile playback still require acceptance. |

## Platform scope

| Platform | Included in acceptance | Required evidence before launch |
| --- | --- | --- |
| iOS and iPadOS 26+ | Server and live playback, Files, touch controls and system playback integration | Phone and tablet layouts, background transitions, gestures, audio routes, VoiceOver and picker permission changes |
| macOS 26+ | Server and live playback, Files, keyboard and mouse controls and separate video window | Sandboxed bookmark renewal, window focus, wake and audio route changes |
| tvOS 26+ | Server and live playback, Siri Remote navigation, subtitles, guide and account management | Hardware HDR and frame-rate switching, focus recovery, latency, sleep and remote scrubbing. No local folder picker. |

Use the [playback matrix](PLAYBACK.md) for codec and route exceptions. The player variant must be identified in every acceptance report. A successful unsigned archive validates compilation and packaging. It does not settle third-party licence, signing or store eligibility. See [LGPL build evidence](LGPL-BUILD.md) and [the alpha procedure](../ALPHA.md).

## Comparison and follow-up

The [Infuse feature list](https://firecore.com/infuse) includes direct file shares, provider drives, metadata enrichment, server integrations and library synchronisation. Kater's first candidate prioritises Jellyfin, live television and device-local files. Cross-device continuity for server titles depends on the server account. The [Infuse release notes](https://firecore.com/releases) for 8.5.1 through 8.5.12 highlight several useful regression cases. Verify the selected cut after a fallback, resume an interrupted transfer during a scan, check brightness while scrubbing and distinguish direct playback from server conversion in diagnostics.

The following service checks are independent. Each needs a documented sign-in method, supported platform list, data sent, permitted use, sign-out behaviour and a successful service-specific fixture or approved test account. Public API documentation alone does not establish access. No external provider credentials were used for this review.

### Servers, network shares and handoffs

- [x] Emby manual playback and Connect pairing against [dedicated fixtures](BUILD-32.md) (C2)
- [ ] Authorised Emby server, real TV code and profile tests (C4)
- [x] Plex pairing, Home profile and local or remote server selection in isolated fixtures (C3)
- [ ] Authorised Plex account, TV link, shared libraries and network routes (C4)
- [ ] SMB 2/3 discovery, domain login and wake on a real NAS (E5)
- [x] [Nextcloud 35.0.4 over HTTPS](BUILD-35.md#nextcloud) on loopback with a disposable account (E6)
- [ ] NFS export and reconnect on a real NAS (E7)
- [ ] SFTP browsing and playback (H1)
- [ ] UPnP/DLNA discovery and playback (H1)
- [ ] Implicit FTPS server and certificate checks (H1)
- [ ] Explicit FTPES server and certificate checks (H1)
- [ ] Plain FTP risk disclosure and opt-in (H1)
- [ ] Google Cast receiver and local return (H3)
- [ ] AirPlay receiver and local return (H3)
- [ ] AirDrop import and transfer cancellation (H4)
- [ ] CarPlay audio and entitlement checks (H6)

### Library services

- [x] TMDB metadata opt-in, local attribution and fixture tests (E4)
- [ ] Authorised TMDB token, provider terms and live metadata acceptance (I3)
- [ ] iCloud account changes, conflict resolution and fresh-device restoration (F1–F2)
- [x] Trakt [profile sign-in, scrobbling, ratings and recovery](BUILD-35.md#trakt) with a simulated service (F3)
- [ ] Registered Trakt application, live account, service terms, privacy review and device approval (I3)
- [x] [Build 34](BUILD-34.md) fixture coverage for OpenSubtitles. Build 40 disables all online requests and keeps [previously saved tracks](GUIDE.md#online-subtitles).
- [ ] Before restoring online search, register Kater as an application, confirm [terms and limits](LICENSE-REVIEW-40.md#services-and-content) and test the registered client on devices (F4, P3, I3). This is separate from the offline beta.
- [x] IntroDB.app lookup, ambiguous cut rejection and manual suggestions (F5)
- [x] TheIntroDB.org lookup with duration filter and manual suggestions (F5)
- [ ] IMDb display rights and attribution (F6)
- [ ] Rotten Tomatoes display rights and attribution (F6)
- [x] TMDB ratings and attribution in the file lookup flow (F6)

### Cloud storage

Each provider is outside the initial release scope. No app registration or provider account is assumed. Record permissions, pagination, range reads, revocation and download policy separately.

- [ ] Google Drive (G2)
- [ ] OneDrive (G2)
- [ ] Dropbox (G2)
- [ ] Box (G5)
- [ ] pCloud (G5)
- [ ] MEGA (G5)
- [ ] Yandex Disk (G5)
- [ ] Aliyun Drive (G5)
- [ ] Baidu NetDisk (G5)
- [ ] 115 Drive (G5)
- [ ] 123 Drive (G5)
- [ ] GuangYaPan (G5)
