# The path to a private alpha

**Private development build · 0.1.4 (58)**

Prepare the [hybrid archives](docs/HYBRID-TESTFLIGHT.md) for iPhone, iPad and Apple TV. Check the distribution configuration against the [optional service decisions](docs/OPTIONAL-SERVICES.md) before submitting. Track native Mac review separately.

**Earlier TestFlight upload**

We uploaded **0.1.0 (44)** from [commit a7becee](https://github.com/SebastianKater-Wegscheider/Kater/tree/a7becee4ed26fd683215102ee8d74ca999742c3c) for iOS, tvOS and macOS. Reserve `0.1.0-alpha.1` for the revision that passes acceptance.

Keep the full [hybrid player](docs/HYBRID-TESTFLIGHT.md) on iPhone, iPad, Apple TV and Mac. The maintainer verifies the candidate first. After the [preparation checks](#before-inviting-anyone), invite one person privately through TestFlight. Open the public beta only after the external build passes TestFlight App Review and the checks below are complete.

[The manifesto](MANIFESTO.md) describes the whole product. For alpha, one evening should work end to end.

> Start an episode on iPhone with original audio and English subtitles. Pause at 18:42 and resume on Apple TV without searching. Switch to a favourite live channel. Take the media server offline and verify that live TV still works on Mac.

## Where the alpha stands

Test one Jellyfin library with a direct MP4 and a multilingual MKV, plus one authorised live source with a guide. Exercise AVPlayer, mpv and the switch between them. Include 4K HEVC Main 10 on a compatible TV, HLS and continuous MPEG-TS. Keep the original video, audio choices and captions. Check the actual route and flag any unexpected server conversion.

Other sources, file shares, downloads, audiobooks and optional services stay available as implemented. Run a basic check of each [supported integration](docs/CANDIDATE.md) and apply privacy, licence and safety checks to everything in the build. Broader provider comparisons and the [eight-connection scenario](ROADMAP.md) follow the first handoff. Leave CarPlay, Cast, iCloud sync and unverified Top Shelf behaviour out of the invitation.

### Before inviting anyone

| Who | Evidence needed | Status |
| --- | --- | --- |
| Maintainer | Review the remaining dependencies and freeze a clean revision. Verify the [native build](docs/NATIVE-FROM-SOURCE.md) for all four platform and CPU combinations, repeat the eight Mac playback comparisons and check the matching source package. | Local comparison passed. Final candidate pending. |
| Publisher | Confirm distribution rights for the linked libraries, codecs, patents, Apple terms and enabled services. Check notices, source delivery, privacy answers, actual network traffic and export declarations. | Open |
| Release engineer | Verify the Apple team, bundle IDs, profiles and TV app group. Sign and verify all three [hybrid archives](docs/HYBRID-TESTFLIGHT.md) from the same commit, with matching symbols, build number and checksums. | Verified for 0.1.0 (44) |
| Maintainer | Run the [device checks](#5-decide-when-to-call-it-alpha) on that build, including fresh install, upgrade, recovery and a private report. Resolve any crash, leaked data, profile mix-up, lost progress or playback regression. | Open |

Use the appropriate TestFlight group and complete any required beta review. Follow the [first invitation procedure](#scope-and-pacing) before widening access.

See [builds 32–39](docs/ROADMAP-DELIVERY.md) for earlier source, subtitle, profile and playback checks. The [build 31 playback check](docs/PLAYBACK.md#build-31-viewing-controls) covers cross-episode behaviour on Mac. Future work is listed under [player and library improvements](ROADMAP.md#player-and-library-improvements) and [live TV and discovery](ROADMAP.md#live-tv-and-discovery).

### Evidence so far

The [iPhone checks](docs/PLAYBACK.md#build-14-on-a-physical-iphone) cover changing languages during playback, pausing, seeking, resuming and selecting the following episode. Listen on speakers and headphones, change routes and try Picture in Picture. Check Apple TV focus and the guide on hardware with a real provider before expanding access. Earlier device results below describe earlier revisions.

| Area | Evidence to date | Still needed |
| --- | --- | --- |
| Design | The [latest walkthrough](design/FEATURE-JOURNEYS.md) covers 484 linked frames on four platforms. Title actions sit beside Play or Resume. Portrait playback on iPhone keeps controls clear of the picture. | Observe a first-time viewer and revise the flows they struggle with. |
| App | Build 43 was installed with development signing on iPhone 16 and Apple TV. That development build omitted Top Shelf. The TestFlight archive includes it. The [compact iPhone checks](docs/SIMULATORS.md#larger-text-and-contrast) cover the largest text setting with increased contrast in Simulator. | Check VoiceOver, focus, routes, lock-screen controls and Top Shelf privacy on signed hardware. |
| Native libraries | The [GnuTLS 3.8.14 update](docs/PLAYBACK.md#gnutls-update-on-the-build-43-app-sources) in `9c39616` includes GNU Libtasn1 4.21.0. All eight Mac comparisons matched both the previous hybrid and the original reference. | Repeat on the frozen candidate and verify playback on hardware. |
| Hybrid playback | Nine automated, muted Apple TV runs completed in the earlier build 43 investigation. The 4K case used direct HEVC Main 10 with VideoToolbox. | Measure the first visible frame and listen for sync. Repeat early HD seeks during HDMI changes and compare dropped frames with stable output. |
| Mac | The [viewing test](scripts/check-viewing.swift) exercised MP4 and MKV with the source-built player. It checked the toolbar, automatic advance, sleep timer, saved subtitles and timing after reopening. | Reopen Sources and Services & Privacy from the running app with an empty and a connected profile. Check keyboard focus, Back and window restoration. |
| Jellyfin | The [physical iPhone](docs/PLAYBACK.md#build-14-on-a-physical-iphone) played MP4 directly and switched audio on H.264 and HEVC streams without re-encoding either track. The Mac played MP4 and negotiated MKV locally. iPhone and TV simulators resumed at 18:42 in both directions. | Recheck cold starts when Jellyfin is busy. Repeat the handoff on hardware. Listen to the result and check caption timing. |
| IPTV | The local M3U and Xtream provider supplies XMLTV, HLS and continuous TS. The iPhone guide includes a timeline, a programme search and a sample mode. Each simulator completed ten channel changes with no overlap. The iPad guide and playback ran in portrait and landscape. | Two live HLS stations played in a short hardware check. Verify continuous viewing and sound together for 30 minutes with an authorised provider. |
| Audiobooks on iPhone | Two iOS Simulator runs with the [cover fix](Sources/MediaPlayer/SystemPlayback.swift) in `15b5251` verified background image requests, rapid changes, a book without a cover and Stop in Now Playing. | Repeat the [cover checks](ROADMAP.md#audiobook-covers-on-iphone) on a locked iPhone and change audio routes during playback. |
| Background audio and CarPlay | iOS shares one player between the app and the CarPlay menu. iPhone and iPad simulators exercised background playback, Now Playing data and audio and video menu selections. | Verify actual controls, routes, vehicle permissions and display transitions. |
| Delivery | All three targets offer an opt-in report. The local Mac check verifies the separate AVPlayer archive. | The three signed hybrid archives match the same source revision, including the Libmpv symbols. Test installation by a second person. |

## 1. Design that evening in FigCraft

The first draft has 26 frames across five scenarios. A second FigCraft file adds 37 frames for first use and interruptions. Start with the [design review](design/README.md) and its editable prototype. Use Apple’s actual [iOS and iPadOS 27](https://www.figma.com/community/file/1651309003795292092/ios-and-ipados-27) and [macOS 27](https://www.figma.com/community/file/1651309434229735362/macos-27) Figma components. Check glass over both bright and dark footage. Keep titles, captions and the guide legible when transparency is reduced.

| Pass | Deliverable | Review question |
| --- | --- | --- |
| 1 · Daily use | iPhone Home, playback and subtitle selection. Apple TV resume, guide and live playback. Mac and iPad layouts. | Can someone resume and change sources without knowing how the app is organised? |
| 2 · First use | Start empty. Connect just Jellyfin, just IPTV, then both. Show the sign-in flow on the TV with a remote. | Can someone get to their first picture without credentials for the other source? |
| 3 · Interruption | Try an unavailable server, expired sign-in, missing guide, unavailable channel and a busy stream. Include a CarPlay transition storyboard. | Can someone recover without losing their place, taking another viewer’s stream or guessing what failed? |
| 4 · Handoff to development | Record the chosen navigation, control states, focus paths, type roles, colour contrasts and accessibility alternatives next to the frames. | Which parts use system controls? Which custom elements earn their place? |

**Design exit.** Walk a fresh viewer through the tasks without coaching. Record the first wrong turn in each task, revise and repeat. Aim for one activation from the selected Continue Watching item to playback, and at most two from Home to a favourite channel. Trace Back, keyboard focus and the remote path in both directions. Document remaining unknowns for hardware tests. A clickable frame cannot prove streaming, synchronization or remote behaviour.

![Apple TV alpha concept with a focused Resume action and a live channel shortcut](design/previews/tv-home.png)

## 2. Prove playback before building the catalogue

- [x] Set up full [Xcode](https://developer.apple.com/support/xcode/) with iOS and tvOS runtimes and shared test schemes. Xcode 27.2 passed its first-launch check.
- [x] Sign and launch on a physical iPhone with a Personal Team.
- [x] Confirm development signing and deployment on a physical Apple TV with the hybrid player. Distribution signing and the TV extension were verified in the TestFlight archive. Hardware checks for Top Shelf remain open.
- [x] Create SwiftUI app targets for iOS/iPadOS, macOS and tvOS. Share source clients, identifiers and playback state in Swift packages. Keep platform navigation, focus and presentation in the app targets.
- [x] Build a tiny player with a source picker and a stop button. Start with AVPlayer and AVKit. Exercise a direct-play MP4, a multi-track MKV negotiated through [Jellyfin](https://jellyfin.org/docs/general/post-install/transcoding/), a known-good [HLS stream](https://developer.apple.com/streaming/) and an authorised continuous MPEG-TS channel over HTTP.
- [ ] Compare authorised continuous TS with HLS. Measure the first picture, sound, recovery after interruption, energy use and track selection. Record which player handled the stream, any remux and any conversion. Test AirPlay separately for each player.

**Exit.** An iPhone, a Mac and a physical Apple TV each play a Jellyfin episode and a direct IPTV channel, with the playback method and limitations recorded. One HLS demo cannot close the live-TV test. Use isolated fixtures while anyone else is watching. Keep the existing server configuration unchanged.

## 3. Turn the experiment into a player

| Order | Build | Demonstration required before moving on |
| --- | --- | --- |
| 3A · Library | Connect one Jellyfin account, browse films and episodes, start, pause, seek and change tracks. Assess the [official Swift SDK](https://github.com/jellyfin/jellyfin-sdk-swift) against the test server. | Start from a clean install. Report progress on play, interval, pause and stop. Reopen on another device with the same account. Verify position and track selection separately. |
| 3B · Live TV | Connect directly via Xtream Codes or M3U. Map XMLTV guide IDs, handle local time and show favourites plus now and next. | Tune, change channel and return to the same guide row. Stop the old stream before starting the next. Cancel stale attempts. With a one-stream account, never prefetch video or open two upstream sessions. |
| 3C · Bring them together | Combine Continue Watching, favourite channels and a search across titles and channels. Use source-scoped IDs. Keep cached listings available when one source fails. | Search for a title and a channel. Disconnect each source in turn. Retry only the failed source. Sign out and confirm that private listings and credentials are cleared. |
| 3D · Native polish | Finish TV focus restoration, Mac keyboard and window behaviour, iPad resizing, readable captions, VoiceOver and reduced-motion and transparency settings. | Run the same tasks by touch, keyboard and remote. Hide controls and check that captions remain readable and the picture returns to full brightness. |

**State rules.** Jellyfin owns watched status and resume position. Verify what it persists for language tracks. Match by language and role across devices, since track numbers can change. If the exact choice cannot travel, expose the fallback and record the limitation. Keep channel favourites local for alpha. Store credentials in Keychain, redact stream URLs and tokens, use synthetic test data in Git and collect no analytics.

## 4. CarPlay in parallel

[Repeat the iOS checks](docs/SIMULATORS.md#background-playback-and-carplay) before testing a dashboard. The [development configuration](Config/Mobile.plist) registers a CarPlay scene. The [distribution configuration](Config/DistributionMobile.plist) omits it. Review the audio and video categories with [Apple](https://developer.apple.com/carplay/) before configuring a provisioning profile. Confirm the combination Apple authorises for this app. Follow [Apple’s video guidance](https://developer.apple.com/videos/play/wwdc2026/212/) and let the car and system decide when video is available.

Test a parked match, continuous commentary when the car removes video, and picture returning in sync when allowed. Also test an audio-only car. Record simulation, entitlement approval and vehicle verification separately. Keep the core alpha installable if vehicle testing or entitlements are pending. Advertise only verified capabilities.

## 5. Decide when to call it alpha

The maintainer runs these checks on the signed candidate before the first invitation. Compare the [Mac fixture measurements](docs/PLAYBACK.md) with the same actions on each device. Record the results separately for local fixtures and real sources.

| Check | Proposed pass condition |
| --- | --- |
| First picture | On a stable local network, median of five warm starts per device at or below 3 seconds for direct play and 5 seconds for a channel change. Measure from selection to first rendered frame. Record cold launch, worst case and server transcoding separately. |
| Player switch | Repeat the [4K switch](docs/SIMULATORS.md#check-the-tvos-transition-from-avplayer-to-mpv) in both directions. Include Back, rapid reselection, an early seek and a cold start. Check colour, cadence, sound, captions and the return to the menu. Time visible output separately from decoder and media-clock events. |
| Continuity | Pause at 18:42. Resume within two seconds on the other device after progress is acknowledged. Check original audio and selected subtitles. Repeat in the reverse direction. |
| Live reliability | Ten sequential channel changes with no overlapping upstream sessions, followed by 30 minutes on one channel without a crash or sustained audio drift. |
| Recovery | Each source works alone. Missing guide data leaves channels playable. A busy account explains the conflict. An expired session affects only its own source. |
| Devices | Run the complete journey on physical iPhone, Apple TV and Mac. Repeat browsing and playback at two iPad window sizes. Label any simulator-only coverage. |
| Installation and recovery | Verify a clean install and an upgrade. Confirm that settings, sources, downloads and pending progress survive the upgrade. Recover from an interrupted session and inspect a private report for sensitive data. |

Log device, OS, build, fixture, playback method, network, timings, result and a redacted failure note per test. Start with local signed builds. For [TestFlight](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/), prepare release notes, known limitations and recovery instructions. Only offer a previous build after checking data compatibility.

## Scope and pacing

**First pass.** Run the [Mac checks](docs/PLAYBACK.md), [simulator journeys](docs/SIMULATORS.md) and [field test](docs/FIELD-TEST.md). Keep a record of the last working build and test recovery with a disposable profile. A first-time tester should be able to stop using a failed build without deleting their library.

**First invitation.** Have one person install through TestFlight, connect an authorised source and submit a redacted report without Xcode or coaching. Record the outcome and resolve any crash, exposure of private data, playback regression or lost progress before tagging the tested revision.

**Private feedback.** Ask the tester where they first got stuck. Collect device, OS, build, player, action and expected versus observed behaviour. Use [private support](https://player.kater.cloud/support.html) for sensitive reports. Leave out personal titles, media, playlists, server addresses and credentials.

**After Alpha 1.** Repeat the core journey with Emby and Plex, then verify the combined library, NAS and offline scenarios in the [roadmap](ROADMAP.md). Decide on wider access separately.
