# Kater · source code and credits

## Kater source code

`SPDX-License-Identifier: MPL-2.0`

> This Source Code Form is subject to the terms of the Mozilla Public
> License, v. 2.0. If a copy of the MPL was not distributed with this
> file, You can obtain one at http://mozilla.org/MPL/2.0/.

This notice covers Kater’s original source code in [Sources](Sources/), [Tests](Tests/) and [scripts](scripts/), the app configuration in [Config](Config/), [Package.swift](Package.swift) and the project specifications [project.yml](project.yml), [testflight.yml](testflight.yml) and [testflight-lgpl.yml](testflight-lgpl.yml). The full terms are in [LICENSE](LICENSE). Keep this notice and the applicable licence texts with the source.

## Playback components

Each dependency keeps its own terms. The components depend on the selected build.

- **Development** uses the [MPVUI Swift wrapper](https://github.com/LePips/MPVUI/tree/0.11.0) under MIT. Its [package manifest](https://github.com/LePips/MPVUI/blob/0.11.0/Package.swift) selects a separate `Libmpv-GPL` binary.
- **SMB support** in the development and hybrid builds uses the dynamic libsmb2 product from [SwiftSMB 5.3.0](https://github.com/RuiNelson/SwiftSMB/tree/v5.3.0). [Build 36](docs/BUILD-36.md#packaging-and-acceptance) describes pinned sources, build instructions and the included third-party texts. The loopback server used for testing is a separate process and is excluded from app builds.
- **AVPlayer only** uses [Apple’s media frameworks](testflight.yml) without bundling mpv or FFmpeg.
- **Local hybrid** uses the [custom mpv and FFmpeg build](docs/LGPL-BUILD.md). The [MPVUI build modifications](scripts/lgpl/README.md), including the patch and upstream licence texts, are governed by the terms documented there. The libraries, their dependencies and their respective notices remain separate from the Kater code.

The [distribution review](docs/PLAYER-LICENSES.md) records the remaining work for binary releases. This file is a source notice. Each distributed build needs the notices and corresponding source materials for the components it actually contains.

## Audiobookshelf interoperability

The [Swift client](Sources/MediaCore/Audiobookshelf.swift) and [local HTTP fixture](scripts/audiobookshelf-fixture.py) are original Kater code covered by the source notice above. They implement the [Audiobookshelf HTTP protocol](https://api.audiobookshelf.org/) and [mobile token exchange](https://github.com/advplyr/audiobookshelf/discussions/4460). The [Audiobookshelf server](https://github.com/advplyr/audiobookshelf) runs separately under its own licence. This integration bundles no upstream code, client SDK, logos, media or additional player binaries. It uses Foundation, Keychain and AVFoundation in the iPhone app.

## Design templates and service marks

Apple template elements in these previews may only be used within UI mock-ups for eligible Apple platforms. Do not extract, reuse or redistribute individual elements. Keep this restriction with the previews and inform every recipient. See the [Apple Design Resources licence, section 2](https://developer.apple.com/support/downloads/terms/apple-design-resources/Apple-Design-Resources-License-20230621-English.pdf#page=2).

The [TMDB logo](Config/Brand.xcassets/TMDB.imageset/TMDB.svg) is a third-party service mark subject to its [attribution rules](https://www.themoviedb.org/about/logos-attribution). The app shows provider credits in Privacy in Kater. The [review for build 40](docs/LICENSE-REVIEW-40.md) records the source evidence, attributions and remaining distribution questions.

Kater uses Trakt but is not endorsed or certified by Trakt.

This product uses TMDB and the TMDB APIs but is not endorsed, certified, or otherwise approved by TMDB.

Use of the [TMDB API](https://www.themoviedb.org/api-terms-of-use) and [Trakt](https://developer.trakt.tv/docs/api-use-policy) is subject to their own terms. A source licence does not grant service access.

## Name, artwork and media

The source notice above covers code and configuration. It grants no rights to the Kater name or logo as trademarks. See [Kater’s visual identity](docs/BRANDING.md) for the icon, illustrations and screenshots. Artwork, design resources, third-party marks and media are outside the scope of this code notice. Kater supplies no media catalogue, channel subscription or access to a provider.
