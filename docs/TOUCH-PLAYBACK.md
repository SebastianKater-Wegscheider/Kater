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

## Build an isolated hybrid candidate

Use the [source build prerequisites](NATIVE-FROM-SOURCE.md). Keep this private. This development port has no distribution lock, approved source companion, tester build or store configuration. Use the same reviewed MPVUI commit, the existing LGPL patch and an initialized baseline store with the cached Apple inputs and bootstrap tools. The scripts copy those inputs into a new directory. They never run a command to publish, upload or sign.

Set BASELINE to the pinned MPVUI checkout, REF to the current PlayerSources/Reference directory and APP to a checkout containing the [compact project](https://github.com/SebastianKater-Wegscheider/Kater/pull/37). Use a new short path for OUT. Put the matching build tools on PATH and set KATER_HOST_TOOLS to the NASM and shaderc binary directories separated by a colon when using local bottles.

### Prepare the iOS Rust input

If you already have the original verified source build, set DOVI to that directory. Otherwise use the following commands in Bash or Zsh with Xcode 27.2. The Rust compiler embeds dependency source paths in diagnostic messages. Remap the private output directory to a stable prefix for this build only. Cargo's encoded flags take precedence over RUSTFLAGS, so retain the recipe's panic setting explicitly.

```sh
DOVI="$(pwd -P)/.local/touch-dovi"
python3 scripts/native_rust.py "$DOVI" "$REF" --install --cbindgen "$(command -v cbindgen)"
CARGO_ENCODED_RUSTFLAGS="$(printf '%s\037%s' '-Cpanic=abort' "--remap-path-prefix=$DOVI=/kater/touch")" \
  python3 scripts/native_build.py "$DOVI" "$REF" libdovi --key ios/arm64 --jobs 2
python3 scripts/native_rust.py "$DOVI" "$REF" --evidence
python3 scripts/check-touch-binaries.py --static "$DOVI/replace/ios/arm64"
```

Keep the build record, cached crates, evidence and generated header together. The development check accepts the original archive or the separately pinned remapped archive. For the latter it also checks the source, compiler, recipe and crate records. A different digest stops staging. The release build and its source lock are unchanged.

### Build the private device project

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
OUT="$PWD/.local/touch15"
python3 scripts/touch_native.py media "$OUT/media" "$REF"
python3 scripts/touch_native.py tls "$OUT/tls" "$REF"
python3 scripts/touch_native.py render "$OUT/render" "$REF"
python3 scripts/touch_hybrid.py "$OUT/port" prepare "$BASELINE"
python3 scripts/touch_hybrid.py "$OUT/port" build "$OUT/media" "$OUT/tls" "$OUT/render" "$DOVI" "$REF"
python3 scripts/touch_player.py "$OUT/port" "$OUT/device" --source "$APP"
xcodebuild -project "$OUT/device/Inputs/KaterTouch.xcodeproj" -scheme KaterTouch \
  -configuration Debug -destination generic/platform=iOS -derivedDataPath "$OUT/device/dd" \
  -jobs 2 CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO \
  SWIFT_COMPILATION_MODE=wholemodule SWIFT_EMIT_LOC_STRINGS=YES build
python3 scripts/check-touch-binaries.py "$OUT/device/dd/Build/Products/Debug-iphoneos/KaterTouch.app"
python3 scripts/check-touch-binaries.py --static "$OUT/device/Evidence/Libraries"
(cd "$APP" && python3 scripts/check-localizations.py \
  "$OUT/device/dd/Build/Intermediates.noindex/KaterTouch.build/Debug-iphoneos/KaterTouch.build")
```

The build 44 Libmpv required iOS 16, and the original MPVUI Swift package declared iOS 18. The first static scan found 27 of 28 archives with an iOS 16 minimum. Rebuilding these from pinned sources retains the original deployment records. Only the pinned, source-built Libdovi already supported iOS 10. Run the static check on each replacement set. The staged builder first validates the original SDK headers and reference libraries at their original target. The iOS 15 compile and link use the locally built libraries. Every replacement must pass the new target check. The development package has no remote binary fallback.

The package patches apply to disposable staging copies. MPVCore uses monotonic deadlines and a nanosecond duration. The iOS 15 surface observes rendering state through Combine and uses SDR headroom on older systems. Kater draws its own captions. The optional SwiftUI subtitle layout and the custom Picture in Picture overlay renderer need newer system APIs. Frame timing metrics are unavailable before iOS 17.4. The live session retains player drift measurements. Test channel changes, synchronization, subtitle updates, external routes and background playback on the actual device.

## Evidence and limits

The source builds, native import and link checks, configuration and codec checks, and digest comparison of the 28 actual link inputs passed. All 4,479 object files passed the arm64 iOS minimum scan. Both Debug and optimized Release configurations of the unsigned hybrid device build embed and link Libmpv and libsmb2. The executable and both frameworks report iOS 15.0. App localization checks covered 1,100 catalog entries and 159 compiler keys. The separate AVPlayer and AVPlayer with SMB variants also passed their checks.

MoltenVK emits availability warnings for later Metal APIs. The final framework has weak imports including the Metal residency descriptor. The load commands alone cannot establish that every runtime path on the A10 is guarded. Verify rendering, HDR to SDR conversion, seek, track changes, captions, MKV, SMB browsing, reconnection, memory pressure and thermal behaviour on a seventh-generation iPod. Repeat source replacement and playback comparisons before considering distribution. The offline failure controls in `scripts/test_touch.py` cover target isolation after a failed build, recipe mismatches, missing objects, simulator slices and excessive deployment minimums. The simulator tests described in the compact design review exercise AVPlayer only. Keep both reviews open.
