# Building Kater with local mpv and FFmpeg

The `--lgpl` profile builds Kater for iPhone, iPad, Apple TV and Mac with AVPlayer and mpv. This is a **local TestFlight candidate**. Distribution requires the evidence listed below. The script uploads nothing. Without the flag it produces the [AVPlayer build](TESTFLIGHT.md).

## Build on Mac

The verified toolchain consists of Xcode 27.2 (27B52) with device SDKs, Swift 6.4.2, XcodeGen 2.49, Python 3, Git, NASM 3.02 and shaderc 2026.5 with `glslc`. The first run downloads pinned public sources, tools and libraries. Allow disk space for native intermediate files and three release archives. No Apple sign-in is required.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
python3 scripts/lgpl.py
python3 scripts/lgpl.py --check --test
python3 scripts/testflight.py --lgpl
```

- The [builder](../scripts/lgpl.py) uses `.local/lgpl/MPVUI` and leaves the development project’s SwiftPM cache untouched. It checks the working tree against the pinned commit plus the [Kater patch](../scripts/lgpl/mpvui.patch) and stops on unexpected changes. Before changing the patch, back up and rename the existing checkout. Tool versions must match the pinned list.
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

The archive directory contains frozen app inputs in `Inputs/`, the local package in `Inputs/MPVUI/` and checksums, object lists and configurations in `Inputs/NativeEvidence/`. The `PlayerSources/` directory holds Git archives of both upstream revisions, the original MPVUI recipe with Apple patches, the Kater changes and checksums. On the first build the [collector](../scripts/native_credits.py) downloads the [pinned references](../scripts/lgpl/sources.json) over HTTPS into an ignored cache. It copies verified archives to `PlayerSources/Reference` and adds named licence and copyright texts to the offline player notices. Allow space for both copies. Keep `KaterSource.tar.gz` and its JSON record alongside them. See the [build 40 review](LICENSE-REVIEW-40.md#hybrid-evidence) before using any of these materials.

The upstream Swift package generator points to a GPL download. Use only the local `Inputs/MPVUI/Package.swift` manifest for the app. Include the app source alongside the archives when preparing distribution. Check all files for private information and redistribution rights before publication.

### Replacing the framework in a private working copy

1. Run `cd PlayerSources && shasum -a 256 -c SHA256SUMS`. The archives contain the original revisions. Extract the archive with `tar -xzf MPVUI.tar.gz` and apply the [pinned recipe](../scripts/lgpl/mpvui.patch) with `(cd MPVUI && git apply --no-index ../lgpl/mpvui.patch)`. The order of Apple patches comes from `Build/Inputs.lock.json`. Compare the archived mpv and FFmpeg sources with the commits fetched by the builder.
2. Place any additional patch under `Build/Patches/` and append its SHA-256 and platform `apple` to the appropriate patch list. In the MPVUI directory, run `Build/mpvbuild doctor --bootstrap` and `Build/mpvbuild build --slices macos,ios,tvos`. The recipe must be able to locate the pinned tools. Specify extra directories through `KATER_HOST_TOOLS`.
3. In a copy of `Inputs/`, replace `MPVUI/Libmpv.xcframework` with the contents of `.build/mpvbuild/candidates/latest/Libmpv.xcframework.zip`. Keep the local package reference. Regenerate the project there with `xcodegen generate --spec testflight-lgpl.yml`. Build the appropriate scheme with an independent bundle identifier and signing identity. The official archive verifier is expected to reject modified frameworks.

Local replacement proves only part of the process. [LGPLv3 section 4(d)(0)](https://spdx.org/licenses/LGPL-3.0-only.html) provides a path using the appropriate library sources and relinkable application code. The planned distribution would include the complete buildable app. A dynamic framework inside a signed bundle does not automatically satisfy section 4(d)(1). Installation information under section 4(e) and [GPLv3 section 6](https://spdx.org/licenses/GPL-3.0-only.html) depends on the distribution method. Keep signing keys and certificates private.

## Before TestFlight distribution

- **Complete third-party records.** The recipe links prebuilt archives from 19 entries, some platform-specific. The source pack now includes 50 reference downloads. Verify the exact correspondence, changes, toolchains and complete transitive dependency graph for each supporting library. The app already includes MPVUI’s MIT licence and notices from both main projects. Complete the [FFmpeg checklist](https://ffmpeg.org/legal.html) and [licence review](PLAYER-LICENSES.md).
- **Verify provenance.** The archives come from 13 build repositories. For example, [libuavs3d-build](https://github.com/mpvkit/libuavs3d-build/blob/1.2.1-fix/Sources/BuildScripts/XCFrameworkBuild/main.swift) fetches the latest revision and [libluajit-build](https://github.com/mpvkit/libluajit-build/blob/2.1.0-fix/Sources/BuildScripts/XCFrameworkBuild/main.swift) refers to branch v2.1. Binary hashes verify the downloaded bytes. Document source revisions separately or build from pinned sources. Kater currently omits AVS3 from its Direct Play profiles, so this dependency could be removed.
- **Provide source access.** Link a working, version-specific download and build instructions before first distribution. Test relinking, debugging with a modified library, signing and installation independently. Obtain qualified review of Apple’s agreements and licensing obligations for the intended distribution method. [Kater’s MPL 2.0](KATER-LICENSE.md) applies to its original source.
- **Check distribution requirements.** Review [export and encryption](https://developer.apple.com/help/app-store-connect/manage-app-information/overview-of-export-compliance/) declarations for GnuTLS, OpenSSL and the components actually included. The hybrid project removes the AVPlayer profile’s declaration. Check the app privacy report, all package manifests, codec and patent rights, and Apple validation.
- **Test on hardware.** On iPhone, iPad, Apple TV and Mac, test original files from real servers with valid HTTPS. Check startup time, tracks, PGS, HDR, seeking, AirPlay, Picture in Picture and live TV. A compiled device target does not establish playback.

## Local results on 14 December 2026

The unsigned release archives for builds 29, 30 and 31 of 0.1.0 passed local checks on all three platforms. Each contains a byte-identical copy of its corresponding framework. The shared input identifier is `479827b6bca1887d0ace67fefde23b7b6bc38e61179bceeef75a3d9433b32286`. After a recipe update, review the changes and new results before updating `NATIVE_INPUTS` in [lgpl.py](../scripts/lgpl.py). The upstream tool generates a placeholder URL in `Artifacts.lock.json`. No download of this build has been published.

- Import, linking and symbol checks ran on arm64 for iOS and tvOS and on arm64 and x86_64 for macOS. All 47 Apple patches reapplied to the archived sources. The verifier rejected the previous GPL library, a tampered FFmpeg configuration and a modified copy of the unsigned framework.
- On an Apple silicon Mac, `avcodec_license()` reported LGPL version 3 or later. The local MPVSession playback test passed first frame, subtitle text, switching from DTS to TrueHD, seeking and continued playback. Core tests passed with seven optional tests skipped. The test did not measure audible quality.
- A separate ad hoc signed Mac test app using Kater’s sandbox and a temporary TLS certificate played the H.264/DTS fixture from a local HTTPS server and rejected a hostname mismatch. Ad hoc signatures failed the [Hardened Runtime team check](https://developer.apple.com/library/archive/documentation/Security/Conceptual/CodeSigningGuide/Procedures/Procedures.html). Only the test app ran without Hardened Runtime. Kater retains this protection. Repeat with all components signed by the same Apple team.
