# CarPlay for Kater

31 December 2026 · [Roadmap H6](../ROADMAP.md) · **Signed support pending** · iPhone and CarPlay

The [development listening flow](../design/LISTENING-ON-THE-GO.md) adds playlists, saved songs and audiobooks to the driver's list. Music and books use the same player and system commands as iPhone. The signed distribution boundary and the original live commentary check below remain in place.

**First milestone.** With the iPhone locked after first unlock, open Kater from the CarPlay Home Screen in a car without video support. Start a favourite live commentary, hear it through the car speakers, pause, resume and return to the same list. No phone interaction, automatic tuning or second stream.

## Why the icon is missing

The local deployment record shows a successful update from build 39 to **0.1.0 (43)** on an iPhone 16 running iOS 26.6.2. The signed hybrid Release app for that deployment passed signature verification. Its embedded profile and signed entitlements contain no CarPlay permission. Its scene configurations are empty and its executable does not link CarPlay. Background audio is enabled. System playback controls and an app icon are separate capabilities. This is a package inspection, with no live connection to the phone or vehicle.

| Build path | What it contains |
| --- | --- |
| [Development](../project.yml) | [Mobile.plist](../Config/Mobile.plist) registers [CarScene](../Sources/MediaPlayer/CarScene.swift). The mobile target specifies no CarPlay entitlement. |
| [AVPlayer](../testflight.yml) and [hybrid](../testflight-lgpl.yml) device builds | Both inherit the `iphoneos` exclusion of `CarScene.swift` and use [DistributionMobile.plist](../Config/DistributionMobile.plist). The [archive checks](../scripts/testflight.py) reject a CarPlay scene or framework link. |
| [iOS simulator checks](SIMULATORS.md#background-playback-and-carplay) | Exercise list items, selection, progress and command handlers in the app. A real CarPlay launch, vehicle controls and audible output remain open. |

For a future signed build, check [Settings → General → CarPlay → car → Customize](https://support.apple.com/de-de/108415) while parked if the icon is missing. This can restore a hidden eligible app. It cannot grant an entitlement.

## 1. Confirm eligibility with Apple

Check the developer team's approval status for `cloud.kater.player`. If needed, use [Request CarPlay app entitlement](https://developer.apple.com/carplay/) to request **CarPlay Audio** (`com.apple.developer.carplay-audio`). Explain Kater's full video and IPTV scope. Ask Apple to assess a listening experience centred on spoken programmes and sports commentary. [Apple permits audio from video sources](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.carplay-audio) but requires audio playback to be the primary CarPlay task. Approval is uncertain.

**Draft for review before submission**

> Kater is a personal media and live TV player for user-configured sources. We propose a CarPlay audio experience for listening to favourite live broadcasts such as sports commentary and news. People would choose a station from a short list and control one playback session through Now Playing and vehicle controls. The first release would present audio only in CarPlay. Does this use of the audio component of live video qualify for CarPlay Audio?

If Apple declines, clarify eligibility before expanding scope. Keep the existing background audio path and verify system controls separately. A video-only entitlement would leave the icon hidden on cars without video support. No entitlement request has been submitted as part of this plan.

## 2. Review the flow while approval is pending

- Capture the starting state on a stationary test setup. Follow [the design process](../AGENTS.md). [Alpha frame 22](../design/README.md) covers transitions. Extend the editable local FigCraft walkthrough to include launch, favourite selection, Now Playing, Back, cancellation, retry and reconnection. Use fictional stations. Walk each route in Present and link the review in the design index before UI work.
- Start with a short list of saved, suitable live favourites. Avoid exposing the whole TV catalogue when favourites are empty. Defer general film browsing. Test restricted lists, missing guide data, no sources, an expired login, a busy stream and a working second source. Explain unavailable states without asking anyone to operate the phone. Follow the [CarPlay Developer Guide, pages 5–6](https://developer.apple.com/download/files/CarPlay-Developer-Guide.pdf#page=6).
- [Library.restore()](../Sources/MediaPlayer/Library.swift) can stop for profile selection while `restored` remains false. Design a private, finite unavailable state instead of leaving the spinner running. Show no titles for unresolved or locked profiles. Recheck access after profile changes and stale selections.
- The new surface belongs to iPhone's CarPlay scene. iPad shares the mobile binary. Mac and Apple TV have no dashboard scene. Regression-test shared playback on every affected target.

## 3. Prove the icon on a signed iPhone

1. Enable the approved capability on the explicit App ID. Prepare matching development and distribution profiles for their respective builds. Follow [Apple's signing steps](https://developer.apple.com/download/files/CarPlay-Developer-Guide.pdf#page=14).
2. Add an opt-in XcodeGen configuration for `KaterMobile`. Include the scene source, its manifest role and delegate, the system framework and the approved entitlement together. Preserve distribution network restrictions and background audio. Keep the regular build installable without CarPlay. Cover both AVPlayer and the locally deployed hybrid configuration.
3. Give the archive and export checks an explicit CarPlay mode. Verify the signed app and profile agree, the scene resolves and the executable links the system framework. Fail on missing parts, mismatched permissions or accidental inclusion in ordinary builds. Retain all other archive checks.
4. Install over the previous build with the same identity and check saved sources. With the phone app closed, connect by cable and launch Kater from CarPlay. Confirm the list opens, no stream starts and Back works. **Record this result before expanding playback scope.**

## 4. Prove listening and recovery

Reuse [MobileSession](../Sources/MediaPlayer/PlayerApp.swift), [Playback](../Sources/MediaPlayer/Playback.swift) and [SystemPlayback](../Sources/MediaPlayer/SystemPlayback.swift). Use native list and [Now Playing](https://developer.apple.com/download/files/CarPlay-Developer-Guide.pdf#page=23) templates. Request audio presentation for this milestone even on video-capable displays. Handle interruptions and route changes without overriding a manual pause.

| Evidence to collect | Pass condition |
| --- | --- |
| [iOS playback regression](SIMULATORS.md#background-playback-and-carplay) | Same item after pause and resume. Check one active upstream session and correct live metadata. Test HLS first, then MPEG-TS relay and hybrid playback separately. |
| CarPlay Simulator | Test cold launch and an already playing phone, limited lists, touch and rotary controls, both focus directions, Back and retry. Compare with FigCraft at narrow and wide sizes. Check English and German against opposite device languages, accessibility and appearance per [AGENTS.md](../AGENTS.md). |
| [Stationary vehicle](FIELD-TEST.md#background-audio-and-carplay) | Repeat on the original wired setup with audible output. Check steering-wheel controls, Siri interruption, calls, navigation prompts, network loss, unplug and reconnect. No unintended speaker playback, lost selection or duplicate stream. Repeat wirelessly where available. |
| Release candidate | Record build, iOS, display, source type, engine and results separately. Repeat for each supported source. Verify ten channel changes and 30 minutes of listening. Update the guide only for verified combinations. Keep H6 open for outstanding coverage. |

## 5. Evaluate parked video separately

Use iOS 27 or later and a compatible vehicle. The [WWDC26 session](https://developer.apple.com/videos/play/wwdc2026/212/) describes combining entitlements. The [written entitlement rules](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.carplay-video) and [developer guide](https://developer.apple.com/download/files/CarPlay-Developer-Guide.pdf#page=15) restrict combinations. Confirm the supported path with Apple before changing signing. Do not assume both keys are valid.

Verify AirPlay video support per source and engine. Treat `supportsVideoPlayback` as a capability. The car and system decide when pictures are allowed. Simulate permission loss and return on a stationary setup. Require continuous commentary, the same stream and synchronised picture recovery. Repeat the audio-only car test. Track [video acceptance](../ALPHA.md#4-carplay-in-parallel) independently.
