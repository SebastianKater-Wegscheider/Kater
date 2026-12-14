# Preparing Kater for TestFlight

The Direct Play beta has a [separate mpv and FFmpeg profile](LGPL-BUILD.md). Run `python3 scripts/lgpl.py` followed by `python3 scripts/testflight.py --lgpl`. Licensing, export compliance and hardware tests are still open.

This guide covers the **default AVPlayer build in KaterTestFlight.xcodeproj**. The [development project](../project.yml) uses AVPlayer and mpv. The [TestFlight configuration](../testflight.yml) builds a separate app with AVPlayer and MediaCore. The projects use identical scheme names. Check the project name in the window title before archiving.

| Scheme | Devices | Distribution bundle identifier |
| --- | --- | --- |
| KaterMobile | iPhone and iPad with iOS or iPadOS 26 or later | `cloud.kater.player` |
| KaterTV | Apple TV with tvOS 26 or later | `cloud.kater.player` |
| KaterMac | Mac with macOS 26 or later | `cloud.kater.player` |

## Local preparation without an Apple team

Use a Mac with full Xcode, a compatible Swift version, the required platforms, XcodeGen and Python 3. Local verification used Xcode 27.2 and XcodeGen 2.49. This distribution profile resolves no third-party Swift packages. The optional review media generator requires a local FFmpeg installation.

```sh
python3 scripts/testflight.py
```

The [archive script](../scripts/testflight.py) copies sources and configuration once into `.local/testflight/<UTC-timestamp>/Inputs/`. It generates the project there, creates three unsigned release archives for devices, checks them and saves logs and `report.json`. The report records version, build number, revision, architecture, SDK and the SHA-256 of each executable. The suffix `-modified` indicates local changes. Keep the entire directory private because the inputs include source code.

To recheck existing archives, set `ARCHIVE_DIR` to the common parent directory of all three archives.

```sh
python3 scripts/testflight.py --verify "$ARCHIVE_DIR"
```

For work in Xcode, run the following from the repository root. Make permanent project changes in the YAML files. XcodeGen replaces the generated project files on each run.

```sh
xcodegen generate --spec testflight.yml
open KaterTestFlight.xcodeproj
```

### Beta scope

- Jellyfin, M3U, XMLTV and Xtream Codes remain available. The reference format is MP4 with H.264 and AAC. Jellyfin can repackage compatible MKV tracks as HLS. DTS and TrueHD may require explicit permission to convert audio. This build excludes direct mpv playback, embedded PGS via mpv and on-device CarPlay. See the [mpv licensing review and alternatives](PLAYER-LICENSES.md).
- [PrivacyInfo.xcprivacy](../Config/PrivacyInfo.xcprivacy) declares app preferences and timestamps in the app’s image cache. Review [required API reasons](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitype) and the privacy report whenever functionality changes. **Privacy in Kater** is available before sign-in and through source management or TV settings. Apple may process TestFlight feedback and diagnostics separately.
- [Mobile devices](../Config/DistributionMobile.plist) retain background playback. All platforms use a narrow exception for local networks. Use HTTPS with a trusted certificate for external servers. Public HTTP streams may fail. The [Mac sandbox](../Config/DistributionMac.entitlements) permits connections to selected sources and the [TV relay](../Sources/MediaCore/LiveRelay.swift) bound to 127.0.0.1.
- [ITSAppUsesNonExemptEncryption](https://developer.apple.com/documentation/bundleresources/information-property-list/itsappusesnonexemptencryption) is `false` for this variant. The reviewed configuration uses system services including CryptoKit, Security and TLS. Confirm the [export classification](https://developer.apple.com/help/app-store-connect/reference/app-information/export-compliance-documentation-for-encryption/) before first submission. Reassess it after adding libraries or custom cryptography.
- Local Mac builds still use `cloud.kater.player.mac`. The new sandbox has separate app storage. Sign-ins, favourites and progress may not transfer. The code uses the same Keychain service name. Start with a separate test account and verify that the existing installation remains unaffected. iOS and tvOS already use the beta identifier. TestFlight and local builds can replace each other.

### Local results on 14 December 2026

All three unsigned device archives built for version 0.1.0 (27). Checks confirmed the common identifier, privacy manifest and localised network notices. The package graph, archive contents and linked binaries contained no mpv or FFmpeg libraries. The verifier rejected both modified test copies, one with an extra framework and one with an expanded network exception.

The local suite passed 88 tests, including [avOnlyDistributionNeverFallsBackToMPV](../Tests/MediaCoreTests/NativePlaybackTests.swift). A separate ad hoc signed Mac test app used the archived MediaCore and the app’s sandbox entitlements to load two test channels and the current guide. AVFoundation reported both HLS playlists as playable. The relay served an HLS playlist from MPEG-TS over loopback. This test did not cover the full interface, playback quality, Apple signing, switching devices or App Review.

## Once an Apple team is available

1. Select the appropriate individual or organisation in the [Apple Developer Program](https://developer.apple.com/programs/enroll/) and review the agreements. Check availability of `cloud.kater.player` and “Kater” in the intended team. Create an explicit App ID and [one record for iOS, macOS and tvOS](https://developer.apple.com/help/app-store-connect/create-an-app-record/add-a-new-app/). The suggested SKU is `KATER-001`. If the identifier changes before first upload, update the script checks as well.
2. Assign the team to the app targets in **Signing & Capabilities**. Automatic signing is configured. Verify device installation and the required profiles. The local preview is unsigned. Archive again with the team for distribution.
3. Select a generic device destination or **Any Mac** for each scheme and run **Product → Archive**. Alternatively, the script can use existing signing profiles. The example assumes build number 28 is available. Select a new unused number for each subsequent upload. Version values come from [project.yml](../project.yml).

   ```sh
   python3 scripts/testflight.py --team "$APPLE_TEAM_ID" --build-number 28
   ```

4. Open the signed `.xcarchive` files in Organizer. Check team, version, build number and privacy report. Run **Validate App** and upload through [Distribute App → App Store Connect](https://developer.apple.com/documentation/xcode/distributing-your-app-for-beta-testing-and-releases). Use standard App Store Connect distribution if external testing is planned. **TestFlight Internal Only** restricts testing to team members. The script performs no upload.
5. In [App Store Connect](https://appstoreconnect.apple.com/), wait for processing, answer export questions and create an internal TestFlight group. Add the appropriate builds for each device. Before the first invitation, start an episode on iPhone and resume on Apple TV. Sign in again on Mac, quit and reopen the app. Use the remote to switch sources and subtitles. Repeat the [field test](FIELD-TEST.md) with a second account.
6. For [external testing](https://developer.apple.com/help/app-store-connect/test-a-beta-version/invite-external-testers/), supply the [test information](https://developer.apple.com/help/app-store-connect/test-a-beta-version/provide-test-information/) and demo access described below. Create a group, submit builds for beta review and send initial email invitations after approval. [TestFlight builds](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/) remain available for testing for up to 90 days. If a problem occurs, stop distribution and select a verified earlier build if available. A downgrade does not restore previous data.

## Prepare a demo for Apple

```sh
python3 scripts/review-media.py
```

The [generator](../scripts/review-media.py) creates two 150-second synthetic episodes with a test pattern and quiet audio, German and English SRT files and two finite HLS examples with M3U and XMLTV in `.local/testflight/review-media/`. FFmpeg runs on the development Mac. The generator copies no libraries into the app. Regenerate the guide shortly before review because it covers about 14 days.

1. Add only the `Shows` subdirectory to a separate Jellyfin test library. Disable internet metadata for the test series. Create a restricted account with access only to these files. Verify that Jellyfin offers to resume the episode after pausing at 01:00.
2. Host only the contents of `TV` on a review-accessible HTTPS server. The relative links in `channels.m3u` point to the HLS playlists and `guide.xml`. The short programmes exercise the controls without continuous streaming. Check MIME types for M3U8 and TS.
3. For Xtream Codes, provide a separate authorised test account with the same samples. The script does not create an Xtream service. Keep the development server from `scripts/provider.py` on the local test network.
4. Check access from outside the local network. Enter credentials only in the private review section. Maintain access throughout review and rotate or disable the test accounts afterwards. Keep personal libraries and internal logs private.

## App Store Connect copy

External invitations require a feedback address, contact name, phone number, email, demo URLs and test credentials. The copy below covers the AVPlayer variant. The eventual store page also needs a public privacy policy specific to the provider, contact details and a support URL.

### Beta description

Kater plays Jellyfin libraries and live TV from M3U or Xtream sources on iPhone, iPad, Apple TV and Mac. Episodes can resume on another device. Playback controls include subtitle selection, and the guide lists favourite channels. An authorised source is required. This beta uses Apple’s player. Some formats require Jellyfin to repackage or convert the media.

### What to test

Start an episode, change the audio or subtitles and pause after about a minute. Resume with the same Jellyfin account on a second device. Check the position, audio and subtitles. Switch live channels several times and return to the guide. Include the device, OS version, build, steps and result in feedback. Omit credentials, server addresses, playlist links and private media.

### Private review notes

Replace the bracketed fields before submitting. Provide the review username and password in the sign-in fields.

> Kater plays media from connected sources. It does not sell subscriptions or supply a channel catalogue. For review, choose Jellyfin, enter [Jellyfin HTTPS URL] and sign in with the review credentials. Open Kater Lab, play episode 1 and select an English or German subtitle. Pause at 01:00 and return to Home to resume.
>
> For the live TV interface, add [HTTPS URL ending in channels.m3u] as an M3U playlist. Open Live TV and switch between Kater Lab 1 and Kater Lab 2. The review feeds are short, synthetic HLS samples with a programme guide. To test Xtream Codes, use [review endpoint and separate test credentials]. All samples are provided for review.
