# The path to a private alpha

**Now** · [Build Kater on Mac](docs/GUIDE.md#try-it-on-mac), [repeat the simulator checks](docs/SIMULATORS.md) and [review the playback evidence](docs/PLAYBACK.md)

**Next** · [Run the same evening on physical devices](docs/FIELD-TEST.md) with an authorised library and live channel.

**Release** · Give `0.1.0-alpha.1` to a small group using their own sources.

[The manifesto](MANIFESTO.md) describes the whole product. For alpha, one evening should work end to end.

> Start an episode on iPhone with original audio and English subtitles. Pause at 18:42 and resume on Apple TV without searching. Switch to a favourite live channel. Take the media server offline and verify that live TV still works on Mac.

## Where the alpha stands

The local development version is **0.1.0 (35)**. See [build 35 iPhone playback](docs/BUILD-35.md#physical-iphone-playback) and [service checks](docs/BUILD-35.md), [build 34 subtitle checks](docs/BUILD-34.md), [build 33 evidence](docs/BUILD-33.md) and the [build 32 baseline](docs/BUILD-32.md) for local checks. The build 31 [hybrid build](docs/LGPL-BUILD.md) passed local archive checks for iOS, macOS and tvOS without distribution signing. [TestFlight preparation](docs/TESTFLIGHT.md), third-party notices and hardware checks are still in progress.

The [build 31 playback check](docs/PLAYBACK.md#build-31-viewing-controls) covers cross-episode behaviour on Mac. Future work is listed under [player and library improvements](ROADMAP.md#player-and-library-improvements) and [live TV and discovery](ROADMAP.md#live-tv-and-discovery).

### What earlier builds proved

The [iPhone checks](docs/PLAYBACK.md#build-14-on-a-physical-iphone) cover changing languages during playback, pausing, seeking, resuming and selecting the following episode. Listen on speakers and headphones, change routes and try Picture in Picture. Check Apple TV focus and the guide on hardware with a real provider before expanding access. Earlier device results below describe earlier revisions.

| Area | Evidence to date | Still needed |
| --- | --- | --- |
| Design | Two FigCraft files cover 63 frames. Home combines unfinished titles, upcoming episodes, saved titles and live channels. Movie and series pages use Jellyfin artwork and metadata. On iPhone, the close button, track menu, episode and channel lists share the playback overlay. The controls fade together. | Observe a first-time viewer and revise the flows they struggle with. |
| App | Xcode 27.2 builds all three targets. A development-signed build launched on an iPhone 16. The [compact iPhone checks](docs/SIMULATORS.md#larger-text-and-contrast) cover the largest text setting with increased contrast in Simulator. | Sign and test on Apple TV. Check VoiceOver and navigation on hardware. |
| Jellyfin | The [physical iPhone](docs/PLAYBACK.md#build-14-on-a-physical-iphone) played MP4 directly and switched audio on H.264 and HEVC streams without re-encoding either track. The Mac played MP4 and negotiated MKV locally. iPhone and TV simulators resumed at 18:42 in both directions. | Recheck cold starts when Jellyfin is busy. Repeat the handoff on hardware. Listen to the result and check caption timing. |
| IPTV | The local M3U and Xtream provider supplies XMLTV, HLS and continuous TS. The iPhone guide includes a timeline, a programme search and a sample mode. Each simulator completed ten channel changes with no overlap. The iPad guide and playback ran in portrait and landscape. | Measure a real provider with an available slot. Check video and audio together for 30 minutes. |
| Background audio and CarPlay | iOS shares one player between the app and the CarPlay menu. iPhone and iPad simulators exercised background playback, Now Playing data and audio and video menu selections. | Verify actual controls, routes, vehicle permissions and display transitions. |
| Delivery | Local snapshots include a revision. All three targets offer an opt-in report. | Verify signing and installation by a second person. No distribution build is ready. |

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
- [ ] Confirm signing and deployment on a physical Apple TV.
- [x] Create SwiftUI app targets for iOS/iPadOS, macOS and tvOS. Share source clients, identifiers and playback state in Swift packages. Keep platform navigation, focus and presentation in the app targets.
- [x] Build a tiny player with a source picker and a stop button. Start with AVPlayer and AVKit. Exercise a direct-play MP4, a multi-track MKV negotiated through [Jellyfin](https://jellyfin.org/docs/general/post-install/transcoding/), a known-good [HLS stream](https://developer.apple.com/streaming/) and an authorised continuous MPEG-TS channel over HTTP.
- [ ] Compare the actual Xtream/Dispatcharr output with the HLS control. Measure first picture, audio sync and recovery after interruption. If continuous TS fails, try a local remux that preserves the streams. Evaluate a second engine only against a failing sample. Check licensing, App Store suitability, energy use, track selection and AirPlay before adopting it.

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

[Repeat the iOS checks](docs/SIMULATORS.md#background-playback-and-carplay) before testing a dashboard. The core build registers a template scene and requests no CarPlay entitlements. Review the audio and video categories with [Apple](https://developer.apple.com/carplay/) before configuring a provisioning profile. Confirm the combination Apple authorises for this app. Follow [Apple’s video guidance](https://developer.apple.com/videos/play/wwdc2026/212/) and let the car and system decide when video is available.

Test a parked match, continuous commentary when the car removes video, and picture returning in sync when allowed. Also test an audio-only car. Record simulation, entitlement approval and vehicle verification separately. Keep the core alpha installable if vehicle testing or entitlements are pending. Advertise only verified capabilities.

## 5. Decide when to call it alpha

Run these checks on a versioned candidate. Compare the [Mac fixture measurements](docs/PLAYBACK.md) with the same actions on each device. Record the results separately for local fixtures and real sources.

| Check | Proposed pass condition |
| --- | --- |
| First picture | On a stable local network, median of five warm starts per device at or below 3 seconds for direct play and 5 seconds for a channel change. Measure from selection to first rendered frame. Record cold launch, worst case and server transcoding separately. |
| Continuity | Pause at 18:42. Resume within two seconds on the other device after progress is acknowledged. Check original audio and selected subtitles. Repeat in the reverse direction. |
| Live reliability | Ten sequential channel changes with no overlapping upstream sessions, followed by 30 minutes on one channel without a crash or sustained audio drift. |
| Recovery | Each source works alone. Missing guide data leaves channels playable. A busy account explains the conflict. An expired session affects only its own source. |
| Devices | Run the complete journey on physical iPhone, Apple TV and Mac. Repeat browsing and playback at two iPad window sizes. Label any simulator-only coverage. |
| Delivery | A second person can install a signed build, connect their own source and report a problem. No known crashes in these paths, lost progress or credential leaks. |

Log device, OS, build, fixture, playback method, network, timings, result and a redacted failure note per test. Start with local signed builds. Prepare [TestFlight](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/) when signing and tester access are ready. Tag the exact tested commit with release notes, known limitations and instructions to return to the preceding build.

## Scope and pacing

For one developer, budget **2–4 focused days** for design and review, **3–6** for setup and playback experiments, **10–16** for the three source and navigation steps, and **4–7** for device polish and testing. That gives a provisional **19–33 working days**. Re-estimate after the first real channel plays. A new decoding engine, external approvals and hardware access could extend the schedule.

The [implementation roadmap](ROADMAP.md) starts with migration tests and two independent Jellyfin connections. After alpha, take Emby and Plex through the same acceptance tests. The roadmap covers cross-provider deduplication, file libraries, sync, downloads and distribution. Advanced guide features and recommendation learning can follow. YouTube is on hold. Verify the [MPL 2.0 source notice](NOTICE.md), third-party credits and build instructions against a clean checkout before opening the repository to contributors.
