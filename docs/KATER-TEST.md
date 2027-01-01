# Kater Test on personal devices

Keep **Kater** for App Store updates. Choose **Kater Test** in the launcher by its orange icon and three dots. The local build includes AVPlayer, mpv and SMB.

The [development minimums](OLDER-MOBILE.md#mac-and-apple-tv) are macOS 15 and tvOS 18, including Top Shelf. The ordinary iPhone and iPad build stays on 26. The separate unsigned compatibility launcher exercises the compact interface on iOS 15 through 18.

## Build and update

From the checkout containing the source to test, run one command per device.

```sh
python3 scripts/kater_test.py iphone --install
python3 scripts/kater_test.py ipad --install
python3 scripts/kater_test.py tv --install
python3 scripts/kater_test.py mac --install
```

Omit `--install` for a disposable build and verification. The default version and build come from the project. Set both `--version` and `--build` for a local candidate with different numbers. Each run uses the current files, including uncommitted changes. Quit Kater Test on Mac before updating. Keep a paired device unlocked and connected. If several match, use `--device` with the identifier from `xcrun devicectl list devices`.

The command stages a private XcodeGen project, checks development signing, identifiers, display name, frameworks, version, URL scheme and entitlements, then updates and opens only the test app. The Mac destination is `~/Applications/Kater Test.app`. If launch fails, check the installed version before retrying. Never uninstall to recover from an update error.

## One-time setup

Use Xcode, XcodeGen and an Apple Development identity with access to the project’s development profiles. Create `.local/kater-test.json` in the checkout. To limit online DroppedNeedle playback in this local build, optionally add `"droppedNeedleMaxKbps": 256` to the JSON object. Supported MP3 rates are 64, 80, 96, 112, 128, 160, 192, 224, 256 and 320 kbps. Omit the key and rebuild to use [server quality](MUSIC-PROVIDERS.md#online-playback). The option applies to all DroppedNeedle accounts in that build. Keep the team and paths private. For example, replace these placeholders with your team and the directory containing the reviewed [hybrid inputs](LGPL-BUILD.md).

```json
{
  "team": "YOURTEAMID",
  "inputs": ".local/testflight/REVIEWED_BUILD/Inputs"
}
```

The build copies only `MPVUI`, `SwiftSMB` and `PlayerNotices.txt` from that directory. Keep it available and refresh it when native dependencies change. The app code, entitlements and project files come from the current checkout. No upload or archive is performed.

Use the separate development ID `cloud.kater.player.test`. Only for an existing iPhone or iPad **Kater Test** installed with the old mobile test runner ID, add `"legacyMobile": true` to the JSON to keep its identity. The UI test runner now uses a different identifier. The TV extension adds `.topshelf` and shares only `group.cloud.kater.player.test.topshelf` with the test app. Link these identifiers in Xcode Signing & Capabilities. Enable the project’s iCloud container for the test app with the Development environment. No production schema deployment is required.

## Boundaries

- Kater Test registers `kater-test://`. The regular app keeps `kater://`. Local libraries and Keychain entries stay separate. Optional [iCloud sync](../design/ICLOUD-SYNC.md) uses the development database. The same account on a media server can still share watch history across apps.
- Leave existing regular copies in place. A locally signed copy does not become an App Store install by running this command. Use the store where Kater is available.
- Use this command for hardware. The ordinary Xcode project uses release identifiers. Regenerate it after setup to enable the personal checkout guard. Old projects, other worktrees and scripts outside the checkout can still target those identifiers. Use simulators for regular Xcode runs.
- See the [launcher comparison](../design/KATER-TEST.md) for the visual checks. This workflow covers the main iOS, tvOS and macOS targets. The separate iOS 15 compatibility project retains its own development ID.
