# Kater 0.1.0 (40) · licences and distribution

18 December 2026 · Private preparation. This supersedes the [build 39 assessment](LICENSE-REVIEW-39.md) for the items below. It records technical findings and the limits of the evidence. No approval from an account holder, service provider, rights holder or Apple is implied.

## Choose a build

| Profile | Decision | Scope |
| --- | --- | --- |
| [AVPlayer](../testflight.yml) | Candidate for [private internal testing](TESTFLIGHT.md) | Kater and system frameworks. Check the three final packages, source access, authorised services, signed network behaviour, privacy and export answers before sharing. No mpv, FFmpeg or SMB. |
| [Development](../project.yml) | Local use | MPVUI’s MIT wrapper selects a separate GPL-enabled player. The [development acknowledgements](../Config/DevelopmentNotices.txt) identify this configuration. They are insufficient for a binary release. |
| [Hybrid](LGPL-BUILD.md) | Local research only | Separate mpv, FFmpeg and SMB build. Keep the new reference material with the archives. The correspondence, replacement and distribution checks below remain open. |

Kater’s [MPL 2.0](../LICENSE) covers its own code as described in [NOTICE](../NOTICE.md). For any recipients entitled to source under [section 3](https://www.mozilla.org/en-US/MPL/2.0/#distribution-of-source-form), give them the matching archive with the notice and tell them how to retrieve it. A private repository link only works for someone with access. Use an access-controlled channel tested as the recipient. Do not restrict the rights granted by the MPL. Confirm that the intended audience and confidentiality requirements are compatible before distributing.

The [source companion](../scripts/source_pack.py) pins the full Git commit and archive SHA-256, checks the Git archive identifier and compares frozen inputs. It excludes the gallery, private libraries, local secrets and build outputs. Retain the archive, JSON and report with each clean build. A modified working copy cannot pass the [internal build check](../scripts/internal_beta.py). Older archives must be verified with the scripts matching their revision.

## Design and brand assets

- Both local Apple libraries, iOS and iPadOS 27 and macOS 27, contain the same LYL142 terms dated 21 June 2023. The extracted texts match the [Apple Design Resources licence](https://developer.apple.com/support/downloads/terms/apple-design-resources/Apple-Design-Resources-License-20230621-English.pdf#page=2) after removing separators and case differences. Section 2 limits the purpose to eligible Apple UI mock-ups, requires compliance with the design guidelines and requires recipients to know the template restrictions.
- Keep the original kits, editable boards and fonts local. The 31 [previews](../design/previews/README.md) are flattened studies. Keep the [restrictions](../design/README.md#design-sources-and-limits) with every copy and inform each recipient. Use native captures with fictional data for product demonstrations. Check the intended use and the actual images again before making any gallery public.
- Compared 478 distinct embedded image payloads from the original kits and imported libraries against 1,024 Git blobs reachable in the checked history through `ad0a2c7`. No byte-identical standalone image or tracked editable kit or font was found. This comparison cannot rule out transformed assets or establish ownership. [CI](../scripts/check-licenses.py) checks tracked extensions, licence and logo hashes, credit text and the reviewed dependency list. It does not have the private libraries.
- The [TMDB logo](../Config/Brand.xcassets/TMDB.imageset/TMDB.svg) matches the [official short blue SVG](https://www.themoviedb.org/assets/v4/logos/v2/blue_short-8e7b30f73a4020692ccca9c88bafe5dcb6f8a62a4c6bc55cd9ba82bb2cd95f6c.svg) byte for byte. Keep the service mark separate from Kater’s [identity](BRANDING.md). The code licence grants no licence to third-party marks. Recheck the [logo guidelines](https://www.themoviedb.org/about/logos-attribution) before changing its presentation.

## Services and content

The [offline credits](../design/CREDITS.md) are available before sign-in. Required English wording stays intact in the German interface. An API integration can be present in a build even if the test plan never connects it.

| Service | Included work | Before wider use |
| --- | --- | --- |
| [Trakt](https://developer.trakt.tv/docs/api-use-policy) | Acknowledgement in the privacy sheet and draft listing. [Data controls](PRIVACY.md#trakt-access-and-deletion) include unlinking and revocation. | Verify registration, redirect, access scope, data handling and every applicable listing against the actual app. Check revocation and retries against an authorised test account. |
| [TMDB](https://developer.themoviedb.org/docs/faq) | Approved logo and attribution in the credits on platforms with file identification. | Confirm non-commercial scope, registration and permitted use. Obtain appropriate permission if the business model changes. |
| [Plex](https://developer.plex.tv/), [Emby](https://dev.emby.media/doc/restapi/Emby-Connect.html), [OpenSubtitles](https://www.opensubtitles.com/en/consumers) | No shared production secret in the test plan. See the [previous findings](LICENSE-REVIEW-39.md#services-and-media-rights-in-both-beta-variants). | Verify the actual client registration, permitted platform, attribution, quotas and account terms. A user-provided key alone does not establish permission to distribute a client. |
| [IntroDB](https://introdb.app/docs/terms) and [TheIntroDB](https://theintrodb.org/docs/faq) | Optional marker lookups. | Recheck service terms and data sent for approved lookups. Avoid exporting the datasets. |
| Jellyfin, M3U, XMLTV and Xtream | [Locally generated samples](../scripts/review-media.py) avoid third-party programmes, logins, metadata and channel logos. | Require authorised content and endpoints. Confirm rights for streaming, copying originals and review access separately. |

Do not supply shared credentials or enable unverified providers for the internal test. Resolve terms for any functionality shipped, including dormant code where relevant. Restrict or remove integrations whose conditions cannot be met before distributing. Store account evidence privately. Submit neither credentials nor private URLs with the source.

## Hybrid evidence

The [inventory for 19 inputs](LICENSE-REVIEW-39.md#the-19-prebuilt-inputs) now has a [machine-readable companion](../scripts/lgpl/sources.json). It pins 50 reference archives, including 31 supplementary records for Rust and graphics dependencies. All 50 downloads passed their SHA-256 checks. The [collector](../scripts/native_credits.py) reads 91 named notice files, retains repeated-text references and adds the [FreeType credit](https://raw.githubusercontent.com/freetype/freetype/VER-2-14-3/docs/FTL.TXT). The previously missing dav1d, HarfBuzz and libass texts are covered. Removing or replacing a libass reference failed verification in a disposable copy. The set includes potential and build-time dependencies.

To investigate actual linkage, the local analysis reused the locked real-device inputs and recorded commands for `20261216T220503Z`. The inputs were compared with the build record. Re-linking with the combined archive and then with each original static library exposed contributors in the live part of the linker maps. The comparison covered file-backed Mach-O sections by address, size and digest.

| Slice | Live libraries in the separate-input map | Differences from the archived sections |
| --- | --- | --- |
| iOS arm64 | 26 of 28 | Combined archive matched all 33 sections. Direct inputs differed in two stub sections. |
| tvOS arm64 | 26 of 28 | Both runs differed only in the two stub sections of 33. |
| macOS arm64 | 27 of 29 | Both runs differed only in the two stub sections of 43. |
| macOS x86_64 | 27 of 29 | Both runs matched all 42 sections. |

The code section matched in every case. The file hashes and UUIDs differed. Neither libssl nor libcrypto showed live contributions in those direct maps. GnuTLS did on every slice. Keep the OpenSSL records pending confirmation from the final link. This evidence does not establish a byte-identical rebuild or an export classification.

The macOS LuaJIT version timestamp matches [this revision](https://github.com/LuaJIT/LuaJIT/commit/2460b3ff93a1c955de3d62cfc825de7d68dc272e). The embedded uavs3d revision identifies a [build repository commit](https://github.com/mpvkit/libuavs3d-build/commit/51f936c182afae3d58da9aa4871ad8a439db4494). Its upstream source match remains provisional. Version strings and Rust crate paths are supporting evidence only.

Before a hybrid release, obtain or rebuild the exact dependency trees with patches, settings and toolchains. Preserve link maps from the real build. Verify the complete corresponding sources, notices and relinking materials with a recipient who can replace the libraries and run the changed app under their own signing identity. Review the [LGPL terms](https://spdx.org/licenses/LGPL-3.0-only.html), [FFmpeg guidance](https://ffmpeg.org/legal.html), distribution conditions, codec rights and [encryption questions](https://developer.apple.com/help/app-store-connect/manage-app-information/overview-of-export-compliance/) for the actual countries and build. The AVPlayer candidate avoids this separate native player dependency chain.

## Archive regression check

The unsigned local hybrid set from `597ba86` passed inspection on iOS, tvOS and both Mac architectures. All 68 entries in the separate player checksum file verified. The initial checker rejected a metadata-only SwiftSMB resource bundle. The revised check limits this exception to the hybrid profile and rejects an unexpected file or executable declaration. Both negative tests passed on a disposable archive copy. AVPlayer still rejects bundled SMB. This check covers the inspected player build, independently of the later remote-focus revision.
