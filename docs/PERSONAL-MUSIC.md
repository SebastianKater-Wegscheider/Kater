# Personal music connections

This is a technical review of the development client. Check the [service decisions](https://github.com/SebastianKater-Wegscheider/Kater/issues/187) separately before distribution. The client does not supply a server, service account or music.

## Library playback

[OpenSubsonic](https://opensubsonic.netlify.app/docs/endpoints/) is the only library protocol. The configured host receives the player identifier, username and salted login proof or a supported API key. See [the paired server checks](MUSIC-PROVIDERS.md) for the supported URL suffixes. A DroppedNeedle connection uses the [music app password](https://droppedneedle.com/docs/how-music-apps-connect) and the server’s Subsonic base. Navidrome has its own connection. Never send credentials between them.

- Ping and extension discovery check the connection. Browse sends paging or item IDs for artists, albums and playlists. Search sends the submitted words. Cover and stream requests send item IDs and may include byte ranges. Online playback [uses the server quality unless a private build sets a limit](MUSIC-PROVIDERS.md#online-playback). Authorised offline copies use a separate original-file operation. Even a server with no playback reporting can infer activity from these reads.
- The transport creates private sessions without a shared HTTP cache, cookie jar or credential store. It refuses redirects. The local playback lease supplies the player with a short-lived URL on the device. Never put its URL, the upstream query, credentials or a provider error body in diagnostics, saved queues or sync.
- A server, its proxy or operator may log requests, including query parameters. The operator controls retention and access. Use HTTPS and a dedicated revocable credential. A change of profile or server invalidates outstanding work.

## Optional catalogue in Kater Test

The [3.5.0 schema](https://github.com/DroppedNeedle/DroppedNeedle/blob/v3.5.0/server/openapi/openapi.json) and [device grant](https://www.rfc-editor.org/rfc/rfc8628) define the contract. The private development target and debug tests can compile this client. The regular release build excludes it. The library never initiates a catalogue login. See [the device walkthrough](../design/CONNECT-CATALOGUE.md).

1. The operator registers the public Kater Test client for code sign-in with a device session. No embedded client secret, administrator password or callback address is needed. The service must advertise the same HTTPS address and proxy prefix used by the library. Loopback HTTP for controlled fixtures is restricted to simulator and Mac debug builds.
2. On explicit consent the same server receives a device grant request with the client ID and app name. The browser handles login and approval. Compare the code, server and account. The short code expires. Only the private polling request carries the device code. The server can deny, slow down or expire the grant.
3. The resulting bearer credential inherits the user’s full role, including administrator access when applicable. It does not have a read-only scope. Check the username and current profile on the server. Bind reuse to the local household profile, exact server, connection and remote user. Retain the credential only in the device Keychain. Stop local access separately from revoking the session on the server.
4. Opening the catalogue loads optional popular albums and trending artists. Explicit searches send the words to the chosen server with all three music categories. The server may query other services including MusicBrainz and ListenBrainz. Opening an artist sends the artist ID to the same catalogue for releases and, when there is a choice of albums, for its [most played albums](https://github.com/DroppedNeedle/DroppedNeedle/blob/v3.5.0/server/openapi/openapi.json). The server may query its configured listening service. Kater orders only the matching release groups on the first page. Without a prompt answer it keeps the original order. Its cover routes receive identifiers. Ignore arbitrary image URLs. Neither search nor selecting a result may change membership, follow an artist, report playback or request an item.
5. The operator and any upstream services control retention. Verify their policies, regional access and media permissions before enabling the connection. An API response is technical evidence only. No distributed capability, production account, approval or licence is established by the synthetic tests.

Run the injected transport cases with `scripts/test.sh --filter DroppedNeedle`. They cover form encoding, isolation, expiry, delay, refusal, a changed account, scoped restoration, partial replies, cover routing and HTTP errors. They exercise the real client against an in-process service using fictional data. They do not operate a real account.

## A single personal request in Kater Test

The private client implements two writes under the [3.5 request contract](https://github.com/DroppedNeedle/DroppedNeedle/blob/v3.5.0/server/openapi/openapi.json). Use only a service and sources authorised for the exact selection. The configured server decides how to fulfil the request. An operator or privileged account can allow immediate fulfilment. Review the [server lifecycle](https://droppedneedle.com/docs/how-a-request-moves) before enabling a connection.

- A song sends a recording ID, artist and title. Where supplied, album, release group, release, artist ID and duration identify the version. An album sends a release-group ID, artist, title and optional year. The server chooses an edition. Artist following and automatic future releases are both false. A connected service can record request metadata and pass it to other services.
- The [held-copy branch](https://github.com/DroppedNeedle/DroppedNeedle/blob/v3.5.0/server/acquire/src/requests/service/held_add.rs) matters even when the selection was missing. A recording that arrived in the meantime can add its existing album to the listener’s library, subject to approval. An incomplete album can cause a request for the remaining music. No Save, search, favourite, playlist, login or membership control invokes this path.
- The app can ask for active requests with `mine_only=true`. The caller’s role determines the history query. Administrators must send `requester=mine`. Members and trusted users must omit that parameter. A shared request can include another requester’s details. Discard these fields. Treat foreground events as refresh hints only.
- Store an uncertain attempt before a confirmed write. Keep personal decisions separate from playback checks. Never automatically repeat a POST after timeout, cancellation, quota refusal or missing acknowledgement. An imported status still needs a library check. The app does not search for a download source, operate transfers or edit server approval policy.

The [development decision](https://github.com/SebastianKater-Wegscheider/Kater/issues/187#issuecomment-8248896078) applies across all four platforms. Keep public distribution excluded. Run `scripts/test.sh --filter MusicRequestTransport` to exercise the client without a live submission.

## Choosing a playback library

With both providers connected, a listener can leave Navidrome selected and choose a DroppedNeedle catalogue separately. The service receives the request. Both selected libraries can receive a lookup for that item. Each result needs its own library ID and version match. An artist search cannot subscribe to releases. Missing membership, a different edition, a history entry or an unavailable server never proves playback access. A request can cover a release group without guaranteeing a specific pressing.

The app reads the first 100 history rows alongside active requests. The private journal keeps up to eight recent submissions on this device. A missing reply does not cause resubmission. Check the owning service if a status stays uncertain. The [simulator comparison](../design/PERSONAL-CATALOGUE.md) distinguishes these checks from an external service or hardware trial.

### Listening to an exact result

On iPhone, iPad, Mac and Apple TV, opening a catalogue recording checks the connected libraries. Multiple matches require a choice. For a missing recording Kater Test can try the same DroppedNeedle account’s [authorised streaming source](MUSIC-PROVIDERS.md#online-playback). The recording ID goes to the music server with the library login. The provider may see the recording and listener. This playback route never submits a media request. A streaming-only queue disappears on relaunch.

Choosing an album opens the track list. Select a song to start it without leaving the album, or choose Play Album. If the song cannot play, [retry or review a request below that song](../design/PLAY-FROM-ALBUM.md). When available, Kater queues the remaining tracks in order. For an individual search result the player starts first and adds the rest only when it can identify the album and occurrence. It prepares a single successor after playback advances. The server can observe this read even when the listener skips.

Choose Send Request for status only. Request & Play waits up to two minutes on the detail page after an explicit submission. An accepted reply and a fresh exact match on the same connection are required. Stopping the wait, navigating away, entering the background, switching accounts or choosing another playback action prevents automatic start. The request remains with the server. A later arrival can be started manually. See the [walkthrough](../design/PLAY-WHEN-READY.md) for examples.

### Short-lived preparation

The library and catalogue keep recent presentation results in memory per signed-in reader for 8 and 12 seconds respectively. Cross-library matching checks at most three album editions concurrently per reader. It reuses edition metadata for eight seconds and verifies each track against that edition again. Matching catalogue images can share a transfer and up to 12 MiB of recent image data for 90 seconds. These windows control reuse. No search terms or catalogue images are saved to disk. Failed or incomplete catalogue searches can be retried immediately. Request review, changes in personal activity and waiting for import use fresh reads.

After a brief pause on catalogue results or an album, Kater Test may look up the first two songs by title in the selected library. The server sees those searches. Browsing does not start audio or submit a media request. Opening a library album or playlist can also prepare the beginning of the first track in memory. Kater delays this read for 350 ms, avoids cellular, expensive and constrained connections and allows two seconds to open. It suspends the transfer after about 64 KiB of verified audio and drops unused preparation after eight seconds. A server may encode more than the player consumes. The library operator can see the stream request even if you leave without playing. Kater reuses it only for that track and reader, including when a selection arrives while the server is still opening the stream.

Opening Kater Test restores the selected music account without waiting for all downloaded originals to pass verification. A stored offline queue remains private until its files are checked. Starting something else supersedes the pending queue. The original files and their integrity checks stay unchanged.

## Favourite songs and playlists in Kater Test

The [song options walkthrough](../design/EDIT-MUSIC.md) covers a library write. Favourites live on the selected music server. Save for Later is local. Neither operation asks a catalogue for media. Closing a player or viewing an incomplete album never adds tracks to a server, and removing one entry from a playlist never deletes a media file.

The development editor uses the library session and requires the OpenSubsonic formPost extension. It sends star, unstar, createPlaylist and updatePlaylist as URL-encoded POST bodies. The private transport refuses redirects. The server sees the affected IDs and, for creation, the chosen name. It can log them. There is no separate token for edits. Removing the library invalidates the session and its editor.

- Read the current favourite songs before and after the change. A rejected write leaves the previous selection in place. A missing favourite permission must leave playlists usable.
- Require an owner, revision, explicit writable response and a complete list before modifying it. Match the visible ordering on entry, confirm the occurrence, then compare its name, owner, revision and complete ordered IDs again immediately before sending. Use a single index for removal. A move sends the full sequence including duplicates. An append sends just the new track. Check the returned list before accepting a change.
- These endpoints have no atomic conditional write. A change between the last read and submission remains possible. A mismatch or lost response requires another read. Never automatically repeat a write. Read-only and incomplete lists may still be played.

Compare the server contracts for [DroppedNeedle 3.5.0](https://github.com/DroppedNeedle/DroppedNeedle/blob/v3.5.0/server/compat/src/subsonic/playlists.rs) and [Navidrome 0.66.0](https://github.com/navidrome/navidrome/blob/v0.66.0/server/subsonic/playlists.go). Start the local service with `python3 scripts/music_fixture.py --personal --port 18952`. Each MusicEditUITests method needs a fresh simulator and a separate library path. The fixture serves only fictional data on loopback.

## Choosing a library for a song

Search all connected libraries to compare a recording. More shows a source picker only for verified copies of the same recording and edition. Initially the selected library wins where available. Choosing a source affects that search row until you change the search or its connections. It does not interrupt playback. Start the song to use that library for playback and subsequent actions.

Kater compares provider-supplied identifiers, release, year, disc, position, duration, artist and titles on the device. Missing or conflicting metadata leaves separate results. Ordered playlists retain every occurrence. Before a personal catalogue request, Kater checks the libraries connected to the active profile again. A library that cannot be checked does not establish that the music is missing.
