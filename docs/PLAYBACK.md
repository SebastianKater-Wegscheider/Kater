# Playback checks

## GnuTLS update on the build 43 app sources

The [source-built hybrid](NATIVE-FROM-SOURCE.md#tls-sources) now uses GnuTLS 3.8.14 and the Libtasn1 4.21.0 C library. On 20 December 2026 the new Mac framework passed all eight extended comparisons against both the previous build 43 hybrid and the original comparison framework. Each run decoded the same generated input on both sides.

| Test | Result on Apple silicon |
| --- | --- |
| H.264, HEVC Main 10, AV1 and VP9 | Matching output for 24 software-decoded frames per case |
| UHD HEVC Main 10 via VideoToolbox | All 24 distinct 3840 × 2160 frames matched in order at BGR0 readback |
| DTS and TrueHD | Matching decoded stereo PCM for both tracks |
| TrueHD 5.1 | Each of six distinct channels matched over 48,000 samples |

Across the four platform and CPU combinations, 110 of 114 link inputs were byte-identical to the previous hybrid. Only the GnuTLS archive changed per combination. All four retained the same 64 mpv exports and dynamic dependencies. The Mac HTTPS check played a local video with the expected certificate and rejected a hostname mismatch. The [archive viewing check](HYBRID-TESTFLIGHT.md#local-verification) repeated 23 MP4 and 26 MKV checks, including autoplay, seeking and saved subtitle timing.

The 8-bit readback and decoded PCM leave HDR display accuracy, HDMI passthrough and real-time playback on devices open. Repeat the [physical Apple TV switch](SIMULATORS.md#check-the-tvos-transition-from-avplayer-to-mpv) and the [field test](FIELD-TEST.md) with the signed candidate.

## Interlaced broadcasts and recordings

On Mac with Xcode and FFmpeg including libx264, run `python3 scripts/check-deinterlacing.py` from the repository root. The [fixture generator](../scripts/check-deinterlacing.py) weaves successive moving pictures into fields. The [playback test](../Tests/MPVTests/DeinterlacingTests.swift) opens each transport stream twice through Kater’s mpv session, first as a local recording and then as live TV over loopback. It mounts a muted sample-buffer player in an offscreen window and checks for a frame and an advancing clock.

On Apple silicon the interlaced MPEG-2 clips produced 59.94 frames per second for 480i (bottom field first) and 1080i (top field first), and 50 for 576i (top field first). The top-field-first H.264 recording and live response at 1080i produced 50. The progressive 720p50 H.264 control stayed at 50 with deinterlacing inactive and VideoToolbox reporting hardware decoding on both paths.

Automatic deinterlacing relies on the decoder’s field flags. It leaves progressive video alone and can use software filtering for interlaced frames. Incorrect or missing flags can leave combing visible. The test measures mpv filter output timestamps. Physical display cadence, motion quality, sustained load and performance on iPhone, iPad and Apple TV need separate checks.

## Build 35 on a physical iPhone

[Device results](BUILD-35.md#physical-iphone-playback) cover H.264, HEVC Main 10, subtitle cues, paused seeking, local resume and ten switches between HLS and continuous MPEG-TS.

## Build 32

[Current results](BUILD-32.md) cover connection isolation, file playback, downloads, Emby, subtitle alignment and offsets, audio presets, live switching, multiview and outstanding Simulator checks. The [implementation report](ROADMAP-DELIVERY.md) separates these changes from features already in build 31.

## Build 31 viewing controls

The Mac [viewing check](../scripts/check-viewing.py) uses a loopback server and three synthetic 12-second episodes. It mounts the app’s SwiftUI player and end card in an off-screen window. Run with full Xcode, a local FFmpeg installation and VoiceOver off for the automatic transitions.

```sh
python3 scripts/check-viewing.py
python3 scripts/check-viewing.py --lgpl
```

The first command exercises AVPlayer only. The second requires the [local LGPL candidate](LGPL-BUILD.md) and exercises both AVPlayer with MP4 and mpv with MKV. The fixture has no external server, user credentials or saved account. Its preferences apply only to the test process.

On 14 December 2026 both commands passed on Mac with build 31 sources. All 13 checkpoints passed on each run, including the AVPlayer-only build and both engines in the hybrid build. The offline suite passed 96 tests and skipped nine optional integration tests.

The first item skips a recap and starts a five-second countdown during credits. A queued episode takes precedence over the normal successor. Its intro ends at nine seconds. Its short outro leaves time on the clock when the end card appears. The last episode uses chapter timing instead of an intro marker. The check then waits longer than one countdown to verify the unattended prompt, continues manually and confirms that a sleep timer stops playback with the queued title intact.

The [offline tests](../Tests/MediaCoreTests/CatalogueTests.swift) cover manual and automatic timing, post-credit scenes, invalid intervals, queue order, smart resume, playback speed, spoiler artwork, local dismissal and per-track offsets. For device checks, use [the guide](GUIDE.md#episode-playback) to verify subtitle appearance, remote focus, touch targets, VoiceOver, timer expiry and cancellation on each platform.

## Build 30 episode playback

A local Mac test used two 12-second episodes served over loopback with synthetic Jellyfin responses. The first had an intro marker from 1 to 7.5 seconds. The second had an **Opening Credits** chapter followed by a scene at 7.5 seconds. AVPlayer played the MP4 files directly and the LGPL build of mpv played the MKV files directly.

Both players skipped the first intro automatically, allowed a rewind into it and accepted a manual skip. With no saved autoplay preference, the next episode started after 10.28 seconds on AVPlayer and 10.25 seconds on mpv. Both skipped the second intro using the chapter times. A separate AVPlayer run with autoplay disabled still offered manual playback after 11 seconds.

The [marker tests](../Tests/MediaCoreTests/CatalogueTests.swift) cover missing boundaries, conflicting chapters, pauses and repeated seeks. The [configuration tests](../Tests/MediaCoreTests/ConfigurationTests.swift) cover both preferences. Touch controls and Siri Remote focus during a marked intro still need device checks.

## Automatic player selection

Run `PLAYER_FIXTURES=1 scripts/test.sh --filter mpvLocalMKV` with the local Jellyfin fixture below. A muted Mac playback session opens the original MKV at 18:42 under **Direct Play only**, checks the active subtitle while paused, changes audio track, disables subtitles, seeks and checks that playback advances. The test does not send Jellyfin playback reports. [Routing tests](../Tests/MediaCoreTests/NativePlaybackTests.swift) cover DTS, TrueHD, embedded PGS, explicit stream copy, conversion limits and the AVPlayer-only switch.

The app advertises MPV file and embedded-subtitle support only when automatic selection is enabled. It prefers AVPlayer for compatible originals, then MPV, then an unchanged HLS stream copy where permitted. An AVPlayer startup incompatibility can retry the same file with MPV. For an MPV startup failure, **Off** allows a retry through AVPlayer only when both selected streams can be copied. See the [Jellyfin playback policies](GUIDE.md#jellyfin-playback-on-a-low-power-server) for opt-in conversion recovery. MPV's AirPlay conversion path is disabled. AirPlay video routing is available on the AVPlayer path.

### Recovering the first live picture

On Mac with Xcode and FFmpeg including libx264, run `python3 scripts/check-live-recovery.py`. The [loopback test](../scripts/check-live-recovery.py) generates an eight-second interlaced H.264 stream with a single keyframe. The original live decoder timed out on Apple silicon after VideoToolbox rejected that picture. The [updated session](../Sources/MPVPlayback/MPVSession.swift) reached a frame and advanced in software. Each tune uses one HTTP request.

Kater inspects up to 16 transport packets (3,008 bytes) within the existing 12-second opening deadline. If the first video picture is independently decodable, a fallback threshold of 32 lets the pinned mpv decoder replay its initial packets in software. Joining between keyframes can cause many missing-reference errors. Those joins and unrecognised starts retain the previous threshold of 100 to give VideoToolbox time to acquire a complete picture. If the prefix is inconclusive, software recovery can still need another keyframe.

The [muted Mac check](../Tests/MPVTests/LiveTests.swift) joined progressive 720p50 H.264 at two offsets inside a four-second keyframe interval with no transport random-access flags. VideoToolbox reported hardware use for both joins, including its copy path at the earlier offset. A response stalled after 128 bytes timed out. After stopping it, the next progressive tune advanced using hardware. Loopback delivers the clips in bursts. These checks leave sustained playback, provider timing and physical iPhone, iPad and Apple TV behavior open.

### Build 29 live TV

On macOS, start the loopback provider after running `scripts/fixtures.sh` and `scripts/hd-fixtures.sh`. Run `PLAYER_FIXTURES=1 scripts/test.sh --filter mpvLiveTransport` with that provider idle. The muted check mounts a video surface, waits for the first frame and verifies playback progress and an audio codec. It covers two HD keyframe intervals, a mid-stream join without random-access flags and 18 seconds of video delivered ahead of a 16-second HTTP gap.

On 14 December 2026 a separate loopback comparison alternated between the two 1080p channels ten times after the first tune. From the channel step to player readiness and a video frame, the median fell from 2.64 s with the AVPlayer relay to 0.86 s with MPV. Both runs checked clock movement after each switch. The MPV run includes a 300 ms disconnect allowance for M3U. Xtream uses its availability endpoint instead. The loopback provider observed at most one open stream.

Two muted iPhone runs each stepped through five changes between HEVC and H.264 channels over Wi-Fi. The medians were 3.98 s and 2.23 s. The second run used shorter availability polling intervals. Provider release time varied across runs, so these numbers do not isolate the effect of polling. The video layer reported a frame for each tune in the second run. One stream later timed out while four seconds of video were buffered. A repeat confirmed two HTTP idle timeouts. The continuous response now has a 60-second idle limit, independent of the 12-second initial MPV frame deadline and the 8-second stall check during playback.

On the affected 720p HEVC stream the next run reached a displayable frame in 2.16 s. All 17 five-second samples through 85 s showed a ready video layer, VideoToolbox decoding and an audio codec. The buffer stayed between 3.99 and 4.04 s with no reconnect. This test ran muted and does not establish audible output or lip sync. The signed iOS update excludes the test harness.

### Build 27 on a physical iPhone

On 14 December 2026 a temporary, muted test build opened an authorised 4K HEVC Main 10 MKV over HTTPS on an iPhone 16. The app requested the original static stream. MPV reported a video frame, VideoToolbox decoding, the selected DTS track and the embedded PGS track after 0.752 seconds. Playback advanced to 3.003 seconds and a paused seek reached 12.012 seconds. Playback reports were disabled. Jellyfin watch state matched before and after the test. This was a single startup measurement. Audible output, HDR presentation and subtitle appearance were not evaluated.

The iOS libmpv binary rejects the desktop script options. HTTPS playback uses the system-validated trust anchor for the server origin with certificate verification enabled. The packaged app contains no test launch mode.

## AVPlayer-only file selection on Mac

On 14 December 2026 a muted AVPlayer opened short, generated local files. The probe checked enabled audio and video tracks at readiness before play, then repeated the check after the clock advanced 300 ms. MP4 with H.264 and AAC, ALAC or FLAC had both tracks. MPEG-4 video with AAC in MP4 and ProRes with PCM in MOV also had both tracks. The MP3-in-MP4 case enabled only video, so it remains outside the direct profile. The test Mac did not report AV1 hardware decoding. These checks cover one Mac and do not establish audible output, HDR quality or support on other devices.

With MPV disabled, the local Jellyfin test opened the MP4 in **Direct Play only**, rejected the MKV under the same policy and decoded both through their permitted paths with AVPlayer. The Jellyfin remux log showed `-codec:v:0 copy` and `-codec:a:0 copy`. The app requests no encoding under **Off**. The stricter setting also disallows repackaging. Multiple-file choices use synthetic PlaybackInfo responses in [NativePlaybackTests](../Tests/MediaCoreTests/NativePlaybackTests.swift), including missing runtimes, different edits and reordered audio indices.

On the same Mac, `scripts/check-starts.sh` measured warm medians of 0.338 s for direct MP4, 0.960 s for Xtream HLS and 3.199 s for HD MPEG-TS over loopback. The channel figures include the 210 ms wait. A forward and reverse step preserved the current item, then five immediate steps through a two-station list switched once. Across eleven HD transport stream requests the provider saw a peak of one, no busy responses and zero connections after teardown. This measures the local test provider and excludes real network and decoder variability.

The two sessions in `scripts/check-tracks.sh` resumed at 1,122 seconds. Their server audio samples matched 880 Hz with subtitles enabled and 440 Hz with subtitles off. With replay enabled, a ten-second backward jump displayed the expected line while keeping the same player item and the subtitle index at −1. All 16 local Jellyfin packaging logs from the checks showed stream copy for both tracks.

## Build 14 on a physical iPhone

On 13 December 2026 an iPhone 16 running iOS 26.6.2 played six titles from an authorised Jellyfin library. A temporary build used the app’s AVPlayer and display layer with audio muted. Progress reporting and preference writes were disabled for these measurements. The checks compared the selected index with the server stream map and verified unchanged watch state. No listening test was performed. The release includes normal progress reporting, which can add time during a switch.

The table shows seconds from the request until the video layer was ready and the playhead had advanced by at least 120 ms. Each cell represents a single run. These figures are sensitive to disk and network load.

| Source | Start | First switch | Return |
| --- | ---: | ---: | ---: |
| H.264 MP4, direct play | 0.98 | | |
| H.264 episode, German AAC to English E-AC-3 | 0.88 | 0.82 | 0.85 |
| HEVC film, English AAC to German AAC | 2.36 | 2.20 | 2.21 |
| 4K HEVC episode, German to English E-AC-3 | 1.32 | 1.08 | 1.30 |
| H.264 film, German AC-3 | 1.97 | English DTS blocked, playback continued | |
| HEVC film, German to English E-AC-3 | 4.31 | 4.10 | |

On a second run the HEVC film resumed at 18:42. Switching to German took 3.28 s. Switching back while paused took 2.45 s. The 4K episode started at 10:00 and took 1.87 s to switch to English and 1.85 s to return while paused. Both paused checks required a picture and a position within 0.3 s of the original. The HEVC film used the available English AAC rendition in place of the FLAC rendition exercised in build 13.

The server logged video copy and audio copy for all 24 packaging jobs in these two runs. All 24 jobs stopped. A seek can still open the first segment before requesting the segment near the saved position. Player sends a stop request scoped to the previous play session when closing or switching. No server-wide setting changed.

The local two-tone check verifies the actual samples of both selected tracks after a fresh login, including a seek while paused. It also checks that changing captions keeps the same player item and session. The hardware runs do not establish support for all codec profiles or bitrates.

## Build 13 and physical iPhone checks

On 13 December 2026 a physical iPhone 16 running iOS 26.6.2 used an authorised Jellyfin library. Temporary copies of builds 12 and 13 exercised the app's library, AVPlayer, video layer and track-change paths. The harness drove playback in code with the player muted, disabled progress reports and kept the test series preference in memory. It compared each item's server position, played flag, play count and last-played date before and after the test. The comparisons matched. The signed release build 13 was installed in place after testing. Player started and refreshed the existing encrypted library without another sign-in. All 51 shared tests passed. The iOS and tvOS simulator test targets compiled.

### Home and discovery

In build 13 the iPhone rotated through five real titles and back to the first. The card measured 296.67 points high on every slide. The play button centre stayed at the same vertical coordinate. The loop included a text fallback and logo aspect ratios from 1.20 to 5.17. These measurements apply to the tested screen size and text settings. The title search returned all 30 sampled titles. Person search, collection lookup and six artwork loads succeeded.

### Audio selection

The library contained 1,058 items labelled with both German and English, including 31 with multiple tracks in one of those languages. A separate Mac check passed their audio metadata through MediaCore. All 2,176 selections resolved to the requested language. In 59 cases another track of the same language was selected. A series preference remembers language and role, so it cannot reliably distinguish multiple mixes with the same labels for those properties.

For successive regular episodes, build 12 could miss five German matches because the forced flag changed. Build 13 prefers a matching flag but permits an audio track with the same language and accessibility role when that flag differs. The comparison resolved 1,793 of 1,796 choices. The remaining three next episodes had no track tagged English. Forced subtitles still use strict matching.

The iPhone supplied short audio samples from the HLS playlists used by the player. A local language model identified the speech in those segments. This tests what Jellyfin served. It cannot verify the phone's speaker output, a Bluetooth route, precise lip sync or simultaneous tracks at the mixer.

- In build 12 an episode switched German → English → German with English captions retained across the first switch. Turning off captions left the English audio selected. The next episode picked up English after the last selection.
- In build 13 a previously started episode resumed in English, switched to German while paused and returned to English during playback. A film with two German tracks followed indices 1 → 3 → 2. Speech matched German → English → German.
- Two direct-play episodes passed pause, ten-second forward and backward seeks and continued playback. One started from an existing position.
- A second film placed German on track 4. Player switched to 4, then 1, then 4. The selected index matched the HLS request each time. Two extra audio reads on the phone failed. A local language check of the matching server segments detected English on track 1. A short sample for the final switch was inconclusive and a longer sample favoured German. The device took 17.6, 33.1 and 33.6 seconds to show a picture after switching. This includes the seek. These switches are too slow for comfortable use.

### Start reliability

One initial test was interrupted when Player went into the background. The following episode check depended on the interrupted selection. Both cases passed together in the foreground. During other attempts, multiple subtitle extractions and encodes overlapped on the server. An extra request for subtitles to locate dialogue contributed to the workload. On two failed starts, Jellyfin negotiated playback in under 200 ms but AVPlayerItem was still pending at the player's 20-second deadline. The app presented a generic connection error. The resumed episode and both films started successfully on later passes. With the earlier encoders idle, a 3840 × 2160 episode that had also timed out reached first picture at 9.53 seconds, advanced for four seconds and closed without changing its server history. A slow or overloaded server remains a field-test case. During the probe progress reporting was disabled. Some encoders continued working after the player moved on. The extra audio requests could also start additional server work, so the times are diagnostic observations rather than a benchmark of the release.

## Build 12 verification

All 51 shared tests passed. The iOS release passed strict signature verification. Its local development profile includes the test iPhone. The iPhone and Apple TV runs below used simulators. No physical device installation or real IPTV provider was part of this run. AirPlay and Picture in Picture still need a device check.

### Guide performance and discovery

On 13 December 2026 a release-mode run of `scripts/check-scale.sh` used 10,000 synthetic M3U channels, 100 groups and 240,000 hourly XMLTV entries. The Mac parsed the playlist in 419 ms, parsed and applied the guide in 946 ms, and indexed it in 38 ms. An exact station-name substring took 5.9 ms. A future title at the end of the schedule took 52 ms. The times exclude network access, the input debounce and rendering. The harness also verifies a search matching all 10,000 channels.

A separate offscreen SwiftUI test scrolled from 1 to 10,000 and back, stepped between favourites 20 and 79 and applied a group filter. Changing a favourite left the encrypted guide file unchanged. A new read restored the favourite. Failed XMLTV refresh preserved still-valid listings while updating the station URL. Removing the source cleared the favourites file.

A temporary read-only library session returned 2,135 items, including 190 movies and 41 series. 226 of the 231 titles had a logo. Six image requests including a logo and a backdrop were served from memory on the second pass. This check made no viewing-history changes.

### Playback

With the local test provider the Mac ran eleven HD transport streams in sequence. Peak concurrency was one and all were closed at the end. Separate window, floating mode and docking kept the same AVPlayerItem. The recovery test restored a paused position across a process restart and expired sign-in, played HLS independently and synced after reauthentication.

The Apple TV 4K simulator on tvOS 27.2 opened the guide by remote, moved the timeline forward and back, tuned a station and restored focus to it. A second test opened the player’s episode list and switched from the first to the second episode.

On the iPhone 17 Pro simulator the player uses AVPlayerLayer and one SwiftUI Liquid Glass overlay. The test paused an episode, selected the English AAC menu entry, checked that playback stayed paused and the displayed audio matched, then repeated the check for German. The controls only become accessible after opening. Both audio selections retained the English subtitle checkmark. The close button returned to an enabled Home play button. The episode picker switched seasons and selected the second episode without leaving the player. A discovery test changed the Home highlight, selected a genre, cleared it and found a programme in a later time slot.

An early Live TV run timed out during the first tune. Another run found a misplaced close target after switching channels. The close button now has an independent 48-point target. The last three iPhone tests passed, including returning to the channel list after stepping and to the selected guide station after using the in-player picker.

On the iPhone simulator the origin run paused at 1122.092 s. The clock stayed stationary across a background round trip. Live TV advanced 5.021 s in five seconds in the background. Both return screenshots passed the colour-bar check. The player released both transport streams, kept peak concurrency at one and played HLS after sign-out. The saved position and favourite returned on reauthentication. In a previous run a stale test session stopped at 19:11 after a successful 18:42 stop, replacing the resume value. Let older test sessions finish before measuring a handoff with the same account.

The local two-language sample uses distinct tones. The Mac test resumed at 18:42 with English at 880 Hz and German at 440 Hz, verified by decoding the corresponding Jellyfin HLS audio. The decoded English signal also measured 880 Hz at 19:02 after seeking. A language test covers a changed original flag, reordered indices and the German codes ger, deu and de-DE. The specific user-reported language mix-up still needs a retest on the affected title and phone.

## Build 11 verification

All 48 shared tests passed. The macOS release and the tvOS simulator test target compiled. The signed iOS release passed strict verification and the development profile covers the test iPhone. Installation was deferred. This run used no physical Apple TV or real IPTV provider.

### Artwork

The new tests cover sharing an in-flight image request, reusing a decoded poster, falling back from an unavailable backdrop, invalidating changed artwork by tag and restoring a cached image without a network request. A separate local check on 13 December 2026 used a disposable Keychain service and a bundled PNG. It preloaded the image, checked the encrypted file for cleartext, opened a fresh store, restored the image and confirmed that removing the account deleted the file. The iPhone simulator used a series without artwork to check the neutral fallback.

### Live TV and playback

The iPhone 17 Pro simulator used a local Jellyfin library and the loopback M3U and Xtream provider. An early run overshot the intended pause by about three seconds. A retry timed out while opening the stream. Once the simulator settled, the same check passed with the original tolerance. After the artwork changes, the final repeat paused at 1122.130 seconds with English subtitles. The provider counted two continuous stream opens with a peak of one, no rejections and no open stream at the end. HLS, missing guide data and sign-in recovery also passed.

The sample schedule check browsed a future page, returned to Now, switched to the agenda and searched for a future programme. The live guide check opened a future listing without a playback button, played a current programme, switched stations inside the player and returned to the newly selected row.

The first episode picker test stopped waiting for an open season menu to finish animating. With two or three seasons at standard text size the picker now uses a segmented control. The repeat switched between two seasons, changed episodes, verified the second episode was ready and closed back to the series. All three new UI cases passed together. Longer season lists still use a menu and need a separate check.

## Build 10 verification

The 13 December 2026 run passed 43 Swift tests, compiled the Apple TV simulator test target and built the Mac release. An iPhone 16 on iOS 26.6.2 received the signed app as an in-place update from build 9. The encrypted library file retained the same size and timestamp after installation. The initial launch request was blocked by the lock screen.

### iPhone simulator

The generated North Lake series has two numbered seasons and no intro or outro data. On iOS 27.2, Player resumed the first episode at 18:42 with English subtitles. The live test made two continuous transport stream requests, peaked at one open stream and closed both. It also checked HLS and recovery. No real library was used for these tests.

The UI tests opened a movie and a series, picked a season, played an episode and returned to the list. A delayed start could be cancelled. The watchlist test changed the series favourite on the loopback Jellyfin server, checked the state on reopening and restored it. The server reported no favourites after the test.

The first accessibility run stopped making progress while activating Search. A separate run passed the Home, Library and guide accessibility checks and found both a movie and a channel in Search.

The next episode test started season one’s last episode three seconds from the end. On the first pass, cancelling the countdown left the Play Next Episode button available. On the second pass, the ten-second timer started season two without a tap. Jellyfin recorded season one episode two as watched. Unit tests cover finales, specials, viewing order and marker boundaries. Skip buttons still need an on-screen check with real Jellyfin media segments.

## Build 9 browsing and playback

On 13 December 2026 the signed iOS build updated build 8 in place on an iPhone 16 running iOS 26.6.2. The encrypted library file was present before and after the install. Tests used the loopback fixtures to avoid changing the viewer’s real history.

On an iPhone 17 Pro simulator with iOS 27.2, Player resumed a generated episode at 18:42 with English subtitles. It played two continuous transport streams one at a time and closed both, then played HLS. The expiry, missing guide and recovery checks passed.

The touch tests opened movie details, browsed two seasons, started the second episode and returned to the same list. They also selected a subtitle through the toolbar, switched live channels and connected a playlist. The first accessibility pass flagged low contrast and a small tap area on the library picker, and a clipped title count. The rerun passed after changing the label, touch target and count layout. The slow-start test selected the Shows library on the server, opened a series and cancelled while the episodes remained visible. After screenshot review the progress control moved 40 points higher to clear the tab bar.

## Build 8 on a physical iPhone

On 13 December 2026 an iPhone 16 running iOS 26.6.2 installed and launched the development-signed Player 0.1.0 build 8 from `7953e26`. Xcode 27.2 used a Personal Team. USB carried the installation and test commands. The app reached an authorised Jellyfin 12.4.0 server over HTTPS. Network speed was not measured.

The playback checks ran in a temporary instrumented copy of that revision. It used the real source client, library, player and AVKit view, muted playback, a session-only login and disabled progress submissions. It loaded the catalogue and artwork, chose items without progress and compared their server positions before and after playback. Each successful case advanced for at least four seconds, paused, sought ten seconds forward and back, resumed, advanced at least three more seconds and stopped. The saved positions were unchanged. The regular signed build was then reinstalled and launched.

| Selection | Picture size | Time from selection to app and AVKit readiness |
| --- | --- | --- |
| Episode, direct play | 1920 × 1080 | 0.636 s initial. Five warm starts took 0.582, 0.687, 0.595, 0.603 and 0.520 s. Median 0.595 s. |
| Episode, transcode | 1920 × 1080 | 1.146 s |
| Movie, transcode | 1920 × 824 | The first attempt reported offline before a picture appeared. Two repeats succeeded in 1.299 and 1.264 s. |

The first movie retry allowed 60 seconds for startup. The second used the normal 20-second limit. Both were ready within two seconds. The cause of the initial failure remains unknown. Recheck a cold start before changing the timeout. The readiness signal does not measure light from the display. Manual touch controls, audible sync, subtitle timing, position writes, cross-device continuity and live TV still need [field checks](FIELD-TEST.md).

## Build 8 on Apple simulators

**Compact iPhone.** On 13 December 2026 the third-generation iPhone SE simulator ran iOS 27.2 with local media and muted playback. On the first pass, the Search tab had no field, the large Home artwork pushed Resume out of reach and the track selector obscured the video. Search now opens with a field. At accessibility sizes the main action comes before the details and the player uses a labelled speech bubble for tracks.

All four UI cases passed in Dark Mode with Increase Contrast and the largest text size. The [browsing case](SIMULATORS.md#larger-text-and-contrast) included accessibility audits on Home, Library and Live TV. It found both the Alpine channel and the film Alpine Light with one query. The other cases selected English subtitles, changed channels, returned to the guide and connected an M3U playlist with saving disabled.

Light Mode with standard text exposed low contrast in guide times and episode details. The test also tried to scroll by dragging the guide’s filter, which left labels behind the tab bar. After increasing the contrast and moving the drag into the margin, all four cases passed in Light Mode. The large-text browsing audit also passed again. These checks cover selected screens and controls. Spoken VoiceOver feedback still needs a listener.

**Pause timing.** An early simulator run missed the two-second tolerance before the origin could save its position. The test now starts at 18:34 to give playback eight seconds before the target of 18:42. The app’s resume behaviour and the two-second limit are unchanged. The final standard-text run paused at 1122.097 seconds and the largest-text run at 1122.025 seconds. Each playback run made two continuous TS requests with no overlap, closed both, played the HLS control and recovered from an expired library session.

**iPhone to Apple TV.** After the iPhone session ended, a fresh third-generation Apple TV 4K simulator on tvOS 27.2 resumed at 1122.025 seconds from Jellyfin. German audio was selected and “Back at the lake” was visible. The remote tests checked that the timeline cleared the caption, that the caption moved down when the controls faded and that Back restored focus to the selected channel. All three TV UI cases passed. The two TS requests were sequential and both closed.

**iPad performance.** The first iPad Pro 11-inch (M4) run took 5.996 seconds to open live TV and 7.414 seconds to switch once. The Mac was under heavy load. The next run used a fresh iOS 27.2 simulator, 185 seconds for first-boot services and no concurrent Mac builds. Both runs used the same local provider. The measurements below cover selection to AVKit and app readiness. They cannot establish latency on a physical display.

| iPad, local provider | Initial start | Warm median | Warm maximum |
| --- | ---: | ---: | ---: |
| Direct MP4, five warm starts | 0.925 s | 0.314 s | 0.491 s |
| Continuous TS, ten changes | 2.722 s | 2.779 s | 3.298 s |

The second run made eleven sequential TS requests. None was rejected and none remained open. The HLS control took 0.567 seconds. The episode paused at 1122.147 seconds.

**iPad layout.** The first audit reported clipping in the three-column library and contrast problems with source status and glass buttons. Episode details can now expand vertically. The regular-width play button uses a white background and Manage Sources uses a plain label. The final browsing audit passed with these changes. The other three cases passed before the last button style changes, including live video in portrait and landscape. The compact iPhone and TV tests preceded the iPad adjustments.

**Mac.** Xcode and the Swift release run each passed all 37 shared tests. The 150-station guide test checked focus and scrolling across both ends, favourite-only channel changes, recovery of saved listings and their removal on disconnect.

## Build 7 on Apple simulators

On 13 December 2026 the background checks used the isolated Jellyfin and IPTV fixtures below. The iPhone 17 Pro simulator ran iOS 27.2 with a muted player. The test switched to Settings with Picture in Picture disabled. Use [the continuity check](SIMULATORS.md#background-playback-and-carplay) to repeat the two transitions.

**Video returning from the background.** Initial live runs showed a black surface even though the same item was still playing. One failure advanced 5.021 seconds during five background seconds and still had no picture three seconds after returning. An AVKit readiness check and a separate check for the test pattern now catch this. Player [disconnects the local presentation](https://developer.apple.com/library/archive/documentation/AudioVideo/Conceptual/MediaPlaybackGuide/Contents/Resources/en.lproj/RefiningTheUserExperience/RefiningTheUserExperience.html) before background playback and restores it on return. If the screen still has no picture while playback advances, it asks the current item for the current frame. The recovery skips Picture in Picture and external playback.

In a focused repeat on the same live stream, three five-second background intervals advanced 5.050, 5.122 and 5.016 seconds. All three follow-up screenshots contained colour bars. The provider opened one connection, refused none and closed it at the end. This verifies the playback clock, the returned picture and the connection count. An audible gap or a delay on a receiver would require separate checks.

**Full run.** On the same simulator, the episode stayed paused at 1122.018 seconds. The command handler skipped forward and back ten seconds, scrubbed three seconds back and returned to the starting position. A fresh Apple TV 4K session resumed at 1122.017 seconds with German audio selected and “Back at the lake” visible. The live clock moved 5.019 seconds in the background. The paused and live screenshots both passed the separate picture check.

| iPhone 17 Pro, iOS 27.2 | Initial start | Warm median | Warm maximum |
| --- | ---: | ---: | ---: |
| Direct MP4, five warm starts | 1.824 s | 0.232 s | 0.497 s |
| Live TS, ten changes | 2.699 s | 2.672 s | 4.274 s |

The provider counted eleven TS requests, a peak of one, no rejections and zero left open. The Xtream HLS control took 0.455 seconds. Times are local selection to AVKit and app readiness on a previously booted simulator. The test confirmed movement after each start. The user’s network, physical panel and speaker output remain unmeasured.

On a fresh iPad Pro 11-inch (M4) simulator with a 160-second settling interval, the paused return kept 1122.042 seconds. The background live check recorded 5.015 seconds in five seconds, and screenshots showed the same channel advancing after the return. The simulator used the same muted local fixtures. Both the Swift release test run and the Xcode Mac test run passed all 37 shared tests.

All three UI cases passed on iPhone, Apple TV and iPad. These include playlist-only setup on touch devices, playback with English captions, channel selection and return to the guide. The iPad test also rotated to landscape and played live TV there. The iPhone UI run preceded the final foreground recovery change. The full iPhone playback run, TV handoff and iPad suite used the revised code.

**CarPlay scope.** The app has an iOS template scene. The tests construct CarPlay list items and invoke selection handlers locally. They use both capability inputs, verify that a rejected library disappears from the menu, pause and resume a favourite on the same item, and check the restored episode time after sign-in. [Apple controls video presentation](https://developer.apple.com/videos/play/wwdc2026/212/). No entitlement request, dashboard connection, vehicle test or AirPlay receiver test was made. Now Playing metadata and the app’s command handlers can be exercised on the simulator. The [field sheet](FIELD-TEST.md#background-audio-and-carplay) covers the remaining checks.

## Build 6 on Apple simulators

Use [the simulator guide](SIMULATORS.md) to repeat these checks. On 13 December 2026 the app ran in Xcode 27.2 on an Apple silicon Mac with 8 GB of memory. Each test used a new simulator, a muted AVPlayer, the same isolated Jellyfin 12.4.0 user and a loopback IPTV provider. The synthetic episode has a visible timecode, distinct audio tones and a known subtitle cue. No personal media or subscription was used.

**Continuity.** The iPhone paused at 1122.013 seconds. A new Apple TV session resumed at 1122.012. In the reverse direction Apple TV paused at 1122.031 and the iPhone resumed at 1122.030. The images showed 1122 and “Back at the lake”. The selected tracks were German original audio and English subtitles. These tests read the selected tracks and inspect the rendered picture. The [separate sound check](#track-handoff-at-1842) measured the server’s tones on Mac. A listener still needs to check what comes out of each device.

**Responsiveness.** Times in seconds run from selection to both AVKit and the app reporting ready. Each sample then had to advance by at least 0.6 seconds. The MP4 uses five warm starts. The continuous TS channels use ten warm changes with one-second keyframe intervals. HLS is a separate single selection via Xtream. Each completed series opened eleven continuous streams, one at a time, with no rejections and none left open.

| Simulator and code path | MP4 initial | MP4 warm median / max | TS initial | TS warm median / max | HLS |
| --- | ---: | ---: | ---: | ---: | ---: |
| iPhone 17 Pro, iOS 27.2, original short-segment path | 0.440 | 0.225 / 0.229 | 3.447 | 3.999 / 4.627 | 0.576 |
| iPhone 17 Pro, iOS 27.2, buffered start | 0.562 | 0.226 / 0.238 | 2.521 | 2.812 / 2.990 | 0.354 |
| Apple TV 4K, tvOS 27.2, original short-segment path | 0.440 | 0.250 / 0.278 | 3.411 | 3.549 / 3.604 | 0.489 |
| Apple TV 4K, tvOS 27.2, buffered start | 0.372 | 0.255 / 0.342 | 2.418 | 2.631 / 2.674 | 0.489 |
| iPad Pro 11-inch (M4), iPadOS 27.2, buffered start | 0.605 | 0.364 / 0.435 | 2.665 | 2.739 / 3.381 | 0.421 |

**Failure investigation.** A fresh iPhone simulator once took 22.5 seconds to signal the first live frame. Another run signalled a frame but failed to advance. The original iPhone series allowed 145 seconds for first-boot services before launching. In an early iPad run the tenth change failed with an offline error even though a frame had been reported. The provider recorded no overlapping viewer. These failures remain part of the testing record. The original stall could not be tied conclusively to a single cause.

On the phone, AVPlayer had 1.812 seconds buffered while waiting on the short-segment stream. Player now attempts immediate playback after at least 1.65 seconds are available for two or more classic segments, as it already did for partial segments. A single classic segment keeps the normal playlist refresh path. If the shortcut times out, normal preparation continues while checking the relay for real errors. The Apple TV median improved by 0.918 seconds in these two runs. An iPad repeat after 160 seconds of settling completed all ten changes and showed an advancing clock with 1.812 seconds buffered. The iPhone repeat used a 160-second settling interval and a separate release launch before measurements. Its ten changes had a 2.812-second median. These are development measurements on loopback. Retest on hardware with a real provider.

**Packaged apps.** The ad hoc Mac and arm64 Simulator snapshots from `91acc29` passed strict signature verification. The iPhone and Apple TV release apps opened to the three source choices on clean simulators. Playback and UI automation used separate debug installs. The iOS and tvOS device builds compiled with signing disabled. Neither was installed on hardware.

**Interaction and recovery.** The iPhone touch tests covered playlist-only setup, favouriting, opening the audio sheet, switching channels and returning to the guide. The TV tests used remote focus, Select and Back. On iPad the UI test rotated from portrait to landscape, asserted a window width increase of more than 100 points and reopened live playback from the sidebar layout. Freeform window resizing still needs a walkthrough. The app retained its starred no-guide channel while Jellyfin was signed out and recovered the resume point on sign-in. These checks also exercised a temporary Keychain entry and the redacted report. TV captions now follow [AVKit’s transport bar visibility](https://developer.apple.com/documentation/avkit/avplayerviewcontrollerdelegate/playerviewcontroller%28_%3Awilltransitiontovisibilityoftransportbar%3Awith%3A%29) as well as the app controls.

## Repeat the Mac experiment

Use the repository root in each terminal. These helpers use generated colour bars and a quiet tone. They never need an existing library, subscription or account. Keep the two loopback ports free. The local Jellyfin instance uses its own data, configuration, library, randomly generated test password and logs in the ignored `.local` directory. Do not share that directory.

1. Run `scripts/fixtures.sh` with FFmpeg 8 and libx264. This creates a 25-minute H.264/AAC MP4, an MKV with two audio tracks and an English subtitle cue at 18:42, and HLS segments. The new MKV carries a quiet 440 Hz tone on the original German track and 880 Hz on the English track. If an older test library has two identical tones, stop the test server, rerun the fixture generator, restart the test server and refresh the episode metadata before checking track changes.
2. Start `python3 scripts/provider.py`. The playlist is at `http://127.0.0.1:18791/channels.m3u`. The provider simulates three channels, one missing guide entry and a one-connection limit for continuous TS. HLS uses a separate rolling playlist. The busy endpoint deliberately returns HTTP 429.
3. In a separate terminal run `scripts/jellyfin.sh "/path/to/Jellyfin.app"` with the [official Mac server](https://repo.jellyfin.org/files/server/macos/latest-stable/arm64/). The server binds to 127.0.0.1 on port 18792. On first setup only, run `python3 scripts/seed-jellyfin.py` after startup. Wait for the library scan to finish. The helper refuses an already configured server.
4. Run `PLAYER_FIXTURES=1 scripts/test.sh`. Two independent sessions use the temporary Jellyfin user. The tests deliberately change only this user's progress and selected tracks. Keep the fixture ports reserved for these scripts.
   Run `scripts/check-tracks.sh` to verify both audio tracks and subtitle changes with the two sessions. Run `scripts/check-recovery.sh` separately after the tests finish. Two processes exercise AVPlayer, the app's library, temporary Keychain storage and recovery after an abrupt exit. The probe revokes one test session and changes the test movie's position. It resets the movie and removes the temporary connection on success.
5. Build with `scripts/build-mac.sh` and launch `open --stdout "$PWD/.local/frame.log" .local/Kater.app --args --local-fixtures` with Kater closed. Only a debug build accepts this option. It connects the two local fixtures in memory. Selecting a title or channel writes the method and AVKit time to ready-for-display to the specified log. Never use private source URLs on a command line.
6. Quit Kater. Run `swift run PlaybackProbe` for five sets of MP4, HLS and continuous TS. Run `swift run PlaybackProbe --soak` for an initial tune, ten switches and 30 minutes on the last channel. Leave both the fixture provider and the Mac awake. The probe checks for fresh decoded frames, a six-second post-start stall, busy responses and leftover upstream connections. Do not simultaneously play either of the first two channels in the app.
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

Exercise joins between keyframes on a real provider, variable bitrate transport streams, provider-specific URLs, interruptions and sustained audio sync on real content. Verify recovery during a prolonged network outage, language preferences when tracks change order on a real library, native full screen and accessibility. Run a fresh-viewer walkthrough, real server and provider tests with permission, and the full physical-device matrix in [ALPHA.md](../ALPHA.md). Keep video in a vehicle subject to system permission. CarPlay entitlements and real vehicle checks remain separate.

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

### HD live switching in build 2

Run `scripts/hd-fixtures.sh` to create two optional 24-second H.264/AAC samples. Start the updated loopback provider, leave the app idle and run `swift run -c release PlaybackProbe --hd --repeat`. Add `--trace` to log player state, media time and the buffered end time. The probe alternates between both channels, samples decoded frames and verifies the provider counters. It holds each start for six seconds and the last two for fourteen seconds. Each hold must advance media time to within one second of its intended length and have no gap of one second or more between sampled frames.

The Mac release probe used colour bars with motion at 1920 × 1080, 25 fps, approximately 8 Mbit/s H.264 and 128 kbit/s AAC. Both channels start at a keyframe on loopback. The original two-segment threshold took 4.10 seconds and 7.83 seconds respectively in the initial check. Simply starting after one longer segment caused a pause near the segment boundary. Build 2 waits for AVPlayer readiness, then gives the playlist a 600 ms lead if only one long segment is available. Short segments keep the previous two-segment threshold.

| Keyframe interval | Five first decoded frames, in seconds | Median | Slowest |
| --- | --- | ---: | ---: |
| 2 s | 2.891, 2.702, 2.713, 2.697, 2.732 | 2.713 | 2.891 |
| 4 s | 4.610, 4.610, 4.558, 4.604, 4.599 | 4.604 | 4.610 |

The ten opens had a peak of one upstream connection, zero busy responses and zero connections after teardown. The largest interval between sampled frames was 0.214 seconds at a nominal 0.2-second sampling interval. The final holds advanced 13.94 and 14.01 seconds. The timings start after the previous player has stopped and exclude the 300 ms teardown delay. A provider joining partway through a group of pictures can add up to another keyframe interval. These results do not establish end-to-end remote-control latency, recovery on a lossy network or audio sync.

A follow-up with the original 240p, one-second keyframe fixture produced a 3.020-second median over five starts. The revised TS probe waits for AVPlayer item readiness before calling play, matching the app. The earlier probe called play immediately after assigning the item. The 30-minute result above belongs to that earlier probe. The build 2 run reconfirmed sequential switching and did not repeat the full soak.

### HD channel joins in build 3

Use the same loopback provider and rerun `scripts/hd-fixtures.sh` to make the two paced 12 Mbit/s transport streams. Run each playback check separately with the test provider idle.

```sh
PLAYER_HD_FIXTURES=1 scripts/test.sh -c release --filter pacedTransportBytes
swift run -c release PlaybackProbe --joins --repeat --trace
swift run -c release PlaybackProbe --joins --unmarked --repeat --trace
scripts/check-live.sh
swift run -c release PlaybackProbe --hd --soak --trace
```

The provider cuts into a 1080p H.264/AAC stream at five byte offsets in a four-second keyframe interval. The second fixture omits the transport stream random access flags. At the two-second offset the earlier relay took 7.19 seconds on the marked channel and failed on the unmarked one. The new relay looks for an IDR in the selected video payload when the flag is missing. It keeps whole segments aligned to independent frames and publishes short parts for longer H.264 intervals. It waits until AVPlayer has buffered at least 1.65 seconds before requesting immediate playback. The design follows the [Apple HLS authoring guidance](https://developer.apple.com/streaming/hls-authoring-specification-for-apple-devices.html) for part hold-back and [RFC 8216](https://www.rfc-editor.org/rfc/rfc8216) for TS segmentation. This private loopback playlist has only been checked with AVPlayer on this Mac.

| Join offset after a keyframe | Marked, seconds to decoded frame | Unmarked, seconds to decoded frame |
| ---: | ---: | ---: |
| 0.125 s | 5.933 | 5.950 |
| 1 s | 5.064 | 5.065 |
| 2 s | 4.065 | 4.069 |
| 3 s | 3.053 | 3.064 |
| 3.875 s | 2.176 | 2.172 |

Each run held for seven seconds after the first decoded frame. The largest gap between sampled frames across the ten starts was 0.225 seconds, including the nominal 0.2-second sampling interval. The peak upstream count stayed at one and returned to zero after each run. These figures exclude teardown and UI presentation. The five offsets cover different join positions, so they do not replace five identical warm start measurements. A join just after a keyframe still has to wait for the next one.

The HD packet check reconstructed each completed segment from its parts, removed only the prepended programme tables and compared all remaining bytes in order against the original stream. This includes the interleaved audio, video and timestamps. Separate tests simulate a timestamp reset and a sliding window, checking that already published URLs never point to replacement bytes. HEVC IDR recognition has a synthetic header test only. Multi-programme streams, long programme tables and streams without usable keyframes remain unverified.

### Reconnecting and rendering on Mac

`scripts/check-live.sh` compiles the app's Playback class and runs it against a fresh, synthetic playlist. The provider disconnects on cue, reports active streams and can return a busy account, rejected credentials or a missing channel. Restart the isolated provider after updating the scripts. A fixed five-second disconnect sometimes happened before the decoder advanced or the test could pause. The runner now uses a fresh run identifier and triggers each drop only after confirming a decoded picture and advancing time, or a pause. The independent startup tests still measure the full time from selection. The check looks for moving video, selection retention and a complete teardown. The player allows one automatic reconnect after a playing channel drops, with a new availability check for Xtream. It does not loop on a second failure. A manual retry starts a new attempt.

To isolate native presentation, run `scripts/check-live.sh --hd-only`. The test uses a muted AVPlayer and a non-key AppKit window. In the first version, installing the native view after playback started left it without a ready-for-display signal despite the media clock advancing by six seconds. Installing it during tuning produced that signal in 3.62 seconds on the same unmarked HD channel. Player now mounts the live video view under the loading screen and enables controls when ready. This tests AVKit's signal, not the colours or frame timing on an external screen.

### Guide refresh and offline listings

Run `python3 scripts/check-guide.py` on Mac. It starts a short-lived loopback server and exercises the app's library in memory. An M3U playlist advertises a relative XMLTV URL. The next update changes the streaming URL and returns a login page for the guide. The favourite keeps the new URL and the last usable programme. Automatic updates stop on failure. Retry fetches a corrected guide and disconnect clears the data. Additional tests cover expired listings, different accounts, removal of programmes, legacy caches and XMLTV time offsets.

While the app is active and idle, successful guides are eligible for refresh one hour before the latest listing ends. The interval is bounded between 30 minutes and four hours. A failed refresh displays the date of the saved listings in Live TV if any are still available. A guide that legitimately returns no programmes clears cached listings.

### Track handoff at 18:42

On the isolated Jellyfin 12.4.0 server, Play and Stop alone preserved the position but left the original German track selected after choosing English. A Progress event with the selection changed the server's remembered audio index. Player now sends that event immediately when changing tracks, before a queued stop can supersede an interval update. A resumed item uses the server selection where available. Fresh playback still prefers a marked original.

The check opened two independent sessions in the Mac app's playback code. It changed tracks while paused, closed immediately and resumed in the other session. At 1,122 seconds, it fetched the in-band HLS segment covering the resume point and piped its bytes to FFmpeg without putting a signed URL on the command line. In the first direction the signal matched 880 Hz and the caption read “Back at the lake”. In reverse it matched 440 Hz and the caption was off. Both AVPlayer instances sought to exactly 1,122 seconds. A separate fresh-start request chose the original German audio. This tests the stream sent by the server, selected text and player position. It cannot verify speaker output, lip sync, content with several alternate renditions or physical-device handoff. The fixture user has both Jellyfin remember-selection preferences enabled.

### Mac navigation and seeking in build 5

The guide check also hosts the SwiftUI guide in a non-key AppKit window. It opens a list of 150 stations, steps backwards from station 1 and checks that 150 scrolls into view on return. Stepping forward restores station 1. In Favourites it moves from 20 to 79 and preserves the filter. This exercises the selection and scroll code directly. It still needs a remote and keyboard walkthrough with a fresh viewer.

In the running debug app, ⌘1 through ⌘3 switched sections. ⌘F placed the cursor in Search. A single query matched a film and a live channel. The Mac accessibility tree exposed the partially watched episode as a button with its resume time. With the episode paused at 18:47, two quick right-arrow presses showed 19:07. One left-arrow press returned to 18:57 and restored the caption. A second returned to 18:47, which the library showed after closing playback. The native AVKit time label can lag while paused. A separate position readout shows the seek target and then the actual result. The track check independently reads the AVPlayer timeline after seeking in both directions. These checks do not include a spoken VoiceOver session.

### Timing checks for the live relay

Run `python3 scripts/check-sync.py` with FFmpeg 8 and Swift installed. It generates 30 minutes of video in a temporary directory, using 160 × 90 H.264 at 25 frames per second with AAC and four-second keyframe intervals. A flash and an 880 Hz tone occur two seconds into each minute. Transport-level random access indicators are suppressed. The helper feeds uneven chunks to the Swift segmenter and writes each newly published part in order. It decodes both the source and the resulting stream with FFmpeg, compares the video and audio onsets and removes the temporary files.

The test processed 1,799 parts, completed 449 segments and retained eight at the end. All 30 pairs were present. The peak reported offset was 0.02 ms and the maximum change relative to the input was 0.00 ms at the displayed precision. There was no measurable difference between the first and last pairs. This measures timing in the compressed stream after segmentation. It runs offline and cannot establish display or speaker latency, lip sync in AVPlayer or audio quality over AirPlay.

During a separate HD run, `scripts/check-live.sh --check-occupied` read the Xtream account limit while one stream was already active. The app's availability check reported busy. The provider counters showed no additional video request or rejected connection. To reproduce, invoke that option only while the isolated provider has an active TS viewer. Run the normal interruption suite separately with the provider idle.

### Thirty minutes of 1080p after ten switches

The release probe from `f2fa9c8` alternated between the two 1080p H.264/AAC fixtures with two- and four-second keyframe intervals, starting at an independent picture. The transport stream parser, relay, live startup logic and probe remained unchanged through build 5. The first decoded frame arrived in 2.073 seconds. The following ten starts took 2.051, 2.054, 2.039, 2.037, 2.063, 2.061, 2.034, 2.018, 2.051 and 2.060 seconds. The median was 2.051 seconds and the slowest was 2.063 seconds, excluding the previous stream's teardown.

The final channel advanced 1,800.015 seconds in a 30-minute real-time hold. The longest gap between sampled pictures was 0.246 seconds at a nominal 0.2-second sampling interval. The highest resident memory reading at the minute marks was 143 MiB for the probe process. The provider counted eleven new streams, at most one at once, no new busy responses and zero active streams after teardown. This was a muted loopback experiment with generated media. It can catch long stalls and overlapping connections. It cannot count individual dropped frames or measure audio heard by the viewer.

### Selection to AVKit on Mac, build 5

With both local servers running, the HD fixtures present and the provider idle, run `scripts/check-starts.sh`. The script compiles the app's library, root view, native player view and playback code with optimizations. It opens a non-key AppKit window at 900 × 600, mutes the player and makes synthetic selections. Use `--direct-only` for the Jellyfin portion alone. None of the temporary connections are remembered.

The clock starts just before the playback or next-channel action. Each measurement requires a different AVPlayerItem and AVPlayerView from the previous selection, the loading state to clear and AVKit to report ready for display. It then verifies that media time advances. Channel steps include the previous player's teardown, the 300 ms delay and the availability check for Xtream. Results from the Mac on loopback with app code from `8e1cc05` were as follows.

| Playback path | Initial selection | Warm starts or changes in seconds | Warm median | Warm maximum |
| --- | ---: | --- | ---: | ---: |
| Jellyfin MP4, direct play | 0.336 | 0.148, 0.136, 0.142, 0.119, 0.139 | 0.139 | 0.148 |
| Xtream HLS | 0.295 | 0.514, 0.518, 0.532, 0.533, 0.541 | 0.532 | 0.541 |
| M3U 1080p TS, alternating keyframe intervals | 2.150 | 2.495, 2.489, 2.504, 2.499, 2.478, 2.491, 2.511, 2.515, 2.475, 2.486 | 2.493 | 2.515 |

The median for five changes into the two-second keyframe channel was 2.495 seconds. The five changes back into the four-second channel had a median of 2.491 seconds. The provider counted eleven TS connections, a peak of one, no rejections and zero remaining after closing. The HLS fixture uses a rolling playlist shared by the test channel URLs. Its requests are outside the provider's continuous-stream counter. The test does not measure a physical keypress, app startup or the panel's first visible pixel.

### Mac regression checks for build 6

The clean release snapshot from `91acc29` uses Swift 6.4.2 with Xcode 27.2. The Xcode Mac tests and the release Swift package tests with local fixtures each passed 37 tests. The recovery probe restored 1122.246 seconds after an interrupted pause, then resumed at 1122.245 seconds. In the track check, the two resumed sessions again received the expected 880 Hz and 440 Hz tones. The offline 30-minute timing check found all 30 marker pairs. The real-time 30-minute hold above was on the earlier build.

The controlled run of `scripts/check-live.sh` used the same app code. One disconnect recovered with the selected channel, a second stopped automatic retries, cancelling a reconnect closed the stream and a paused channel stayed paused. The intentional busy, rejected and missing responses required explicit action. The no-marker HD channel reported ready for display after 3.622 seconds. An occupied slot caused no extra video request.

The new run of `scripts/check-starts.sh` measured a 0.147-second median for five warm direct starts and 0.544 seconds for five changes on Xtream HLS. The ten 1080p TS changes took 2.491, 2.516, 2.516, 2.529, 2.483, 2.516, 2.519, 2.510, 2.513 and 2.502 seconds. All eleven continuous connections closed, with a peak of one and no rejections.
