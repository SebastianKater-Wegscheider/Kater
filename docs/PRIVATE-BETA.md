# Private TestFlight preparation · 0.1.0 (40)

Historical AVPlayer checklist. For the current candidate use [Alpha 1](../ALPHA.md) and [hybrid TestFlight preparation](HYBRID-TESTFLIGHT.md).

18 December 2026 · Keep Git, all archives, sample servers and reports private. No Apple upload, public link, tester invitation or release is authorised by this checklist. **Distribution is on hold.**

## Before reusing this checklist

Completed items below refer to the earlier build. Repeat them for the exact revision you plan to sign. Check the [app privacy policy](https://player.kater.cloud/app-privacy.html), [support page](https://player.kater.cloud/support.html) and [build instructions](../BUILDING.md). Include the matching source and checksum with the invitation. Do not direct recipients of a newer build to a different source revision.

- [ ] Verify file and network-folder identification on each platform. Exercise the 180-day boundary, old undated entries and confirmed removal with Trakt transfers queued. Check for saved access in other profiles and devices.
- [ ] Recheck the device manifests, Top Shelf visibility on shared TVs and actual destinations. Differentiate voluntary reports from TestFlight diagnostics. Confirm the publisher, retention, privacy answers, encryption declaration and countries.
- [ ] Check the rights for the actual media, logos, programme data, external services and downloads. Test server flags separately from permission to copy. Use generated fixtures for review and keep credentials outside the repository.

## First test

Use the [AVPlayer project](../testflight.yml). Test Jellyfin with an authorised account, MP4 with H.264 and AAC, subtitles, resume and one user-supplied IPTV service at a time. Start with the generated M3U and XMLTV samples. Repeat with an approved Xtream server if available. The [full product](CANDIDATE.md) includes more sources. SMB and direct playback through mpv are absent here. OpenSubtitles has no live connection. Check [saved tracks after upgrading](GUIDE.md#online-subtitles) separately. Some titles require server remuxing or transcoding. Exclude the development and hybrid packages from the test.

## Before signing

For the hybrid candidate, first prepare a [private relinking workspace](LGPL-BUILD.md#rebuild-two-support-libraries-and-compare-playback). Keep the original and modified frameworks separate. Record the per-platform input inventory, source and recipe revisions, object maps and playback comparison. Repeat on independently signed devices before treating the replacement test as complete.

Before any contact, record each tester's request, notice version and withdrawal channel privately. Separate support, invitations, automatic Apple diagnostics and server logs. Confirm the local deletion schedule, test deletion with synthetic records and verify the actual hosting and mail recipients. Keep crash reports and account data out of public issues.

- [x] Record the [licence and attribution review](LICENSE-REVIEW-40.md) and [design scope](../design/CREDITS.md). Keep the editable boards and kit assets out of Git.
- [x] Build unsigned iOS, tvOS and macOS device archives with a shared version and revision from a clean checkout. Compare their packaged notices, privacy declarations, playback dependencies, executable hashes and debug symbols. Preserve a matching source archive for the selected build.
- [x] Prepare the [private demo](TESTFLIGHT.md#prepare-a-demo-for-apple) locally. The two 150-second episodes have English and German subtitles. Both finite HLS playlists have 38 segments. The guide contains 672 entries. Regenerate it before use. These samples cover the one-minute resume check. Use longer authorised material for the 18:42 handoff and a continuous feed for the endurance check.
- [ ] Verify the account holder’s team, agreements, app record, bundle identifier, signing access and unused build number. Store private identifiers and credentials outside Git. No current distribution identity was found in the local signing check.
- [ ] Keep [evidence of permitted service use and media rights](LICENSE-REVIEW-40.md#services-and-content) for the actual integrations, test accounts and downloads. Check registered API clients, attribution and permitted use for each service. Exclude an integration if its terms remain unclear. Reconfirm export answers for the actual app. Check that recipients can obtain the correct MPL source and notices through an approved private channel.

## Optional services

- Test the core playback path with the generated content. No external subtitle, tracking or metadata account is needed.
- If testing Trakt privately, verify the registered client and invited accounts against the [Development limit](https://developer.trakt.tv/docs/create-an-app). A TestFlight invitation does not enrol a person in Trakt. To prepare for Production, keep the app description, privacy link, app link, [credit](TESTFLIGHT.md), expected user count and use of other services ready. Request access for user sign-in when needed. Never ship a client secret.
- Confirm the intended TMDB use and attribution before enabling lookups. Keep OpenSubtitles online access disabled. [Service notes](LICENSE-REVIEW-40.md#services-and-content) cover the other providers and content permissions.

## Before any delivery

1. **I4 · Reproduce.** Use a clean checkout of the selected commit. Follow the [signed build steps](TESTFLIGHT.md#once-an-apple-team-is-available) and verify all three packages. Archive logs, reports, source, dSYMs and signatures privately. Exercise the local internal-only export before a separately authorised validation. A green unsigned build alone does not pass this step.
2. **I2 · Install and update.** Test an empty profile on each signed platform. Where a previous installation exists, also keep a separate populated test profile and install over it. Verify remembered and temporary accounts, aliases, pins, recent channels, progress, language, tracks, downloaded copies and permission denial. Check that a clean Mac sandbox stays independent of the development app. Repeat on the first TestFlight update when one exists.
3. **A3 · Watch.** Follow the [field test](FIELD-TEST.md) on iPhone, Apple TV, Mac and two iPad sizes. Use five warm starts, an acknowledged pause at 18:42 in each direction and ten channel changes. Record the worst result. Check audio sync for 30 minutes, subtitles, focus, interruption recovery, layout and accessibility. Confirm that More on a title leaves the description, episodes and cast uninterrupted and portrait controls stay clear of the picture.
4. **I3 · Verify privacy.** Compare Xcode’s combined privacy report with the [disclosure](PRIVACY.md). On a controlled test network, record destinations and request categories at launch, on sign-in, during playback, after opt-in and after unlinking. Check local network denial, background playback and a server outage. Exclude tokens, titles and endpoint details from shared notes. Check for unexpected provider traffic. Repeat on signed physical devices.
5. **I4 · Recover.** Keep the previous verified build and a separate test account. Interrupt a migration on a disposable copy. Relaunch and verify pending updates are applied once. Check restart, sign-out and reconnection without exposing personal data. Stop a faulty rollout. Preserve the affected data for private diagnosis with consent. Reinstall an earlier compatible build only after checking storage compatibility. Server history can be resynchronised. Local preferences and downloads may need to be recreated. Never promise that a downgrade restores data.
6. **A5 and I5 · Observe.** Only after explicit delivery approval, verify internal group membership and use [internal-only testing](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers/). Have a second authorised person follow the [short test](TESTFLIGHT.md#what-to-test) without coaching. Capture their first wrong turn and sanitised report. Repeat after any correction. Public launch, external invitations and App Review are separate decisions.

## Engineering evidence

- The [clean build of `7379c51`](https://github.com/SebastianKater-Wegscheider/Kater/actions/runs/50330977351) includes the final TV reading changes. A second clean local checkout produced unsigned build 40 for all three platforms. Executables, dSYMs, source and report matched. XcodeGen regenerated the AVPlayer project from the source archive alone. The export request correctly rejected the unsigned set. Keep this archive set private. A change to the standalone measurement tool has no effect on the installed player.
- On the Mac, the [account-free demo](../CONTRIBUTING.md#play-two-demo-channels-locally) served just the generated TV directory over loopback. MediaCore resolved two relative playlist URLs and the guide. Both channels had 49 entries in the selected programme window and yielded a decoded AVPlayer frame.

- [Clean checkout of `597ba86`](https://github.com/SebastianKater-Wegscheider/Kater/actions/runs/50322491498) passed the private repository, Swift and archive jobs. The three unsigned archives matched their debug symbols, report and source. CI uploads no build artifact. Generate and retain a fresh local set for the selected signing revision.
- The storage and report run passed 17 tests. It included fresh installation, build 31 and 35 legacy data, interrupted migration at four points, an unreadable copy, restarting a partial configuration import, temporary sources and report filtering. Tests used isolated random services and synthetic data.
- The [offline credit walkthrough](../design/CREDITS.md) records prototype, simulator and outstanding hardware checks. The [playback observations](FIELD-TEST.md#build-40-engineering-observations) record the local Mac run separately from device acceptance.

To repeat the targeted recovery check on macOS, use full Xcode and run the following in a clean checkout.

```sh
PLAYER_STORAGE_FIXTURES=1 scripts/test.sh --filter 'freshInstallAndBuild35FileUpgrade|restoreBuild31Storage|temporaryConnectionLeavesNoStorage|migrationResumes|unreadableMigrationCopyRecovers|scopedConnectionsSurviveRestart|ConfigurationTests|reportContainsOnlySelectedMetadata|playbackReportsOnlyDescribeTheChosen'
```
