# Preparing Kater for TestFlight

**0.1.0 (43) · Private preparation only.** The [build 40 checklist](PRIVATE-BETA.md) describes the earlier AVPlayer trial. Follow [Alpha 1](../ALPHA.md) for the current plan. Keep all development builds local. The [licence review](LICENSE-REVIEW-40.md) explains the outstanding conditions. None of the commands here uploads a build, changes an Apple account or invites a tester.

The default release command requires the reviewed source-built hybrid with AVPlayer, mpv and SMB. Follow [Hybrid TestFlight preparation](HYBRID-TESTFLIGHT.md).

This guide covers the **separate AVPlayer-only build in KaterTestFlight.xcodeproj**. The [development project](../project.yml) uses AVPlayer and mpv. The [TestFlight configuration](../testflight.yml) builds a separate app with AVPlayer and MediaCore. The projects use identical scheme names. Check the project name in the window title before archiving.

| Scheme | Devices | Distribution bundle identifier |
| --- | --- | --- |
| KaterMobile | iPhone and iPad with iOS or iPadOS 26 or later | `cloud.kater.player` |
| KaterTV | Apple TV with tvOS 26 or later | `cloud.kater.player` |
| KaterMac | Mac with macOS 26 or later | `cloud.kater.player` |

### Signing the tvOS extension

The TV app embeds `KaterTopShelf` with bundle ID `cloud.kater.player.topshelf`. For device signing, assign the same team to both targets and enable the App Group `group.cloud.kater.player.topshelf` for both App IDs. Use matching provisioning profiles. External builds can set `KATER_TV_BUNDLE_ID` in the project to their own identifier. The extension and group names follow that setting. The iOS and macOS targets do not use this group. Check the [Home Screen walkthrough](GUIDE.md#watching-on-apple-tv) on a signed device, including disabling the shelf and switching profiles.

## Local preparation without an Apple team

Use a Mac with full Xcode, a compatible Swift version, the required platforms, XcodeGen and Python 3. Local verification used Xcode 27.2 and XcodeGen 2.49. This distribution profile resolves no third-party Swift packages. The optional review media generator requires local FFmpeg and ffprobe executables.

```sh
python3 scripts/testflight.py --av-only
```

The [archive script](../scripts/testflight.py) copies sources and configuration once into `.local/testflight/<UTC-timestamp>/Inputs/`. It generates the project there, creates three unsigned release archives for devices, checks them and saves logs and `report.json`. The report records version, build number, revision, architecture, SDK and the SHA-256 of each executable. The suffix `-modified` indicates local changes. Keep the entire directory private because the inputs include source code.

To recheck existing archives, set `ARCHIVE_DIR` to the common parent directory of all three archives.

```sh
python3 scripts/testflight.py --av-only --verify "$ARCHIVE_DIR"
python3 scripts/internal_beta.py --av-only "$ARCHIVE_DIR"
```

The second command rejects hybrid archives, mismatched debug-symbol UUIDs, modified source revisions, inconsistent reports and missing source companions. An unsigned set can pass the archive check. It cannot be exported. A clean revision produces `KaterSource.tar.gz` and `KaterSource.json`. Retain both with the corresponding binaries for the [MPL source handoff](LICENSE-REVIEW-40.md#choose-a-build). Give recipients the archive, digest and [build instructions](../BUILDING.md) with their build or a working download link. Open the link as a recipient, compare the revision, extract and build it. Do not rely on the current main branch or an internal archive path. Use the matching verifier revision when checking older archives.

For work in Xcode, run the following from the repository root. Make permanent project changes in the YAML files. XcodeGen replaces the generated project files on each run.

```sh
xcodegen generate --spec testflight.yml
open KaterTestFlight.xcodeproj
```

### Additional checks for build 40

With no account, open Privacy in Kater and find the offline service credits and source licence. Verify Back and Done with the device disconnected. Repeat from an existing profile and confirm the current source, favourites and progress remain unchanged. The AVPlayer app omits the additional player notices. Repeat the [build 39 flows](FIELD-TEST.md#builds-38-and-39--live-tv) before and after the update. Keep the local Mac development application separate from the sandboxed build.

### Additional checks for builds 38 and 39

Install over a build 37 profile with saved IPTV connections and favourites. Check a fresh installation separately. The [Live TV field procedure](FIELD-TEST.md#builds-38-and-39--live-tv) covers provider labels, group edits, version selection and navigation. Verify that build 38 pins and recent stations survive the build 39 update. Test the Apple TV cache eviction path and confirm temporary sources leave no saved names or history.

### Additional checks for builds 36 and 37

- Check that the [hybrid archives](BUILD-36.md#packaging-and-acceptance) contain matching SMB and player frameworks, notices and corresponding source bundles. The AVPlayer-only project omits SMB.
- Try both a clean install and an upgrade over build 35. Verify that saved libraries, positions, custom titles and favourites survive. Check removal and denied local network access.
- Discover a nearby server, connect manually and try signed SMB, guest SMB and anonymous NFSv3. Interrupt a scan, wake a sleeping NAS and change networks while streaming. Check subtitle timing and seeking on a large MKV.
- Compare the requested route in Playback Details with the provider’s actual activity. Inspect the exported report for private data. Repeat long playback, memory checks and channel switching on each device family. See [build 37](BUILD-37.md).

### Additional checks for build 35

Check [Trakt](BUILD-35.md#trakt) with an authorised application and test account on each platform. Verify code approval, token refresh, withdrawal, profile switching, rating removal and the sharing defaults. Confirm which public identifiers and events leave the device. Compare the remote activity with an independent Trakt session. An interrupted completion must produce at most one new watch. Confirm the media server’s own resume state survives a conflicting Trakt entry. Review the service policy and privacy disclosures against the release settings.

Repeat the [local Nextcloud checks](BUILD-35.md#nextcloud) against an approved remote HTTPS deployment. Check folder selection, account removal, seeking and renewal on Mac, iPhone and iPad. Interrupt connectivity during playback and verify recovery without changing the selected video or revealing access details in diagnostics.

### Additional checks for build 34

For upgrades from [build 34](BUILD-34.md), verify [saved subtitles](GUIDE.md#online-subtitles) on each target. Start with a new profile and an isolated fixture that previously enabled automatic downloads. Neither should contact OpenSubtitles or request a key. Test a matching file, another edit, timing, switching back and cancelling removal. Forget legacy access, confirm that the saved track still works, then remove it and reopen the film. Keep credentials out of the test media and archives.

### Additional checks for build 33

See the [build 33 evidence](BUILD-33.md) and [service matrix](CANDIDATE.md). Plex and TMDB are reachable in the AVPlayer build too, including network folders on TV. Before distribution, verify the service terms, intended use, attribution and privacy details for the actual candidate. Test an authorised Plex Home profile and a shared library, including denial, re-pairing and removal. The file identification flow should transmit nothing during a scan. Test a reviewed search, token removal, offline use, a private subfolder, expiry after 180 days and removal across profiles. Verify that pending transfers with expired match IDs are discarded. Document access terms and any approval needed to use an ID with Trakt. On termination stop using the service, revoke access, remove matches and queued IDs in every profile, and verify cleanup before resuming distribution. Keep API tokens and personal accounts out of app bundles, sample libraries and review materials.

### AVPlayer-only beta scope

- Jellyfin, M3U, XMLTV and Xtream Codes remain available. The reference format is MP4 with H.264 and AAC. Jellyfin can repackage compatible MKV tracks as HLS. DTS and TrueHD may require explicit permission to convert audio. This build excludes direct mpv playback, embedded PGS via mpv and on-device CarPlay. See the [mpv licensing review and alternatives](PLAYER-LICENSES.md).
- [PrivacyInfo.xcprivacy](../Config/PrivacyInfo.xcprivacy) covers preferences, timestamps in the app container and selected folders, elapsed retry intervals and available space. The [TV manifest](../Config/TV/PrivacyInfo.xcprivacy) omits selected local files. The [extension](../Config/TopShelf/PrivacyInfo.xcprivacy) reads a local snapshot without these APIs. Run `python3 scripts/check-privacy.py` before archiving. Review [required API reasons](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitype) and the privacy report whenever functionality changes. **Privacy in Kater** is available before sign-in and through source management or TV settings. Apple may process TestFlight feedback and diagnostics separately.
- [Mobile devices](../Config/DistributionMobile.plist) retain background playback. All platforms use a narrow exception for local networks. Use HTTPS with a trusted certificate for external servers. Public HTTP streams may fail. The [Mac sandbox](../Config/DistributionMac.entitlements) permits connections to selected sources and the [TV relay](../Sources/MediaCore/LiveRelay.swift) bound to 127.0.0.1.
- [ITSAppUsesNonExemptEncryption](https://developer.apple.com/documentation/bundleresources/information-property-list/itsappusesnonexemptencryption) is deliberately omitted from both archive profiles pending the account holder’s assessment. The reviewed configuration uses system services including CryptoKit, Security and TLS. Confirm the [export classification](https://developer.apple.com/help/app-store-connect/reference/app-information/export-compliance-documentation-for-encryption/) before first submission. Reassess it after adding libraries or custom cryptography.
- Local Mac builds still use `cloud.kater.player.mac`. The new sandbox has separate app storage. Sign-ins, favourites and progress may not transfer. The code uses the same Keychain service name. Start with a separate test account and verify that the existing installation remains unaffected. iOS and tvOS already use the beta identifier. TestFlight and local builds can replace each other.

### Additional build 32 checks

The [engineering report](BUILD-32.md) covers the hybrid build. The archive verifier checks the local URL scheme, disk-space declaration, packaged key and playlist files and test-only binary markers. A temporary copy of the iOS archive failed each negative test as intended when its URL scheme was removed or when a playlist, key file, credentials file or fixture address was inserted. Signed Mac validation also checks user-selected read access and application-scoped bookmarks. Static checks cannot establish the network behaviour of a signed installation.

### Local results on 14 December 2026

All three unsigned device archives built for version 0.1.0 (27). Checks confirmed the common identifier, privacy manifest and localised network notices. The package graph, archive contents and linked binaries contained no mpv or FFmpeg libraries. The verifier rejected both modified test copies, one with an extra framework and one with an expanded network exception.

The local suite passed 88 tests, including [avOnlyDistributionNeverFallsBackToMPV](../Tests/MediaCoreTests/NativePlaybackTests.swift). A separate ad hoc signed Mac test app used the archived MediaCore and the app’s sandbox entitlements to load two test channels and the current guide. AVFoundation reported both HLS playlists as playable. The relay served an HLS playlist from MPEG-TS over loopback. This test did not cover the full interface, playback quality, Apple signing, switching devices or App Review.

## Once an Apple team is available

1. Select the appropriate individual or organisation in the [Apple Developer Program](https://developer.apple.com/programs/enroll/) and review the agreements. Check availability of `cloud.kater.player` and “Kater” in the intended team. Create an explicit App ID and [one record for iOS, macOS and tvOS](https://developer.apple.com/help/app-store-connect/create-an-app-record/add-a-new-app/). The suggested SKU is `KATER-001`. If the identifier changes before first upload, update the script checks as well.
2. Assign the team to the app targets in **Signing & Capabilities**. Automatic signing is configured. Verify device installation and the required profiles. The local preview is unsigned. Archive again with the team for distribution.
3. Select a generic device destination or **Any Mac** for each scheme and run **Product → Archive**. Alternatively, the script can use existing signing profiles. Set `BUILD_NUMBER` to an unused positive number verified for this version and team. Version values come from [project.yml](../project.yml).

   ```sh
   python3 scripts/testflight.py --av-only --team "$APPLE_TEAM_ID" --build-number "$BUILD_NUMBER"
   ```

4. Recheck the new folder as described above. Review the team, signed capabilities, privacy report, build and source package. The optional command below requests a **local** App Store Connect export with `testFlightInternalTestingOnly` set to true. It requires the installed signing material. It leaves local logs and, on success, the three packages in `InternalOnly/`. It grants no provisioning permissions. If signing or export fails, keep the logs private and inspect the failing platform.

   ```sh
   python3 scripts/internal_beta.py --av-only "$ARCHIVE_DIR" --export
   ```

5. Stop before contacting Apple for validation or delivery. After separate approval, check the exact packages and use [TestFlight Internal Only](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers/) throughout. Check group membership and automatic distribution before any upload. Keep invitations manual. Internal-only builds are restricted to eligible App Store Connect users. A later external test or store release requires its own eligible build and approval.
6. Only after authorised delivery and processing, answer export questions, select the intended internal group and test installation on each device. Record the results against the [field procedure](FIELD-TEST.md). [TestFlight builds](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/) expire after 90 days. If a problem occurs, stop distribution and use a verified earlier build if available. A downgrade does not restore previous data.

## Prepare a demo for Apple

```sh
python3 scripts/review-media.py
python3 scripts/review-media.py --verify
```

The [generator](../scripts/review-media.py) creates two 150-second synthetic episodes with a test pattern and quiet audio, German and English SRT files and two finite HLS examples with M3U and XMLTV in `.local/testflight/review-media/`. FFmpeg runs on the development Mac. The generator copies no libraries into the app. Regenerate the guide shortly before review because it covers about 14 days. The local verifier checks the file list, MP4 and HLS codecs and duration, relative links, segment presence, resume subtitles and guide coverage. Check the actual content separately. The following hosting steps require approval for external review.

1. Add only the `Shows` subdirectory to a separate Jellyfin test library. Disable internet metadata for the test series. Create a restricted account with access only to these files. Verify that Jellyfin offers to resume the episode after pausing at 01:00.
2. Host only the contents of `TV` on a review-accessible HTTPS server. The relative links in `channels.m3u` point to the HLS playlists and `guide.xml`. The short programmes exercise the controls without continuous streaming. Check MIME types for M3U8 and TS.
3. For Xtream Codes, provide a separate authorised test account with the same samples. The script does not create an Xtream service. Keep the development server from `scripts/provider.py` on the local test network.
4. Check access from outside the local network. Enter credentials only in the private review section. Maintain access throughout review and rotate or disable the test accounts afterwards. Keep personal libraries and internal logs private.

## App Store Connect copy

External invitations require a feedback address, contact name, phone number, email, demo URLs and test credentials. The copy below covers the AVPlayer variant. Verify the [app privacy policy](https://player.kater.cloud/app-privacy.html), [support and matching source](https://player.kater.cloud/support.html) and contact details for the exact build. Supply the matching source with every invitation or release.

### Beta description

Kater plays your Jellyfin library and authorised live TV from M3U or Xtream sources on iPhone, iPad, Apple TV and Mac. Episodes can resume on another device. Playback controls include subtitle selection, and the guide lists favourite channels. Kater supplies no playable channels, subscriptions or login details. Only download originals when both the server settings and the rights holder allow copying. This beta uses Apple’s player. Some formats require Jellyfin to repackage or convert the media.

Kater uses Trakt but is not endorsed or certified by Trakt.

This product uses TMDB and the TMDB APIs but is not endorsed, certified, or otherwise approved by TMDB.

### What to test

Start an episode, change the audio or subtitles and pause after about a minute. Resume with the same Jellyfin account on a second device. Check the position, audio and subtitles. Switch live channels several times and return to the guide. Include the device, OS version, build, steps and result in feedback. Omit credentials, server addresses, playlist links and private media.

### Private review notes

Replace the bracketed fields before submitting. Provide the review username and password in the sign-in fields.

> Kater plays media from connected sources. It does not sell subscriptions or supply a channel catalogue. For review, choose Jellyfin, enter [Jellyfin HTTPS URL] and sign in with the review credentials. Open Kater Lab, play episode 1 and select an English or German subtitle. Pause at 01:00 and return to Home to resume.
>
> For the live TV interface, add [HTTPS URL ending in channels.m3u] as an M3U playlist. Open Live TV and switch between Kater Lab 1 and Kater Lab 2. The review feeds are short, synthetic HLS samples with a programme guide. To test Xtream Codes, use [review endpoint and separate test credentials]. All samples are provided for review.
