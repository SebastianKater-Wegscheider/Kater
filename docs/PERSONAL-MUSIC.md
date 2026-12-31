# Personal music connections

This is a technical review of the development client. Check the [service decisions](https://github.com/SebastianKater-Wegscheider/Kater/issues/187) separately before distribution. The client does not supply a server, service account or music.

## Library playback

[OpenSubsonic](https://opensubsonic.netlify.app/docs/endpoints/) is the only library protocol. The configured host receives the player identifier, username and salted login proof or a supported API key. A DroppedNeedle connection uses the [music app password](https://droppedneedle.com/docs/how-music-apps-connect) and the server’s Subsonic base. Navidrome has its own connection. Never send credentials between them.

- Ping and extension discovery check the connection. Browse sends paging or item IDs for artists, albums and playlists. Search sends the submitted words. Cover and original stream requests send item IDs and may include byte ranges. Even a server with no playback reporting can infer activity from these reads.
- The transport creates private sessions without a shared HTTP cache, cookie jar or credential store. It refuses redirects. The local playback lease supplies the player with a short-lived URL on the device. Never put its URL, the upstream query, credentials or a provider error body in diagnostics, saved queues or sync.
- A server, its proxy or operator may log requests, including query parameters. The operator controls retention and access. Use HTTPS and a dedicated revocable credential. A change of profile or server invalidates outstanding work.

## Optional catalogue in Kater Test

The [3.5.0 schema](https://github.com/DroppedNeedle/DroppedNeedle/blob/v3.5.0/server/openapi/openapi.json) and [device grant](https://www.rfc-editor.org/rfc/rfc8628) define the contract. The private development target and debug tests can compile this client. The regular release build excludes it. The library never initiates a catalogue login. See [the device walkthrough](../design/CONNECT-CATALOGUE.md).

1. The operator registers the public Kater Test client for code sign-in with a device session. No embedded client secret, administrator password or callback address is needed. The service must advertise the same HTTPS address and proxy prefix used by the library. Loopback HTTP for controlled fixtures is restricted to simulator and Mac debug builds.
2. On explicit consent the same server receives a device grant request with the client ID and app name. The browser handles login and approval. Compare the code, server and account. The short code expires. Only the private polling request carries the device code. The server can deny, slow down or expire the grant.
3. The resulting bearer credential inherits the user’s full role, including administrator access when applicable. It does not have a read-only scope. Check the username and current profile on the server. Bind reuse to the local household profile, exact server, connection and remote user. Retain the credential only in the device Keychain. Stop local access separately from revoking the session on the server.
4. Opening the catalogue loads optional popular albums and trending artists. Explicit searches send the words to the chosen server with all three music categories. The server may query other services including MusicBrainz and ListenBrainz. Its cover routes receive identifiers. Ignore arbitrary image URLs. Neither search nor selecting a result may change membership, follow an artist, report playback or request an item.
5. The operator and any upstream services control retention. Verify their policies, regional access and media permissions before enabling the connection. An API response is technical evidence only. No distributed capability, production account, approval or licence is established by the synthetic tests.

Run the injected transport cases with `scripts/test.sh --filter DroppedNeedle`. They cover form encoding, isolation, expiry, delay, refusal, a changed account, scoped restoration, partial replies, cover routing and HTTP errors. They exercise the real client against an in-process service using fictional data. They do not operate a real account.
