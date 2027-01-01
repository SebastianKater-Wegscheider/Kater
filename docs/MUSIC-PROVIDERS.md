# Two music servers with one fictional collection

31 December 2026 · [DroppedNeedle](https://github.com/SebastianKater-Wegscheider/Kater/issues/190) · [Navidrome](https://github.com/SebastianKater-Wegscheider/Kater/issues/191) · [Music review](https://github.com/SebastianKater-Wegscheider/Kater/issues/200)

## What ran

MediaCore on macOS read the same three silent FLAC files through [DroppedNeedle 3.5.0](https://github.com/DroppedNeedle/DroppedNeedle/releases/tag/v3.5.0) on Linux arm64 and [Navidrome 0.66.0](https://github.com/navidrome/navidrome/releases/tag/v0.66.0) on macOS arm64. Both used disposable accounts, denied external traffic and used a local URL prefix. Only the OpenSubsonic readers were given credentials. No catalogue session, remote acquisition, scrobbling or playback report was required. The server still sees library searches and file reads. A relay range proves that the selected file is readable. Audible output and hardware controls require separate checks.

| Observation | DroppedNeedle | Navidrome |
| --- | --- | --- |
| First connection | Disabled app access produced a distinct failure. With access enabled a listener with no holdings saw an empty library. | A named account connected before indexing. A player key also worked after indexing. |
| Server address | Root under a proxy prefix, trailing slash, `/subsonic` and `/subsonic/rest` with and without a final slash passed after the fix. | The supplied prefix remained intact. The URL tests also cover a prefix ending in `rest`. |
| Playback access | A disposable device password for a listener with one assigned album opened all three files. | Named login and player key opened all three files. |
| Rotation | After removal the old password returned a sign-in error. A replacement worked for the same listener. | Revoking the first player key produced a sign-in error. The second worked. |
| Outage | Stopping the isolated proxy produced an offline error. Navidrome still answered. | Stopping the local process produced an offline error. DroppedNeedle still answered. |
| Distinct account | A second listener with no assignments had no artists, albums or matching tracks. | A second listener restricted to an empty library saw the public playlist name with zero entries. |
| Artwork | The server generated artwork for the album. A different scope could not reuse the artwork ID. | The release had no artwork. No embedded cover was supplied to either service. |
| Playlists | No list in this collection. No versioned write or reorder test. | A non-owner saw the author's sequence with two occurrences of the same recording. The editor reported a complete, read-only snapshot. |

The initial failure was a valid pasted DroppedNeedle REST base that acquired a second suffix. Only this provider normalises the two adjacent final components. A bare `/rest` remains a valid prefix. The saved library and the independent catalogue derive their addresses from the same resolver.

The two libraries returned a release ID distinct from the release-group ID and a recording ID on each track. Both returned disc/position pairs 1/1, 1/2 and 2/1. Searching for *Fähre* found two tracks. For each file the loopback player received HTTP 206 with exactly 64 bytes beginning with the FLAC signature. With album metadata present, the matching model produced three rows, each with a second copy, and selected the preferred provider in both directions. A missing edition, missing metadata or restricted profile must never be treated as an equivalent copy.

## Online playback

Kater leaves the codec and bitrate to the server by default. It sends neither `format` nor `maxBitRate`. Supported originals, including FLAC and 320 kbps MP3, can play directly. The player can start before the response is complete. For seekable originals it can request distant ranges. Seeking in a progressive conversion depends on the known length and recent audio in memory.

The DroppedNeedle setting `connect_apps.transcode_max_bitrate_kbps` limits **conversion output** server-wide. It does not force direct playback through an encoder. To limit bandwidth on one installation, a [private test build](KATER-TEST.md#one-time-setup) can request MP3 with a specific `maxBitRate` on its DroppedNeedle connections. Kater checks actual MP3 frames only in this mode. If an encoder is unavailable or the server ignores the limit, playback stops instead of sending the original to the player. Navidrome and downloads are independent of this preference.

These are server source checks and local synthetic tests. The earlier paired deployment has not been rerun with this playback policy.

- **DroppedNeedle 3.6.0** requires [Connect Apps](https://github.com/DroppedNeedle/DroppedNeedle/blob/v3.6.0/server/kernel/src/runtime_config/sections/access.rs#L363-L412) with `subsonic_enabled` and a valid music app login. For conversion, the operator needs `transcoding_enabled` and an FFmpeg build with the MP3 encoder. The [transcode decision](https://github.com/DroppedNeedle/DroppedNeedle/blob/v3.6.0/server/media/src/stream/transcode.rs#L282-L358) uses the source codec and rate, client request and server settings. The [Subsonic response](https://github.com/DroppedNeedle/DroppedNeedle/blob/v3.6.0/server/compat/src/subsonic/stream.rs#L378-L444) can be HTTP 200 without ranges or a length.
- **Missing recordings in the private build** need a configured, authorised DroppedNeedle `streaming_source` plugin. The [stream route](https://github.com/DroppedNeedle/DroppedNeedle/blob/v3.6.0/server/compat/src/subsonic/media.rs#L283-L331) requires [a track prefix](https://github.com/DroppedNeedle/DroppedNeedle/blob/v3.6.0/server/compat/src/subsonic/ids.rs#L41-L56). Use `tr-` followed by the MusicBrainz **recording** UUID. Only a [local miss for the authenticated caller](https://github.com/DroppedNeedle/DroppedNeedle/blob/v3.6.0/server/compat/src/audio.rs#L30-L61) can fall through. An access refusal cannot. The [plugin host](https://github.com/DroppedNeedle/DroppedNeedle/blob/v3.6.0/server/plugins/src/capabilities/stream.rs#L165-L203) passes the recording ID and user ID to eligible plugins and checks their answers. A missing answer leaves the recording unavailable. The [media gateway](https://github.com/DroppedNeedle/DroppedNeedle/blob/v3.6.0/server/media/src/stream/gateway.rs#L555-L725) applies file access rules and may spool an entire plugin URL to a temporary file before transcoding. That can delay first playback. Kater never needs the plugin URL or its credentials.
- **Navidrome 0.66.0** resolves the [requested codec and bitrate](https://github.com/navidrome/navidrome/blob/v0.66.0/server/subsonic/stream.go#L23-L53) for the current player. The [streamer](https://github.com/navidrome/navidrome/blob/v0.66.0/core/stream/media_streamer.go#L158-L216) can serve ranges on seekable output or write a non-seekable stream. The player account and server need a working MP3 conversion path for the FLAC fixture.

Run `python3 scripts/check-music-playback.py` for muted playback from generated test signals. The progressive fixture holds the connection open until the player clock advances. The test uses local FFmpeg to convert WAV and ALAC, or silent MPEG frames if FFmpeg is unavailable. Use `python3 scripts/check-music-downloads.py` to check original-file downloads separately.

## Reproduce locally

1. Run `python3 scripts/music_samples.py .local/pair-media` with FFmpeg on the path. Supply a new directory. It contains two discs of *Über den Fluss* by Mara Vé. Each of the three files contains five seconds of silence.
2. Use disposable instances with a local-only collection and no external integrations. Expose Navidrome under `/private/music/` on loopback port 18961 and DroppedNeedle under the same prefix on port 18962. Keep logs private. Do not direct these tests at an existing collection. The test only addresses loopback.
3. In DroppedNeedle enable its OpenSubsonic interface, scan the directory with local tags, and assign the album to `listener` only. Create the listener's first device password, revoke it and create another. Give `second` a separate device password and no library items.
4. In Navidrome give `listener` access to the indexed library. Give `separate` access only to an empty library. As another user create one shared playlist containing *Night Windows*, *Die Fähre*, *Night Windows* in that order. Issue two player keys for `listener` and revoke the first.
5. In an ignored directory accessible only to the tester, store one disposable value per file. Use `device`, `old-device` and `empty` for the working, revoked and second listener's device passwords. Use `login`, `key`, `old-key` and `separate` for the Navidrome listener password, working and revoked player keys, and restricted listener password. Never commit these files or put secrets on the command line.
6. Run `KATER_MUSIC_PAIR="$PWD/.local/music-pair" scripts/test.sh --filter VersionedMusicTests` with the directory from step 5. The tests only read the prepared fixtures. Separately test initial setup, a disabled service, empty collection and outages by staging those conditions before login. Restore the services before running the paired tests again. Dispose of the instances and their credentials after testing.

## Scope of the evidence

Older extension responses, incomplete playlists, permission failures and rate limits also have isolated transport or fixture tests. No older binary, arbitrary custom server, external catalogue results, downloads or hardware playback are certified by this run. See [Connect Music](../design/CONNECT-MUSIC.md), [credential recovery](../design/RECONNECT-MUSIC.md), [playlist controls](../design/MANAGE-MUSIC.md) and [personal build boundaries](PERSONAL-MUSIC.md).
