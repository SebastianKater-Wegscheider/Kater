# Why Kater uses the MPL 2.0

Every release should make it possible to inspect how Kater selects an audio track, what it reports to Jellyfin and how to change that behaviour on a device. This is a commitment in the [manifesto](../MANIFESTO.md).

Kater’s original source code uses the **Mozilla Public License 2.0**. The [licence text](../LICENSE) is unmodified. [NOTICE.md](../NOTICE.md) identifies the covered files and components with separate terms.

## How the licence applies to changes

Consider [audio track selection](../Sources/MediaCore/TrackPreference.swift). A change that improves audio description detection can remain private when used locally. Distribution of a modified application requires making the covered source, including those changes, available to recipients under the MPL 2.0 and explaining how to obtain it. Contributing the change back to Kater is optional.

A separate new file containing no MPL-covered code can have its own licence. The MPL allows commercial use. Keeping Kater free of charge and free of added advertising is a product decision. Rights to the name and [logo](BRANDING.md) are separate.

See [MPL 2.0, particularly sections 1.10, 2.3 and 3.1–3.3](https://www.mozilla.org/en-US/MPL/2.0/) and Mozilla’s [FAQ on distribution](https://www.mozilla.org/en-US/MPL/2.0/FAQ/).

## Before the first distribution

1. Check rights to contributions, imported files and artwork. Preserve existing copyright and licence notices.
2. Identify the exact release revision. Verify its sources, licence, notices and build instructions from a clean checkout. Include a working source link with the build.
3. Document the components actually included on each platform. The [hybrid build](LGPL-BUILD.md) still needs verification of matching dependency sources, library replacement and signing. The [mpv and FFmpeg review](PLAYER-LICENSES.md) covers those components and the intended distribution channel.

The MPL for Kater alone does not establish whether a particular build can be distributed through TestFlight or the App Store. This overview does not replace legal review.
