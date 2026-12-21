# Building Kater with local mpv and FFmpeg

The `--lgpl` profile builds Kater for iPhone, iPad, Apple TV and Mac with AVPlayer and mpv. This is a **local TestFlight candidate**. Distribution requires the evidence listed below. The script uploads nothing. The default uses the same hybrid profile. Select the [AVPlayer-only comparison build](TESTFLIGHT.md) explicitly with `--av-only`.

## Build on Mac

Prepare the [source build and release lock](NATIVE-FROM-SOURCE.md) after building the MPVUI baseline and before running the archive command. See the [release checks](HYBRID-TESTFLIGHT.md).

The verified toolchain consists of Xcode 27.2 (27B52) with device SDKs, Swift 6.4.2, XcodeGen 2.49, Python 3, Git, NASM 3.02 and shaderc 2026.5 with `glslc`. The first run downloads pinned public sources, tools and libraries. Allow disk space for native intermediate files and three release archives. No Apple sign-in is required.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
python3 scripts/lgpl.py
python3 scripts/lgpl.py --check --test
# First prepare and review the source-built support libraries as described below.
python3 scripts/testflight.py --lgpl
```

- The [builder](../scripts/lgpl.py) uses `.local/lgpl/MPVUI-symbols` and leaves the development project’s SwiftPM cache untouched. It checks the working tree against the pinned commit plus the [Kater patch](../scripts/lgpl/mpvui.patch) and stops on unexpected changes. Before changing the patch, back up and rename the existing checkout. Tool versions must match the pinned list.
- Homebrew supplies NASM and shaderc. The bottles can also be extracted locally. If Homebrew offers newer versions, obtain the matching older tools or verify and pin the new versions.
- `--check` verifies the latest native build without recompiling. `--test` needs a graphical Mac session and the FFmpeg CLI with libx264, dca and truehd. It generates and plays a local H.264 MKV containing DTS, TrueHD and SRT. The fixture tools stay outside the app.
- With `--lgpl`, the [archive script](../scripts/testflight.py) generates a [separate project](../testflight-lgpl.yml) under `.local/testflight/<UTC-timestamp>/Inputs/`. Each app uses only the local MPVUI package there. The root `Package.swift` still references the GPL development package. A missing local framework never triggers a fallback download.
- To recheck the archives, run `python3 scripts/testflight.py --lgpl --verify "$ARCHIVE_DIR"` with the matching inputs present. The device profiles exclude simulators. The macOS build includes arm64 and x86_64.

### Optional local Homebrew tool installation on Apple silicon

```sh
mkdir -p .local/lgpl/tools
for tool in nasm shaderc; do
  brew fetch --force-bottle "$tool" &&
    tar -xf "$(brew --cache --force-bottle "$tool")" -C .local/lgpl/tools
done
```

## Local playback

Kater advertises the available [mpv profiles](../Sources/MediaCore/NativeFormats.swift) to Jellyfin. When original playback is allowed, AVPlayer takes priority for compatible Apple formats. For example, mpv can decode Matroska files with HEVC, DTS or TrueHD and embedded subtitles locally.

The default `never` policy permits repackaging without re-encoding. For a strict test, select `directOnly` and disable the AVPlayer-only override. Check for `DirectPlay` in Kater and the Jellyfin dashboard. `DirectStream` can involve repackaging. Transcoding adds server work. Server permissions, bandwidth and device performance still limit playback. Local decoding alone establishes nothing about HDMI bitstream output, Atmos or Dolby Vision on a particular device.

## Verification

1. [MPVUI 0.11.0](https://github.com/LePips/MPVUI/tree/07a68c789fc33c33f1a1d8e8d090467594b7e859) retains Apple output through AVFoundation. The Swift interface uses MIT. Additional terms apply to the native recipe and [AVFoundation changes](https://github.com/LePips/MPVUI/blob/0.11.0/Build/Patches/AVFOUNDATION_CREDITS.md).
2. [mpv 0.41.0](https://github.com/mpv-player/mpv/blob/41f6a645068483470267271e1d09966ca3b9f413/Copyright) builds with `-Dgpl=false`. Verification requires `HAVE_GPL 0`, Apple output and VideoToolbox. It checks the object list for known GPL files. The flag alone grants no licence.
3. [FFmpeg 9.0.2](https://github.com/FFmpeg/FFmpeg/blob/946fcce07b6dcd0331c8cc609192aeff5e1924f8/configure) uses `--disable-gpl --disable-nonfree --enable-version3`. The build omits Samba, the SMB protocol and the `delogo` filter. `config.h` must report LGPLv3 or later. Component checks cover all advertised audio and video decoders plus PGS, ASS, SRT, Matroska, MOV, MPEG-TS and HTTPS.
4. The linker combines static inputs into a dynamic `Libmpv.framework`. FFmpeg’s licence and configuration functions remain internal. Verification checks their strings and the mpv options for each architecture in the final framework. The archive checks also cover dynamic linking, Mach-O UUIDs, the privacy manifest and bundled licences. The app displays these under **Privacy in Kater → Open-source licenses**.

## Sources and framework replacement

The archive directory contains frozen app inputs in `Inputs/`, the local package in `Inputs/MPVUI/` and checksums, object lists and configurations in `Inputs/NativeEvidence/`. The `PlayerSources/` directory holds Git archives of both upstream revisions, the original MPVUI recipe with Apple patches, the Kater changes and checksums. On the first build the [collector](../scripts/native_credits.py) downloads the [pinned references](../scripts/lgpl/sources.json) over HTTPS into an ignored cache. It stores commit-pinned vendor recipe archives in `PlayerSources/Recipes`, copies verified upstream archives to `PlayerSources/Reference` and adds named licence and copyright texts to the offline player notices. Allow space for both copies. Keep `KaterSource.tar.gz` and its JSON record alongside them. See the [build 40 review](LICENSE-REVIEW-40.md#hybrid-evidence) before using any of these materials.

The upstream Swift package generator points to a GPL download. Use only the local `Inputs/MPVUI/Package.swift` manifest for the app. Include the app source alongside the archives when preparing distribution. Check all files for private information and redistribution rights before publication.

### Replacing the framework in a private working copy

1. Run `cd PlayerSources && shasum -a 256 -c SHA256SUMS`. The archives contain the original revisions. Extract the archive with `tar -xzf MPVUI.tar.gz` and apply the [pinned recipe](../scripts/lgpl/mpvui.patch) with `(cd MPVUI && git apply --no-index ../lgpl/mpvui.patch)`. The order of Apple patches comes from `Build/Inputs.lock.json`. Compare the archived mpv and FFmpeg sources with the commits fetched by the builder.
2. Place any additional patch under `Build/Patches/` and append its SHA-256 and platform `apple` to the appropriate patch list. In the MPVUI directory, run `Build/mpvbuild doctor --bootstrap` and `Build/mpvbuild build --slices macos,ios,tvos`. The recipe must be able to locate the pinned tools. Specify extra directories through `KATER_HOST_TOOLS`.
3. In a copy of `Inputs/`, replace `MPVUI/Libmpv.xcframework` with the contents of `.build/mpvbuild/candidates/latest/Libmpv.xcframework.zip`. Keep the local package reference. Regenerate the project there with `xcodegen generate --spec testflight-lgpl.yml`. Build the appropriate scheme with an independent bundle identifier and signing identity. The official archive verifier is expected to reject modified frameworks.

Local replacement proves only part of the process. [LGPLv3 section 4(d)(0)](https://spdx.org/licenses/LGPL-3.0-only.html) provides a path using the appropriate library sources and relinkable application code. The planned distribution would include the complete buildable app. A dynamic framework inside a signed bundle does not automatically satisfy section 4(d)(1). Installation information under section 4(e) and [GPLv3 section 6](https://spdx.org/licenses/GPL-3.0-only.html) depends on the distribution method. Keep signing keys and certificates private.

## Rebuild two support libraries and compare playback

This private workflow keeps the existing Apple output, mpv, FFmpeg and device profiles. Use the local candidate above, Python 3.12 or later, CMake, Make, Xcode and XcodeGen. The comparison needs host FFmpeg with libx264, libx265 with 10-bit input, libsvtav1, libvpx, dca and truehd. Those encoders only create synthetic test files. The app does not load them.

Run from the Kater source root. The first step prints a new directory. Assign its absolute path to `WORK`. The remaining native steps operate on local files.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
python3 scripts/testflight.py --lgpl --prepare-only
# Set WORK to the printed directory before continuing.
: "${WORK:?Set WORK to your private hybrid workspace}"
(cd "$WORK/PlayerSources" && shasum -a 256 -c SHA256SUMS)
python3 scripts/rebuild_support.py "$WORK/Support" --references "$WORK/PlayerSources/Reference"
python3 scripts/relink.py "$WORK/Inputs" "$WORK/LinkKit" --support "$WORK/Support" --out "$WORK/Modified"
python3 scripts/compare_playback.py "$WORK/Inputs" "$WORK/Modified" "$WORK/quality.json"
python3 scripts/check-smb-replacement.py "$WORK/Inputs"
```

The workspace includes a generated Xcode project with local MPVUI and SwiftSMB. Treat `LinkKit` as private build material. It contains third-party static libraries. Check redistribution rights and provide the complete corresponding sources separately.

- `Inputs/NativeEvidence/LinkInputs.json` records ordered library digests and maps 19 support entries to 58 source archives. mpv and FFmpeg use separate Git archives. A matching vendor archive identifies bytes. It does not identify every upstream source change.
- `Support` holds new builds of uavs3d from commit `0e20d2c291853f196c68922a264bcd8471d75b68` for all four targets and LuaJIT from `2460b3ff93a1c955de3d62cfc825de7d68dc272e` for both Mac CPUs. The uavs3d build keeps 10-bit support and replaces its Git-dependent version generator in a temporary directory. Each build records its compiler environment and source hash. The other vendor libraries still need source confirmation.
- `Modified/relink.json` records each changed input. The linker keeps the exported API, dead stripping and library order. See `Modified/Evidence/<platform>/<arch>/link.map` for objects selected. Keep maps with local paths private. Modified copies carry a private fingerprint and fail the release verifier.
- To test another library, place the substitute archive at `Overrides/<platform>/<arch>/<target>.a`, using the exact case in the inventory, e.g. `Overrides/macos/arm64/avcodec.a`. Rerun the link command with `--replace "$WORK/Overrides"` and a fresh output directory. Omit `--support` when overriding one of the two rebuilt libraries. For Mac-only experiments use `--platform macos` on both build and relink commands. Other platforms keep the original binaries.
- The comparison signs two local Mac test executables ad hoc and runs the same files through each framework. It requires 24 distinct frames per video, nonempty distinct audio streams and identical output hashes. It covers software rendering at 320 by 180 and stereo PCM. It does not establish hardware decoding, original 10-bit output precision, HDR, passthrough, AVS3 decoding or performance. The source-built dependencies remain experimental until reviewed and promoted in the main recipe.

### Compare UHD and multichannel output on Mac

On a Mac with HEVC Main 10 hardware decoding, use a separate report for the longer check.

```sh
python3 scripts/compare_playback.py "$WORK/Inputs" "$WORK/Modified" "$WORK/extended.json" --extended
```

In addition to the basic cases this generates a 3840 × 2160 HEVC Main 10 clip and six independent tones in a TrueHD 5.1 track. The probe observes mpv's active decoder, requires VideoToolbox copy mode and compares 24 ordered frame hashes at the input dimensions. It verifies sample counts, rejects silent or duplicate channels and compares the six 48 kHz PCM channels individually. The video clock runs at one eighth speed to allow CPU readback and hashing. Output uses 8-bit BGR colour. Test normal playback speed, HDR, audio passthrough and HDMI output separately on the intended hardware.

### Check seek latency in the application

Use the same application revision and device for both builds. Label the original A and the replacement B. Run the same selections in A–B and B–A order. Start with local files, then use an authorized Direct Play source. Keep volume, chosen tracks, display, decoder, playback speed and cache policy fixed. A server rejection, changed decoder, wrong destination or missing frame needs investigation even if the remaining samples look fast.

For a reproducible local stress case, use a 10-second 3840 × 2160 HEVC Main 10 MKV with AAC, 24 frames per second and keyframes every 60 frames. Open paused at 1.2 seconds, play for roughly one second and pause. Seek precisely to 7.4, 1.9, 6.6, 2.2, 8.3, 1.3, 5.1, 2.7, 7.8, 3.8, 6.1 and 1.5 seconds in order. Resume for about a quarter second and pause between seeks. Retain the slow backward seeks in the results.

Use a monotonic clock. Record the first video sample at the destination accepted by the renderer, the completion of the player's seek and the subsequent progress check separately. Verify media timestamps and exclude subtitle overlays. On platforms using host-time presentation, translate timestamps to the media timeline before comparing them. Enqueue time alone cannot establish when a panel showed an image. Report the paired differences for each source and direction, the median, the 95th percentile and the worst case. Repeat unexpected slowdowns and check accuracy, audio sync and dropped frames before changing playback settings. Keep personal library details and device records private.

### Verify the separate SMB client

The last command builds the frozen C client in a temporary directory on a Mac. It compiles a small consumer once, then adds a test symbol to the library source, rebuilds and replaces only the dynamic library. The unchanged ad hoc signed consumer must create and destroy an SMB context both times and see the new symbol only on its second run. No server, credentials or changes to the app are involved. A successful run only covers local substitution. Test actual file access, release signing and installation separately.

### Install a private build

Make a separate working copy of `Inputs`. Move the working copy's `MPVUI` outside that copy, copy `Modified/MPVUI` in its place and regenerate with `xcodegen generate --spec testflight-lgpl.yml`. Open the new project, select your own signing team and unique app and extension identifiers. Use your own matching app group and entitlements. Build and run KaterMobile, KaterTV and KaterMac on their respective devices. Never supply the project's signing identities. Check the linked framework in the app, play a local sample, seek, change audio and subtitles, and repeat with a changed library. Keep an independent tester's build and installation log per target.

## Before TestFlight distribution

- **Complete third-party records.** The comparison recipe links prebuilt archives from 19 entries. The release replaces all 19 with locally compiled inputs. The source pack now includes 58 source downloads and 13 [pinned vendor recipes](../scripts/lgpl/recipes.json). The additional files include the six libplacebo submodules and its separate SPIRV-Cross build dependency. The collector checks all 115 selected notice files against the reference downloads. Verify the exact correspondence, changes, toolchains and complete transitive dependency graph for each supporting library. The app already includes MPVUI’s MIT licence and notices from both main projects. Complete the [FFmpeg checklist](https://ffmpeg.org/legal.html) and [licence review](PLAYER-LICENSES.md).
- **Verify provenance.** The original reference archives come from 13 build repositories. For example, [libuavs3d-build](https://github.com/mpvkit/libuavs3d-build/blob/1.2.1-fix/Sources/BuildScripts/XCFrameworkBuild/main.swift) fetches the latest revision and [libluajit-build](https://github.com/mpvkit/libluajit-build/blob/2.1.0-fix/Sources/BuildScripts/XCFrameworkBuild/main.swift) refers to branch v2.1. Binary hashes verify the downloaded bytes. Document source revisions separately or build from pinned sources. Keep the AVS3 decoder in the hybrid candidate.
- **Provide source access.** Link a working, version-specific download and build instructions before first distribution. Test relinking, debugging with a modified library, signing and installation independently. Obtain qualified review of Apple’s agreements and licensing obligations for the intended distribution method. [Kater’s MPL 2.0](KATER-LICENSE.md) applies to its original source.
- **Check distribution requirements.** Review [export and encryption](https://developer.apple.com/help/app-store-connect/manage-app-information/overview-of-export-compliance/) declarations for GnuTLS, OpenSSL and the components actually included. The hybrid project removes the AVPlayer profile’s declaration. Check the app privacy report, all package manifests, codec and patent rights, and Apple validation.
- **Test on hardware.** On iPhone, iPad, Apple TV and Mac, test original files from real servers with valid HTTPS. Check startup time, tracks, PGS, HDR, seeking, AirPlay, Picture in Picture and live TV. A compiled device target does not establish playback.

## Local results on 21 December 2026

The unsigned 0.1.0 (43) rehearsal used native build `9aa3f619360255404b4964aac475003496d93b1a543f6e87c48fb9420dd64069`. All three archives passed inspection. Each Libmpv dSYM matched its embedded executable, including both Mac architectures. The line tables resolved `mpv_create` to `client.c` and `avcodec_license` to `version.c`. The iOS check rejected both missing symbols and the tvOS bundle. Earlier archives retain their original identities.

The [relinking kit](HYBRID-TESTFLIGHT.md#prepare-recipient-materials) matched 114 link inputs across four variants. The generated licence evidence records the exact object names in each mpv archive. No names matched the GPL-only source patterns in the pinned mpv Copyright file. The headers showed `HAVE_GPL=0`, `CONFIG_GPL=0`, `CONFIG_NONFREE=0` and `CONFIG_LGPLV3=1`. Eight extended playback comparisons on Apple silicon matched both the reference and the prior build.

All four relinks contained the changed mpv version. An unchanged ad hoc signed Mac client reported the new version after the library swap. The separate SMB replacement also passed. The extracted source package verified 234 player files and generated a local Xcode project with an alternative framework. Its verifier rejected a changed evidence file. These checks cover a local rehearsal. Repeat them for the signed release, confirm the recipient download and test installation with an independent identity.

## Local results on 14 December 2026

The unsigned release archives for builds 29, 30 and 31 of 0.1.0 passed local checks on all three platforms. Each contains a byte-identical copy of its corresponding framework. The shared input identifier is `479827b6bca1887d0ace67fefde23b7b6bc38e61179bceeef75a3d9433b32286`. After a recipe update, review the changes and new results before updating `NATIVE_INPUTS` in [lgpl.py](../scripts/lgpl.py). The upstream tool generates a placeholder URL in `Artifacts.lock.json`. No download of this build has been published.

- Import, linking and symbol checks ran on arm64 for iOS and tvOS and on arm64 and x86_64 for macOS. All 47 Apple patches reapplied to the archived sources. The verifier rejected the previous GPL library, a tampered FFmpeg configuration and a modified copy of the unsigned framework.
- On an Apple silicon Mac, `avcodec_license()` reported LGPL version 3 or later. The local MPVSession playback test passed first frame, subtitle text, switching from DTS to TrueHD, seeking and continued playback. Core tests passed with seven optional tests skipped. The test did not measure audible quality.
- A separate ad hoc signed Mac test app using Kater’s sandbox and a temporary TLS certificate played the H.264/DTS fixture from a local HTTPS server and rejected a hostname mismatch. Ad hoc signatures failed the [Hardened Runtime team check](https://developer.apple.com/library/archive/documentation/Security/Conceptual/CodeSigningGuide/Procedures/Procedures.html). Only the test app ran without Hardened Runtime. Kater retains this protection. Repeat with all components signed by the same Apple team.
