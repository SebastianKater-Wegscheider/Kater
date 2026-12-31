# One mobile app with two interfaces

[Issue 91](https://github.com/SebastianKater-Wegscheider/Kater/issues/91) · [Design review](../design/OLDER-SYSTEMS.md)

This is an experimental development build. It uses the regular mobile identifier and resources so a disposable simulator can exercise an upgrade in place. Device signing is disabled. Keep personal installations on [Kater Test](KATER-TEST.md). The store build, normal projects, version numbers and distribution checks are unchanged.

The iOS 15 launcher loads exactly one of two frameworks from its own app bundle. iOS and iPadOS 15 through 18 use the [compact interface](../design/IPOD-TOUCH.md). On 26 or later the same app opens the current interface. Both use the same container and Keychain service. The launcher never imports either framework at link time. A runtime selection inside a single SwiftUI view would be too late for newer dependencies and would leave conflicting compile-time definitions.

The compact module uses the Swift file list from `ipod.yml` and the existing iOS 15 compatibility code. Separate core module names keep the older clocks, observation and transfer code out of the modern path. The current module keeps its own download lifecycle. The compact interface has a single navigation stack even on iPad. Background transfers, cloud sync, dashboard features and app shortcuts need separate verification. The modules increase package size.

## Build from a clean checkout

Use Xcode 27.2 and XcodeGen. Each generation copies a snapshot into a new private directory. Use a fresh destination after edits. The default configuration uses AVPlayer and needs no external libraries.

```sh
out="$PWD/.local/mobile-av"
python3 scripts/mobile.py "$out"
xcodebuild -project "$out/KaterMobile.xcodeproj" -scheme KaterMobile \
  -configuration Release -destination generic/platform=iOS \
  -derivedDataPath "$out/dd" -archivePath "$out/Mobile.xcarchive" \
  CODE_SIGNING_ALLOWED=NO archive
python3 scripts/check-touch-binaries.py --mobile --mode av \
  "$out/Mobile.xcarchive/Products/Applications/Kater.app"
```

For a private device-only hybrid archive, first complete the [iOS 15 native player build](TOUCH-PLAYBACK.md#build-the-private-device-project). Choose a different output directory and pass `--touch-inputs "$OUT/device/Inputs"` to the generator. Use the same archive command and check with `--mode hybrid`. The two modules share the iOS 15 Libmpv and SMB frameworks. Reuse only trusted local inputs built with the pinned recipes. The normal player package requires iOS 18 and cannot supply the compact interface on iOS 15.

The checker verifies both device families, the deployment metadata of the launcher, both interfaces and the native components, and their load commands. It rejects a launcher that directly links either interface. Keep the existing distribution checks intact. Embedded runtime validation, Swift package privacy manifests, source and relinking evidence, signing, actual old hardware and an OS upgrade with a saved library remain release gates.

## Run on a disposable simulator

Use the AVPlayer project. Set `SIM` to an empty iPhone or iPad simulator running 26 or later. Run the setup checks before adding a source.

```sh
xcodebuild -project "$out/KaterMobile.xcodeproj" -scheme KaterMobile \
  -configuration Debug -destination "id=$SIM" -parallel-testing-enabled NO \
  -only-testing:MobileUITests/MobileCompatibilityTests/testCompactSetupAndModernReturn test
```

Only simulator Debug builds accept `--compact-interface`. This exercises the real older interface on a current runtime. It cannot validate the older OS loader, graphics or performance.

For the optional playback and persistence test, serve a synthetic, silent HLS video over loopback. Run in a new directory with FFmpeg available. Stop the server after testing.

```sh
ffmpeg -v error -f lavfi -i testsrc2=s=320x180:r=15 -t 90 -an \
  -c:v libx264 -preset ultrafast -g 30 -pix_fmt yuv420p \
  -f hls -hls_time 2 -hls_list_size 0 test.m3u8
printf '%s\n' '#EXTM3U' '#EXTINF:-1 group-title="Trial",Harbour' \
  'http://127.0.0.1:19891/test.m3u8' > sample.m3u
python3 -m http.server 19891 --bind 127.0.0.1
```

In the original shell, use a fresh simulator without saved sources.

```sh
TEST_RUNNER_KATER_MOBILE_FIXTURE=1 xcodebuild \
  -project "$out/KaterMobile.xcodeproj" -scheme KaterMobile \
  -configuration Debug -destination "id=$SIM" -parallel-testing-enabled NO \
  -only-testing:MobileUITests/MobileCompatibilityTests/testLibraryHandoff test
```

The test imports one playlist, opens the channel, pauses and resumes, closes the player and checks the same saved channel in the current interface and again in compact mode. Discard the simulator afterward.
