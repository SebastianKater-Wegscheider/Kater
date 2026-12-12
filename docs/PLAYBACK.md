# Playback checks

## Repeat the Mac experiment

Use the repository root in each terminal. These helpers use generated colour bars and a quiet tone. They never need an existing library, subscription or account. Keep the two loopback ports free. The local Jellyfin instance uses its own data, configuration, library, randomly generated test password and logs in the ignored `.local` directory. Do not share that directory.

1. Run `scripts/fixtures.sh` with FFmpeg 8 and libx264. This creates a 25-minute H.264/AAC MP4, an MKV with two audio tracks and an English subtitle cue at 18:42, and HLS segments. The two audio tracks carry the same tone with different language metadata.
2. Start `python3 scripts/provider.py`. The playlist is at `http://127.0.0.1:18791/channels.m3u`. The provider simulates three channels, one missing guide entry and a one-connection limit for continuous TS. HLS uses a separate rolling playlist. The busy endpoint deliberately returns HTTP 429.
3. In a separate terminal run `scripts/jellyfin.sh "/path/to/Jellyfin.app"` with the [official Mac server](https://repo.jellyfin.org/files/server/macos/latest-stable/arm64/). The server binds to 127.0.0.1 on port 18792. On first setup only, run `python3 scripts/seed-jellyfin.py` after startup. Wait for the library scan to finish. The helper refuses an already configured server.
4. Run `PLAYER_FIXTURES=1 scripts/test.sh`. Two independent sessions use the temporary Jellyfin user. The tests deliberately change only this user's progress and selected tracks. Keep the fixture ports reserved for these scripts.
   Run `scripts/check-recovery.sh` separately after the tests finish. Two processes exercise AVPlayer, the app's library, temporary Keychain storage and recovery after an abrupt exit. The probe revokes one test session and changes the test movie's position. It resets the movie and removes the temporary connection on success.
5. Build with `scripts/build-mac.sh` and launch `open --stdout "$PWD/.local/frame.log" .local/Player.app --args --local-fixtures` with Player closed. Only a debug build accepts this option. It connects the two local fixtures in memory. Selecting a title or channel writes the method and AVKit time to ready-for-display to the specified log. Never use private source URLs on a command line.
6. Quit Player. Run `swift run PlaybackProbe` for five sets of MP4, HLS and continuous TS. Run `swift run PlaybackProbe --soak` for an initial tune, ten switches and 30 minutes on the last channel. Leave both the fixture provider and the Mac awake. The probe checks for fresh decoded frames, a six-second post-start stall, busy responses and leftover upstream connections. Do not simultaneously play either of the first two channels in the app.
7. Quit the test server and provider with Control-C. Keep the generated files for another run or remove the isolated test directory after stopping both processes and unmounting any disk image inside it.

## Mac observations

Development build 0.1.0 (1), Apple silicon Mac, macOS 26.6.2, Swift 6.3.3, local loopback. Jellyfin 12.4.0, FFmpeg 8 and synthetic 426 × 240 video. No production service was queried. These results cover a small, low-bitrate sample.

| Playback path | First selection | Next five starts in seconds | Warm median | Warm maximum |
| --- | ---: | --- | ---: | ---: |
| Jellyfin MP4, direct play | 0.889 | 0.363, 0.229, 0.228, 0.245, 0.243 | 0.243 | 0.363 |
| HLS live playlist, from Home | 0.327 | 0.239, 0.277, 0.229, 0.293, 0.278 | 0.277 | 0.293 |

The Mac view observes AVPlayerView's ready-for-display signal from the selection action. These measurements exclude app launch and are a proxy for the first visible frame. HLS starts from Home do not measure changing channels mid-playback. Retest on a local network with representative media.

- The original continuous HTTP transport stream failed directly with AVFoundation error −11850. The Swift relay opened one upstream connection, cut MPEG-TS at random access points and exposed a short HLS window on a random loopback port. The same fixture then decoded. Media stays compressed. A different codec, multiplexed channel, missing random-access markers or unsupported packet structure still needs testing.
- Two Jellyfin sessions resumed in both directions at 18:42 and 18:57 within the two-second tolerance. The server returned the tested audio and subtitle indexes. The first Mac walkthrough showed the expected German and English checkmarks but no subtitle at the cue. A WebVTT overlay now renders “Back at the lake” through pause and seek. Custom captions need separate Picture in Picture and external-display checks.
- Mac UI checks covered connecting only a playlist without saving, starring a guide-less channel, HLS playback, cross-source search for Alpine, MKV playback, the language sheet, Space and Escape. An initial SwiftUI video wrapper crash was fixed by embedding the native AVKit view. A regression test should cover repeated opens on every platform.
- The [Jellyfin Swift SDK](https://github.com/jellyfin/jellyfin-sdk-swift) offers generated endpoints and depends on Get and SwiftNIO transport services. For the playback experiment, a narrow URLSession client targets the local server's OpenAPI schema and keeps the build dependency-free. Check future schema changes against the integration tests.

## Remaining checks

Exercise high-bitrate and long-GOP transport streams, provider-specific URLs, interruptions and sustained audio sync on real content. Verify recovery during a prolonged network outage, language preferences when tracks change order on a real library, native full screen and accessibility. Run a fresh-viewer walkthrough, real server and provider tests with permission, and the full physical-device matrix in [ALPHA.md](../ALPHA.md). Keep video in a vehicle subject to system permission. CarPlay entitlements and real vehicle checks remain separate.

### Recovery and state

On the same Mac, the first refresh during a simulated Jellyfin outage exposed repeated SwiftUI layout passes. With a fixed outer stack and lazy channel rows, the repeat run displayed the offline state immediately. The library remained visible, City News played over HLS without guide data, and Retry Jellyfin returned both providers to Online without leaving Live TV. The selected channel remained visible.

Switching subtitles off and on while paused kept the position at 18:47. Quitting with Command-Q after seeking forward from 18:42 saved 18:56.85 on the server. This covers a normal quit with a responsive server. The app waits up to four seconds to finish its stop report before the app proceeds with termination. A synthetic Keychain test restored a saved favourite, replaced the connection, verified the old encrypted file was gone and removed the replacement and its Keychain entry.

### Interrupted playback and another device

The Mac recovery check started direct play and revoked the test token during playback. After pausing at 18:42.268 and observing a failed report with a local checkpoint on disk, the process exited without a stop or a termination callback. The next process recovered 18:42.268 from the encrypted file, started HLS while the session was still invalid, then signed in again. AVPlayer sought to 18:42.268. This check uses the app's playback and library code without a window. An exit before the first checkpoint or before the write completes can still lose progress.

A separate integration test saved a failed stop across a fresh Vault instance and sign-in. A second session saw the recovered 18:42. In a second run within the test the other session moved back to 7:00 while 20:00 was pending locally. The server stayed at 7:00 until the test explicitly chose the local time. Replacing the server or user with a different one was refused while positions were pending. A session-only source keeps positions in memory.

The journal compares position, last played date, play count and watched state before retrying a delayed write. It rechecks the server again when the viewer chooses the local copy. Additional controlled tests cover a lost reply, a changed choice, skipping queued interval reports, a paused handoff and a server returning while paused. The server check and the write are separate requests. Simultaneous playback can still race. These checks do not establish device-to-device playback on physical Apple TV or iPhone.

### Continuous live TV

The Mac playback probe opened the first channel in 2.644 seconds, made ten sequential channel changes with a median decoded-frame time of 2.021 seconds and a maximum of 2.035 seconds, then completed 1,800 seconds on the final channel. The provider observed eleven new upstream connections, a peak of one, no busy responses and zero connections after teardown. No post-start gap between sampled frames exceeded the six-second failure threshold. These timings exclude the 300 ms teardown interval. The probe was muted and cannot establish A/V sync.

In the optimized app, M3U setup loaded both guide entries after midnight. Field One and Alpine played in turn through the local relay. The fixture counter increased by two, stayed at a peak of one and returned to zero active connections. A subsequent change restricts in-player stepping to the originating Live TV group and favourites filter. A regression test covers wrapping and a one-entry filter.

### Repeatability

A release-mode probe repeated MP4, HLS and continuous TS five times on this Mac with a peak of one upstream TS connection and no busy responses. An integration check feeds the relay deliberately unaligned chunks, compares each compressed audio and video packet and its presentation timestamp to the matching contiguous input, and checks that old segments roll out of memory. This verifies timestamp preservation on the fixture. The vehicle, TV speakers and external audio routes still need listening tests.
