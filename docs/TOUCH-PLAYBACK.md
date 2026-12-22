# Checking iPod touch playback inputs

Work for [#31](https://github.com/SebastianKater-Wegscheider/Kater/issues/31) depends on the compact development app in [#30](https://github.com/SebastianKater-Wegscheider/Kater/issues/30). Use Xcode 27.2 and XcodeGen. These commands produce an unsigned development app. They do not update a distribution target or the native release lock.

## Build the SMB variant

Use a fresh destination below the ignored local directory. When testing the two changes separately, pass the path of the checkout that contains the compact app with `--source`. The staging script uses the same pinned client, manifest extraction, notices and source archives as the hybrid build. It embeds the dynamic C library directly. Its source package is recorded beside the project.

```sh
python3 scripts/touch_smb.py .local/touch-smb --source ../kater-ipod-30
xcodebuild -project .local/touch-smb/Inputs/KaterTouch.xcodeproj \
  -scheme KaterTouch -destination generic/platform=iOS \
  -derivedDataPath .local/touch-smb/dd CODE_SIGNING_ALLOWED=NO build
app=.local/touch-smb/dd/Build/Products/Debug-iphoneos/KaterTouch.app
python3 scripts/check-touch-binaries.py --mode smb "$app"
```

The check inspects the phone device family, declared capabilities, minimum OS, arm64 load commands and embedded dependencies. Use `--mode av` for the base project. Omit the mode to require both Libmpv and libsmb2. A pass cannot establish whether a decoder, server or audio route works on the device.

## Hybrid playback remains open

Inspect a candidate's device archives before linking.

```sh
python3 scripts/check-touch-binaries.py --static "$KIT/LinkKit/ios/arm64"
```

The initial source-built kit contained 28 arm64 static libraries. All but Libdovi contained objects targeting iOS 16. The build 44 device binary required iOS 26, Libmpv required iOS 16 and libsmb2 required iOS 15. The existing MPVUI Swift package also declares iOS 18. Do not edit binaries to change their declared minimums.

Rebuild the affected native sources for iOS 15, adapt the Swift bindings and rendering surface, and repeat the [replacement and playback checks](NATIVE-FROM-SOURCE.md) before enabling the hybrid target. Keep the existing modern inputs and their verification intact. The static scan covers the files supplied to it. Only the complete source and link inventory can establish completeness.

## Evidence still needed

The unsigned arm64 build with the pinned SMB client passed the device and link checks. Repeat with a replacement library and verify read-only browsing, interruption, reconnection and playback on a seventh-generation iPod. Verify MKV playback, subtitles, track changes, seeking, live channels, memory pressure and thermal behaviour on that device. Keep this review open until the native and device evidence is available.
