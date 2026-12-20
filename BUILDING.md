# Building Kater from the source package

For release archives, see the [source-built hybrid workflow](docs/HYBRID-TESTFLIGHT.md). Use `--av-only` to select the separate AVPlayer-only archive.

For AVPlayer plus mpv, follow the [hybrid build and relinking guide](docs/LGPL-BUILD.md#rebuild-two-support-libraries-and-compare-playback). It covers local source rebuilds, replacing static libraries inside Libmpv, signing a private copy and comparing playback with the original. The default commands below build the independent AVPlayer target.

This package contains Kater’s source, tests, configuration and build scripts. Keep the matching KaterSource.json with the archive. It identifies the source commit and SHA-256 digest. Compare the digest before extracting the archive on a Mac.

```sh
shasum -a 256 KaterSource.tar.gz
tar -xzf KaterSource.tar.gz
cd Kater
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcodegen generate --spec testflight.yml
open KaterTestFlight.xcodeproj
```

Use full Xcode 27.2 and XcodeGen 2.49 or compatible versions. Select KaterMobile or KaterTV and an appropriate simulator, or KaterMac on My Mac. Choose Product → Run. To check a Release compile without a signing team, choose one of the following.

```sh
xcodebuild -project KaterTestFlight.xcodeproj -scheme KaterMobile -destination 'generic/platform=iOS' -configuration Release CODE_SIGNING_ALLOWED=NO build
xcodebuild -project KaterTestFlight.xcodeproj -scheme KaterTV -destination 'generic/platform=tvOS' -configuration Release CODE_SIGNING_ALLOWED=NO build
xcodebuild -project KaterTestFlight.xcodeproj -scheme KaterMac -destination 'generic/platform=macOS' -configuration Release CODE_SIGNING_ALLOWED=NO build
```

For a distribution build, pass the recorded revision prefix as KATER_REVISION and the archive build number as CURRENT_PROJECT_VERSION. A personal signing team, unique identifiers and matching entitlements may be needed on devices. Apple TV Top Shelf uses a shared app group. No account keys are included. These instructions reproduce the AVPlayer configuration. The Swift package and project.yml select a different development build with additional dependencies. The optional hybrid profile needs its own component source packages, notices and build instructions.

Read [NOTICE.md](NOTICE.md) and [LICENSE](LICENSE). Kater’s covered source files are available under the Mozilla Public License 2.0. Terms on an executable do not restrict those source rights. Some project documentation linked in the notice is maintained separately in the [project repository](https://github.com/SebastianKater-Wegscheider/Kater). For the corresponding source of a supplied build, see [support](https://player.kater.cloud/support.html).
