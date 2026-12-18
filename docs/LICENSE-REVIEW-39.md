# Release licence review for Kater 0.1.0 (39)

Historical findings. See [build 40](LICENSE-REVIEW-40.md) for updated design rights, attributions, native source records and the private beta decision.

18 December 2026 · Technical assessment for a free, public source release and an Apple beta. This review covers the files and builds below. It provides no legal clearance.

**Keep MPL 2.0 for Kater’s original code.** Prepare the public repository first. Withhold compiled downloads, TestFlight invitations and App Store submission until the relevant checks below pass.

| Proposed release | Recommendation | Remaining work |
| --- | --- | --- |
| Source on GitHub | Closest to ready | Confirm rights to the files and previews in the published history. Retain all notices. Clearly label the default build as local GPL development. |
| Default SwiftPM, Xcode or Mac release build | Keep local | The standard package resolves a GPL-enabled native framework. A release configuration or a playback preference leaves that dependency in place. |
| AVPlayer-only beta | Shortest path to a distributed app | Provide access to Kater’s source, resolve the service and content questions below and check the final signed build. This variant omits mpv and SMB. Some libraries will need server-side repackaging or conversion. |
| Hybrid with mpv and SMB, including a GitHub binary | Hold | Complete the native library records, source delivery and replacement test. Assess the actual signing and distribution terms, encryption and codec rights. |

## Source release

- [LICENSE](../LICENSE) contains MPL 2.0. [NOTICE.md](../NOTICE.md) identifies Kater’s own files, includes the Exhibit A notice and points to third-party terms. Keep both. [MPL sections 3.1–3.4 and Exhibit A](https://www.mozilla.org/en-US/MPL/2.0/) permit a well-placed notice. File-level SPDX identifiers would help copied files retain that information.
- The [MPVUI recipe patch](../scripts/lgpl/README.md) has its own LGPLv3 context. Preserve the patch description, original notices, [recipe licence](../scripts/lgpl/RECIPE_LICENSE) and [GPL text](../scripts/lgpl/COPYING.GPLv3). Keep the code licence separate from [artwork and marks](BRANDING.md), including the [TMDB logo](../Config/Brand.xcassets/TMDB.imageset/TMDB.svg).
- The history through `8fe8afa` identifies one commit author. A filename scan across local Git history found no bundled MPV binary, editable FigCraft or Figma kit, IPA or media playlist. This does not establish ownership. Check the origin and redistribution rights of imported files. Keep local builds, test accounts, playlists and working kits private.
- The [design guide](../design/README.md#design-sources-and-limits) already limits reuse of the previews. [Apple’s Design Resources licence, section 2](https://developer.apple.com/support/downloads/terms/apple-design-resources/Apple-Design-Resources-License-20230621-English.pdf#page=2) permits images of qualifying Apple-platform mock-ups and calls for informing recipients about restrictions on the template content. Confirm the licence shipped with each kit. Link it beside the previews and state that template elements must stay inside the mock-ups and may only be used for eligible Apple-platform designs. Use original app captures with fictional data where rights remain unclear.
- For **each executable**, give recipients a practical way to obtain the exact MPL-covered source, including changes. Publish an immutable source snapshot and build instructions and link to it from the distributed materials. A moving branch or a `-modified` revision alone cannot reconstruct these builds. See [Mozilla’s distribution FAQ](https://www.mozilla.org/en-US/MPL/2.0/FAQ/).

## What the binaries contain

| Evidence | Result |
| --- | --- |
| [Development package](../Package.swift) | MPVUI 0.11.0 at `07a68c789fc3` has an MIT Swift wrapper. Its [manifest](https://raw.githubusercontent.com/LePips/MPVUI/0.11.0/Package.swift) selects `Libmpv-GPL`. The local iOS binary contains `-Dgpl=true`. The [development recipe review](PLAYER-LICENSES.md#development-build-inventory) places FFmpeg in GPLv3-or-later mode. Treat the combined build under the [GPLv3 distribution provisions](https://spdx.org/licenses/GPL-3.0-only.html) pending review of source delivery, downstream rights and Apple terms. |
| Signed local iPhone copy, `8fe8afa0ea55-modified` | Signature verified. The executable loads `Libmpv.framework` and `libsmb2.framework`. The player contains `-Dgpl=false`, `--disable-gpl`, `--disable-nonfree`, `--enable-version3` and FFmpeg’s LGPLv3-or-later string. |
| Hybrid archive set `20261216T220503Z`, `9d55e2ca871b-modified` | Rechecked unsigned iOS and tvOS arm64 plus macOS arm64 and x86_64. All three archive checks and 16 source-package checksums passed. The iOS Libmpv UUID and player notices match the signed copy. The libsmb2 UUID and app revision differ. Rebuild and verify from the release revision. |
| AVPlayer-only archives `20261218T134044Z`, `8fe8afa0ea55-modified` | Built and verified fresh unsigned archives for iOS and tvOS arm64 plus macOS arm64 and x86_64. All passed. Framework and load-command checks found no bundled mpv, FFmpeg or libsmb2. |

[mpv’s pinned copyright file](https://raw.githubusercontent.com/mpv-player/mpv/41f6a645068483470267271e1d09966ca3b9f413/Copyright) requires excluding GPL-only code for its LGPL path. The [FFmpeg revision](https://raw.githubusercontent.com/FFmpeg/FFmpeg/946fcce07b6dcd0331c8cc609192aeff5e1924f8/LICENSE.md), configuration and Apple video patches make LGPLv3 the starting point for the hybrid review. Check patch provenance and actual linked objects on every architecture. Preserve the original upstream credits and clarify that the statement about enabling GPL components in the embedded AVFoundation credits describes upstream MPVUI.

[SMB staging](../scripts/smb.py) separately builds the C client from SwiftSMB 5.3.0. The archive includes the Apache-2.0 package text, [libsmb2 terms](https://raw.githubusercontent.com/RuiNelson/libsmb2-SwiftSMB/61c0ba211cdc8e13056e1b1d9f4fa28b180f1984/COPYING) for the LGPL-2.1-or-later client and BSD-2-Clause DCE/RPC code, and the MIT BearSSL notice. Removing Samba from FFmpeg leaves this independent library in the app.

## The 19 prebuilt inputs

The hybrid native input fingerprint is `479827b6bca1887d0ace67fefde23b7b6bc38e61179bceeef75a3d9433b32286`. All 19 cached ZIP hashes matched `Inputs/NativeEvidence/Inputs.lock.json`. A filename search in the ZIPs found no separate licence, copying, copyright, authors or notice files. Sampled headers contained separate terms, including LGPL notices in `nettle-meta.h` and `fribidi.h` and the three licensing options in `uchardet.h`. Check the remaining files individually. The five source archives cover MPVUI, mpv, FFmpeg, SwiftSMB and libsmb2. They leave the following supporting projects to trace.

The [notice generator](../scripts/lgpl.py) lists the build release and URL for each input. The references below come from the corresponding build recipes. They are leads for reconstructing the sources. A recipe tag alone cannot prove which code reached a binary after linking.

| Component | Build release | Recipe reference | Starting terms | Remaining check |
| --- | --- | --- | --- | --- |
| OpenSSL | [3.3.5](https://raw.githubusercontent.com/mpvkit/openssl-build/3.3.5/Sources/BuildScripts/XCFrameworkBuild/main.swift) | openssl-3.3.5 | [Apache-2.0](https://raw.githubusercontent.com/openssl/openssl/openssl-3.3.5/LICENSE.txt) | Trace Libssl and Libcrypto in the final link map. |
| GMP | [3.8.11](https://raw.githubusercontent.com/mpvkit/gnutls-build/3.8.11/Sources/BuildScripts/XCFrameworkBuild/main.swift) | v6.2.1 | [LGPL-3.0+ option](https://raw.githubusercontent.com/alisw/GMP/v6.2.1/README) | Capture sources for the selected option. |
| Nettle and Hogweed | [3.8.11](https://raw.githubusercontent.com/mpvkit/gnutls-build/3.8.11/Sources/BuildScripts/XCFrameworkBuild/main.swift) | nettle_3.10_release_20240616 | [LGPL-3.0+ option](https://raw.githubusercontent.com/gnutls/gnutls/3.8.11/README.md) | Confirm both libraries and per-file terms. |
| GnuTLS | [3.8.11](https://raw.githubusercontent.com/mpvkit/gnutls-build/3.8.11/Sources/BuildScripts/XCFrameworkBuild/main.swift) | 3.8.11 | [LGPL-2.1+ core](https://raw.githubusercontent.com/gnutls/gnutls/3.8.11/README.md) | Check for GPL extras and account for GMP and Nettle. |
| libunibreak | [0.17.5](https://raw.githubusercontent.com/mpvkit/libass-build/0.17.5/Sources/BuildScripts/XCFrameworkBuild/main.swift) | libunibreak_6_1 | [zlib-style](https://raw.githubusercontent.com/adah1972/libunibreak/libunibreak_6_1/LICENCE) | Retain the source notice and identify modifications. |
| FreeType | [0.17.5](https://raw.githubusercontent.com/mpvkit/libass-build/0.17.5/Sources/BuildScripts/XCFrameworkBuild/main.swift) | VER-2-14-3 | [FreeType licence option](https://raw.githubusercontent.com/freetype/freetype/VER-2-14-3/docs/FTL.TXT) | Document [licence selection](https://raw.githubusercontent.com/freetype/freetype/VER-2-14-3/LICENSE.TXT) and include the required binary credit. |
| FriBidi | [0.17.5](https://raw.githubusercontent.com/mpvkit/libass-build/0.17.5/Sources/BuildScripts/XCFrameworkBuild/main.swift) | v1.0.16 | [LGPL-2.1+](https://raw.githubusercontent.com/fribidi/fribidi/v1.0.16/COPYING) | Match sources to the 1.0.16 marker in the device binary. |
| HarfBuzz | [0.17.5](https://raw.githubusercontent.com/mpvkit/libass-build/0.17.5/Sources/BuildScripts/XCFrameworkBuild/main.swift) | 14.2.0 | [Old MIT](https://raw.githubusercontent.com/harfbuzz/harfbuzz/14.2.0/COPYING) | Include the contributor notices and check subdirectories. |
| libass | [0.17.5](https://raw.githubusercontent.com/mpvkit/libass-build/0.17.5/Sources/BuildScripts/XCFrameworkBuild/main.swift) | 0.17.5 | [ISC](https://raw.githubusercontent.com/libass/libass/0.17.5/COPYING) | Include copyright and permission text. |
| libbluray | [1.4.0](https://raw.githubusercontent.com/mpvkit/libbluray-build/1.4.0/Sources/BuildScripts/XCFrameworkBuild/main.swift) | 1.4.0 | [LGPL-2.1+](https://download.videolan.org/pub/videolan/libbluray/1.4.0/) | Check mpv linkage even with FFmpeg support off. See also [package metadata](https://formulae.brew.sh/formula/libbluray). |
| uavs3d | [1.2.1-fix](https://raw.githubusercontent.com/mpvkit/libuavs3d-build/1.2.1-fix/Sources/BuildScripts/XCFrameworkBuild/main.swift) | latest at build time | [BSD-3-Clause on master](https://raw.githubusercontent.com/uavs3/uavs3d/master/COPYING) | Recover the commit or rebuild from a pin. Consider removing AVS3. |
| libdovi | [3.3.2](https://raw.githubusercontent.com/mpvkit/libdovi-build/3.3.2/Sources/BuildScripts/XCFrameworkBuild/main.swift) | libdovi-3.3.2 | [MIT](https://raw.githubusercontent.com/quietvoid/dovi_tool/libdovi-3.3.2/dolby_vision/Cargo.toml) | Include the Rust dependency tree in the review. |
| MoltenVK | [1.4.2](https://raw.githubusercontent.com/mpvkit/moltenvk-build/1.4.2/Sources/BuildScripts/XCFrameworkBuild/main.swift) | v1.4.2 | [Apache-2.0](https://raw.githubusercontent.com/KhronosGroup/MoltenVK/v1.4.2/LICENSE) | Trace Vulkan headers, bundled libraries and notices. |
| shaderc | [2026.1.0](https://raw.githubusercontent.com/mpvkit/libshaderc-build/2026.1.0/Sources/BuildScripts/XCFrameworkBuild/main.swift) | v2026.1 | [Apache-2.0](https://raw.githubusercontent.com/google/shaderc/v2026.1/LICENSE) | Inventory the combined SPIR-V and compiler components. |
| Little CMS | [2.18.0](https://raw.githubusercontent.com/mpvkit/lcms2-build/2.18.0/Sources/BuildScripts/XCFrameworkBuild/main.swift) | lcms2.18 | [MIT](https://raw.githubusercontent.com/mm2/Little-CMS/lcms2.18/LICENSE) | Include the upstream author notice. |
| libplacebo | [7.360.1](https://raw.githubusercontent.com/mpvkit/libplacebo-build/7.360.1/Sources/BuildScripts/XCFrameworkBuild/main.swift) | v7.360.1 | [LGPL-2.1+](https://raw.githubusercontent.com/haasn/libplacebo/v7.360.1/LICENSE) | Check the recipe’s separate build dependencies. |
| dav1d | [1.5.3](https://raw.githubusercontent.com/mpvkit/libdav1d-build/1.5.3/Sources/BuildScripts/XCFrameworkBuild/main.swift) | 1.5.3 | [BSD-2-Clause](https://raw.githubusercontent.com/videolan/dav1d/1.5.3/COPYING) | Include copyright, conditions and disclaimer. |
| uchardet | [0.0.8](https://raw.githubusercontent.com/mpvkit/libuchardet-build/0.0.8/Sources/BuildScripts/XCFrameworkBuild/main.swift) | v0.0.8 | [MPL, GPL or LGPL](https://sources.debian.org/src/uchardet/0.0.8-2/README.md) | Check the LGPL-2.1 option across files and document the choice. |
| LuaJIT (Mac) | [2.1.0-fix](https://raw.githubusercontent.com/mpvkit/libluajit-build/2.1.0-fix/Sources/BuildScripts/XCFrameworkBuild/main.swift) | v2.1 branch | [MIT and Lua notices](https://raw.githubusercontent.com/LuaJIT/LuaJIT/v2.1/COPYRIGHT) | Identify the exact commit or rebuild from a pin. |

**Confirmed notice gaps.** On iPhone, FFmpeg enables libdav1d, libass, FreeType and HarfBuzz. The binary contains `1.5.3-0-gb546257`, matching the dav1d 1.5.3 tag, and a HarfBuzz version string of `14.2.0`. The distribution materials inspected contain package links but lack the named dav1d, libass and HarfBuzz copyrights and the FreeType team credit for the FreeType licence route. Review the complete selected versions, including headers and transitive dependencies, before generating notices. A shared package tag such as `0.17.5` can hide several different upstream versions.

## Services and media rights in both beta variants

All three AVPlayer-only archives contain service addresses for TMDB, Plex, Emby Connect, OpenSubtitles and both community marker providers. The iOS binary also contains Trakt client and settings types. A user-provided key alone does not establish permission to distribute an integration.

| Area | Finding and action |
| --- | --- |
| [Trakt](https://developer.trakt.tv/docs/api-use-policy) | Authorised personal scrobbling fits the listed examples. The required disclaimer about endorsement and certification is missing. Add the prescribed wording in About or Settings and in the store description where applicable. Verify registration, consent, retention and deletion information. |
| [TMDB](https://developer.themoviedb.org/docs/faq) | [File search](../Sources/MediaPlayer/FilesBrowser.swift) shows a logo and notice. Add the approved logo and prescribed text in About or Credits. Verify the noncommercial use and account terms. |
| [Plex](https://developer.plex.tv/), [Emby Connect](https://dev.emby.media/doc/restapi/Emby-Connect.html) and [OpenSubtitles](../Sources/MediaCore/OpenSubtitles.swift) | The subtitle client sends the key and versioned user agent described in the [OpenSubtitles developer guide](https://blog.opensubtitles.com/opensubtitles/how-to-build-a-movie-subtitle-finder-cli-with-python-and-the-opensubtitles-api). Check each provider’s terms for client registration, login, metadata, downloads, storage and required attribution. The [fixture results](CANDIDATE.md) leave live authorisation and release terms open. Omit unresolved integrations from a public beta. |
| [Community markers](../Sources/MediaCore/CommunityMarkers.swift) | [IntroDB](https://introdb.app/docs/terms) makes API attribution optional and applies separate conditions to bulk exports. [TheIntroDB](https://theintrodb.org/docs/faq) permits personal client use. Keep lookups per user and reassess terms before aggregation or commercial use. |
| Jellyfin originals, live TV, M3U and Xtream | [Downloads](../Sources/MediaCore/Downloads.swift) check both server policy and item permission. Document how authorised self-hosted media and user-supplied streams work. Provide a rights-cleared demo and evidence for any third-party sources. Exclude unlicensed example feeds and artwork. Review streaming and download permission under [Apple guidelines 5.2.2–5.2.3](https://developer.apple.com/app-store/review/guidelines/#intellectual-property). |

## Before sending a build

1. **Every build.** Freeze a clean revision, repeat the archive checks, provide working source access and include service credits. The current [licences screen](../Sources/MediaPlayer/SourcesView.swift) is conditional on `KATER_LGPL`. A shared About page would keep service credits and source access available across variants.
2. **Hybrid.** Match link maps to source revisions, build flags, patches, licence texts and notices for all included components. Record removed inputs. Supply the library sources and buildable application materials needed for a modified rebuild. Follow the [replacement procedure](LGPL-BUILD.md#replacing-the-framework-in-a-private-working-copy) on an independent Mac, sign with a separate identity, install on hardware and debug the changes. Check [LGPLv3 section 4](https://spdx.org/licenses/LGPL-3.0-only.html), [GPLv3 section 6](https://spdx.org/licenses/GPL-3.0-only.html) and [LGPL 2.1 section 6](https://spdx.org/licenses/LGPL-2.1-only.html) for the applicable options and installation information. Dynamic linking alone leaves replacement on a signed device unproven.
3. **Distribution terms.** Check the agreements accepted by the distributing team against the actual delivery channel, including beta testing. [Apple’s programme terms](https://developer.apple.com/support/terms/apple-developer-program-license-agreement/) address compatibility with signing and content protection. The [standard EULA](https://www.apple.com/legal/internet-services/itunes/dev/stdeula/) has an open-source exception. Obtain qualified review for the chosen combination. Keep signing keys out of published materials.
4. **Separate export and codec review.** The signed local hybrid declares `ITSAppUsesNonExemptEncryption=false`. The [hybrid archive script](../scripts/testflight.py) deliberately removes the key. GnuTLS is enabled and Libssl and Libcrypto are recorded inputs even with FFmpeg’s OpenSSL option off. Determine actual use and [Apple export requirements](https://developer.apple.com/help/app-store-connect/manage-app-information/overview-of-export-compliance/) before submission. The local value establishes no exemption. Review codec and patent rights in the intended territories separately from [FFmpeg copyright compliance](https://ffmpeg.org/legal.html).

## Repeating the local checks

Use a Mac with Xcode and XcodeGen. Set `HYBRID_DIR` to the retained hybrid archive directory and `AV_DIR` to the AVPlayer archive directory. These commands do not upload builds.

```sh
python3 scripts/testflight.py --lgpl --verify "$HYBRID_DIR"
(cd "$HYBRID_DIR/PlayerSources" && shasum -a 256 -c SHA256SUMS)
python3 scripts/testflight.py --verify "$AV_DIR"
```

For the specific device copy, verify its signature with `codesign --verify --deep --strict`, compare framework UUIDs with `xcrun dwarfdump --uuid` and inspect dependencies with `xcrun otool -L`. Compare the embedded player notices, the native configuration, release source bundle and account terms again when the build changes. No Apple validation, independent relinking test or provider account approval was performed in this review.
