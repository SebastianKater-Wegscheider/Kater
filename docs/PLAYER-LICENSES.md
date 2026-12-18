# mpv and FFmpeg in Kater

See the [build 40 release licence review](LICENSE-REVIEW-40.md) and [input inventory](LICENSE-REVIEW-39.md#the-19-prebuilt-inputs) for the archive checks, supporting libraries, service terms and separate decisions for GitHub and Apple distribution.

14 December 2026 · Kater 0.1.0 · Technical review for TestFlight and the App Store

The [hybrid build](LGPL-BUILD.md) implements option A with a separate LGPL profile. The [AVPlayer project](../testflight.yml) remains available without bundled native playback libraries. The GPL development build and the local distribution candidate use different components. Distribution still requires the evidence listed below. Kater’s original code uses the [MPL 2.0](KATER-LICENSE.md). This technical review does not replace legal advice.

## Development build inventory

| Layer | Findings and evidence |
| --- | --- |
| App | [Package.swift](../Package.swift) and [project.yml](../project.yml) include MPVPlayback. [MPVSession](../Sources/MPVPlayback/MPVSession.swift) uses MPVUI with `.sampleBuffer` output. The MPL covers Kater’s original source code. Dependencies retain their own terms. |
| Swift package | [Package.resolved](../Package.resolved) pins [MPVUI 0.11.0](https://github.com/LePips/MPVUI/blob/0.11.0/Package.swift) to `07a68c789fc33c33f1a1d8e8d090467594b7e859`. The wrapper’s [MIT licence](https://github.com/LePips/MPVUI/blob/0.11.0/LICENSE) does not cover all bundled binaries. |
| Native library | The [artefact manifest](https://github.com/LePips/MPVUI/blob/0.11.0/Build/Artifacts.lock.json) lists a combined dynamic framework, `Libmpv-GPL`. The expected ZIP SHA-256 is `e7a35bbc4bdf753b11724a6295130dad5757c867ce4a6732a80b19bdf8028eb5`. The local build report matches the native input fingerprint. It lists 29 components per architecture for iOS and tvOS and 30 for macOS, including avcodec, avformat, Libsmbclient, Libssl, Libcrypto and GnuTLS. |
| mpv | Version 0.41.0, [revision 41f6a64](https://github.com/mpv-player/mpv/blob/41f6a645068483470267271e1d09966ca3b9f413/Copyright). The [build recipe](https://github.com/LePips/MPVUI/blob/0.11.0/Build/Sources/MPVBuildCore/Recipes/MPVRecipe.swift#L12) and local iOS, tvOS and Mac binaries show `-Dgpl=true`. |
| FFmpeg | Version 9.0.2, [revision 946fcce](https://github.com/FFmpeg/FFmpeg/blob/946fcce07b6dcd0331c8cc609192aeff5e1924f8/LICENSE.md). According to [configure](https://github.com/FFmpeg/FFmpeg/blob/946fcce07b6dcd0331c8cc609192aeff5e1924f8/configure#L4839-L4846), combining [--enable-gpl](https://github.com/LePips/MPVUI/blob/0.11.0/Build/Sources/MPVBuildCore/Recipes/NativeRecipe.swift#L219) and [--enable-version3](https://github.com/LePips/MPVUI/blob/0.11.0/Build/Sources/MPVBuildCore/Recipes/FFmpegFlags.swift#L25) makes this FFmpeg build GPLv3 or later. |
| Optional features | The recipe enables `libsmbclient`, the Samba protocol and the `delogo` filter. [FFmpeg’s source dependencies](https://github.com/FFmpeg/FFmpeg/blob/946fcce07b6dcd0331c8cc609192aeff5e1924f8/configure#L4134-L4174) require GPLv3 for Samba and GPL for the filter. Jellyfin over HTTPS and the current live TV sources need neither. |

After a SwiftPM build, inspect `.build/checkouts/MPVUI/Build/` and `.build/artifacts/mpvui/Libmpv-GPL/Libmpv.xcframework/`. At each update, compare the final archive with `Inputs.lock.json`, `Artifacts.lock.json`, `build-record.json` and `SOURCE_NOTICES.txt`. The FFmpeg classification follows the matching build recipe. Independent reproduction of all binaries is still pending.

## Distribution obligations

[GPLv3](https://spdx.org/licenses/GPL-3.0-only.html) sections 5, 6 and 10 cover combined works, corresponding source and additional restrictions. The scope of copyleft for the directly linked hybrid app needs review. Under [Apple’s terms](https://developer.apple.com/support/terms/apple-developer-program-license-agreement/), the distributor is responsible for compatibility between third-party licences, contractual terms, signing and content protection, including during beta distribution. [Apple’s standard licence](https://www.apple.com/legal/internet-services/itunes/dev/stdeula/) makes an exception for certain open-source rights. Whether the intended distribution preserves all required rights remains open.

The GPL build would need either suitable additional permissions from all relevant rights holders or a verified GPL-compliant distribution method. Permission from the wrapper author alone cannot cover the full dependency chain. Keep this build local pending review. [Kater’s licence](../NOTICE.md) leaves the terms of bundled components unchanged.

## Options for retaining mpv

### Option A · Custom LGPL build with the existing interface

The [build guide](LGPL-BUILD.md) covers the implementation and outstanding evidence. Repeat these checks at each update.

1. Work from a separate fork of the pinned MPVUI revision. The upstream [model](https://github.com/LePips/MPVUI/blob/0.11.0/Build/Sources/MPVBuildCore/Model.swift#L288) requires an active GPL profile. Adapt the model, package generator, artefact names, checksums and automated tests together. Leave the SwiftPM cache unchanged.
2. Build mpv with `-Dgpl=false`. Check every compiled file, patch and bundled resource against [mpv’s licence notices](https://github.com/mpv-player/mpv/blob/41f6a645068483470267271e1d09966ca3b9f413/Copyright). Trace the [AVFoundation changes](https://github.com/LePips/MPVUI/blob/0.11.0/Build/Patches/AVFOUNDATION_CREDITS.md). The [licence change in the underlying fork](https://github.com/edde746/MPVKit/blob/b9e88e80657ec20ced3993c490d9e08b858d9bff/LICENSING.md) distinguishes revision `b8b922e` from later GPL changes. Earlier patches also need individual review.
3. Follow the [FFmpeg checklist](https://ffmpeg.org/legal.html) and build with `--disable-gpl --disable-nonfree`. Remove `--enable-libsmbclient`, `--enable-protocol=libsmbclient`, `--enable-filter=delogo` and the Samba archive from all link steps and input lists. Evaluate LGPLv3 first because of GMP and the LGPLv3 patches. The `--enable-version3` flag alone does not impose GPL copyleft on the entire app.
4. Collect signed provenance, reproducible sources and licence texts for every remaining component. Reassess TLS, codec and patent rights, and [export requirements](https://developer.apple.com/help/app-store-connect/manage-app-information/overview-of-export-compliance) separately from the Apple-only build.
5. In CI, compare the actual FFmpeg configuration, `avcodec_license()`, build report and link map with the approved libraries. On each device architecture test TLS, VideoToolbox, MKV, DTS/TrueHD, PGS, track changes, seeking, HDR, AirPlay and Picture in Picture. Prevent automatic fallback to a GPL artefact.

### Option B · MPVKit as a starting point

The reviewed tag [1.1.0-n9.0.2](https://github.com/mpvkit/MPVKit/tree/98c3453e252922e3136422da3fbb2e341ed9edc8) separates `MPVKit` from `MPVKit-GPL`. The upstream project describes the default product as LGPLv3. Its [recipe](https://github.com/mpvkit/MPVKit/blob/98c3453e252922e3136422da3fbb2e341ed9edc8/Sources/BuildScripts/XCFrameworkBuild/main.swift#L400-L404) sets `-Dgpl=false` by default and enables FFmpeg’s GPL option conditionally. The [package graph](https://github.com/mpvkit/MPVKit/blob/98c3453e252922e3136422da3fbb2e341ed9edc8/Package.swift) separates Samba but still includes cryptographic libraries.

The [MPVUI adapter](https://github.com/LePips/MPVUI/blob/0.11.0/Sources/Engine/MPVAppleSessionAdapter.swift) requires a specific video output and extra options for sample buffers. The [MPVKit patch set](https://github.com/mpvkit/MPVKit/tree/98c3453e252922e3136422da3fbb2e341ed9edc8/Sources/BuildScripts/patch/libmpv) lacks this video patch. Replacing the package would also remove MPVUI’s Swift interface. A trial requires a second adapter behind `DirectFileSession` and a comparison using identical fixtures. Only the source has been reviewed. A working replacement remains untested.

## Before distributing an LGPL build

- [ ] Check [LGPLv3 section 4](https://spdx.org/licenses/LGPL-3.0-only.html) against the exact licence version. Identify third-party code prominently, include licence texts and copyright notices, and allow modification and debugging as required.
- [ ] Provide a verifiable way to relink a signed Apple bundle with a modified library. Match Kater’s source, dependency sources, patches, tools, instructions and any necessary object files to the exact build. A dynamic framework inside a signed bundle alone does not demonstrate replaceability.
- [ ] Demonstrate a rebuild and library replacement on a second Mac using independent signing. Assess installation information under LGPLv3 section 4(e) and GPLv3 section 6 separately. Never publish private signing keys.
- [ ] Obtain qualified review of the TestFlight and App Store agreements and the applicable licences before distributing the verified build with its version records.
