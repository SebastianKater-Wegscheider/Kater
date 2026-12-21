# Rebuilding Kater with modified libraries

This is the recipient guide for the hybrid build. The kit is specific to one app revision and native build. Check the version and revision in `report.json`, the full commit in `KaterSource.json` and the input list in `PlayerSources/LinkInputs.json`. Compare the SHA-256 of `Manifest.json` to the value supplied with the kit through a trusted channel before running its code.

`LicenseEvidence.json` ties the notices and link inputs to that commit. It records the actual mpv and FFmpeg licence flags per architecture, upstream revisions and digests of the compiler configuration files. The raw headers can include private build paths. The selected dependency receipts and link map counts are in `PlayerSources/SourceBuild`. For the complete change history of the build recipe, see `PlayerSources/lgpl/mpvui.patch` and the patches under `Build` in the MPVUI source archive.

Kater uses mpv and FFmpeg under the GNU Lesser General Public License, with changes for Apple playback. You may modify these libraries, relink the application and reverse engineer the combined work to debug those modifications. The linked libraries retain their own licences. See `PlayerNotices.txt` for notices and licence texts, including the GNU GPL and LGPL, and the extracted app's `LICENSE` and `NOTICE.md` for Kater. Keep the notices when sharing a modified build. Contact [Kater support](https://player.kater.cloud/support.html) with the version, build and platform if you need the matching sources.

## Verify and relink

On an Apple silicon Mac use Xcode with the relevant device SDKs, command-line tools, XcodeGen and Python 3.12 or later. These steps run from the extracted kit. They use local files and do not require the publisher's Apple account, a developer checkout or a media server. Use fresh output directories alongside the kit.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
shasum -a 256 Manifest.json
python3 relink_kit.py --verify
(cd PlayerSources && shasum -a 256 -c SHA256SUMS)
```

### Source-only archive

The source download omits compiled libraries. Use your own API-compatible `Libmpv.xcframework` containing iOS and tvOS arm64 plus a universal Mac framework. To build a starting point, extract `KaterSource.tar.gz`, enter the extracted Kater folder and follow `docs/LGPL-BUILD.md` for the pinned native build. The first run downloads build tools and dependencies. For the source-built support set follow `docs/NATIVE-FROM-SOURCE.md`. Use the resulting `Final/Inputs/MPVUI/Libmpv.xcframework` or a modified build. Return to the kit directory and supply the framework path.

```sh
python3 relink_kit.py --relink --framework ../Libmpv.xcframework --out ../Changed
```

Open `../Changed/Kater/KaterTestFlightLGPL.xcodeproj`. Follow steps 3 and 4 below to edit the local packages and install your version. The next section only applies to kits including a `LinkKit` folder.

### Full relinking kit

```sh
python3 relink_kit.py --relink --out ../Baseline
```

This links four slices from the exact selected static archives and creates `../Baseline/Kater/KaterTestFlightLGPL.xcodeproj`. The app source is extracted from `KaterSource.tar.gz`. The local MPVUI and SwiftSMB packages, headers, resources and notices are included. Keep the kit unchanged. Edit the new project or put your rebuilt static libraries outside the kit.

## Change and install the app

1. Select the matching component and target name from `PlayerSources/LinkInputs.json`. The order and names in each slice matter. For example, an alternative arm64 iPhone build of libavcodec goes in `../Changes/ios/arm64/avcodec.a`. Other slice directories are `tvos/arm64`, `macos/arm64` and `macos/x86_64`. Each archive must target the correct Apple SDK and architecture.
2. Run the following from the kit. Omit the platform option to relink all platforms. Only the supplied inputs change. The tool checks the original inputs and the public mpv interface. Check the hashes in `../Changed/Linked/relink.json` and the selected object files in `../Changed/Linked/Evidence/<platform>/<arch>/link.map`. An unused object cannot affect playback.

```sh
python3 relink_kit.py --relink --platform ios --replace ../Changes --out ../Changed
```

3. You can also replace the complete compatible dynamic framework in the working copy's `Kater/MPVUI/Libmpv.xcframework`, edit the source of the dynamic `Kater/SwiftSMB` package, or adapt the included source and link scripts for a changed interface. Always use the local Xcode project above. The development Swift package uses different dependencies.
4. Open the generated project in Xcode. For a device select your own development team and available bundle IDs for KaterMobile, KaterMac or KaterTV and its KaterTopShelf extension. For TV configure a shared app group on both targets and match `KATER_TV_BUNDLE_ID` and `KATER_SHELF_GROUP`. Use a separate bundle ID and disposable profile to protect existing data. Build and run on your own device. Use a test file to verify the change, seek, switch tracks and return to the library. You may debug a modified library in your own signed build. No publisher certificates, access tokens or provisioning profiles are included.

## Rebuilding the inputs

When supplied, the `LinkKit` archives let you relink without rebuilding every dependency. To change source, start with the corresponding files in `PlayerSources`. It includes upstream mpv, FFmpeg and MPVUI archives, `lgpl/mpvui.patch`, the Apple patches inside MPVUI, pinned support sources under `Reference`, recipes, Rust inputs and per-slice records in `SourceBuild`. For SMB use `SwiftSMB.tar.gz`, `libsmb2.tar.gz` and `SMB-Package.swift`. The build guides `LGPL-BUILD.md` and `NATIVE-FROM-SOURCE.md` describe the extra tools and initial downloads needed to recreate the developer environment. Follow those steps from a clean working copy of the extracted Kater source. Its release checks intentionally accept only reviewed builds. Use the private relink command above for your own modifications.

The original player may differ from a rebuild in UUIDs, timestamps, signatures and debug data. Record the version and changes separately. Do not use the publisher's release identity or copy signing credentials.
