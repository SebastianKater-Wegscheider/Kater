# Kater’s visual identity

![White Kater cat mark and wordmark on graphite](images/kater.png)

**Kater** means *tomcat* in German. The ears make the silhouette recognisable on a crowded Home Screen. The play button is cut out of the mark so the background shows through.

## The banner

The banner centres the cat and wordmark in off-white (`#FAFAFA`) on graphite (`#111111`). Keep the space around them clear of imagery, captions and playback controls.

## Sharing Kater

Describe Kater as an independent open-source player for personal media and authorised live TV. It supplies no playable channels, films, accounts or subscriptions. Name the build shown. Identify sample titles as fictional and distinguish source availability from a TestFlight invitation or store release. Avoid claims of partner endorsement, free access to paid programming or unrestricted copying.

Share the project link. For separate publication of artwork or screenshots, [contact the publisher](https://player.kater.cloud/support.html) with the image and proposed use. Keep the [mock-up restrictions](../design/previews/README.md) with any permitted previews. The source licence does not grant trademark, artwork or programme rights.

The project’s [1280 × 640 social preview](images/kater-social.png) illustrates playback continuity. It pairs the [Apple TV](images/apple-tv-home.jpg) and [iPhone](images/iphone-home.jpg) screens so viewers can see the same episode ready to resume on both devices.

## Using the artwork

- Write **Kater** in running text. Keep the cat and its play cutout together. Use the icon in square spaces and the full banner where the name fits.
- Edit the [SVG](images/kater.svg) and render the [PNG](images/kater.png) to keep the lettering consistent across repository viewers. Run `rsvg-convert -w 2160 docs/images/kater.svg -o docs/images/kater.png` from the repository root on a Mac with Helvetica Neue and librsvg.
- A fork should be easy to tell apart from the original. A distinct name, icon and bundle identifier help identify a fork. The project description can credit Kater. See the [source and trademark notice](../NOTICE.md).

## Screenshots

[![Kater on Apple TV with the Kater sidebar and a fictional channel list](images/apple-tv-live.jpg)](images/apple-tv-live.jpg)

The [README](../README.md) and [guide](GUIDE.md) show an isolated preview build on Mac and in Apple’s simulators. The library uses fictional titles and the guide uses the app’s sample schedule. [Playback checks](PLAYBACK.md) document the test results.

Give each fictional title a distinct black-and-white geometric pattern. Use the same pattern on the poster and backdrop so the title stays recognisable across devices. Keep the left side of the backdrop dark for text and playback controls. Use the app’s own colours for focus, progress and live status.

For a new set, use an isolated build with a fictional library. Keep the episode, progress, language and artwork consistent across screens. Capture the window or simulator directly. Check every frame for server addresses, accounts, private titles and third-party artwork before sharing it.

## App icon

<img src="../Config/Kater.png" width="100" alt="Kater app icon with a triangular play cutout">

[Config/Kater.icon](../Config/Kater.icon) is the Icon Composer document for iPhone, iPad and Mac. Its [vector artwork](../Config/Kater.icon/Assets/Kater.svg) defines the silhouette, transparent play cutout and diagonal graphite gradient. Icon Composer applies a silver gradient in dark mode and controls the highlight and shadow in both appearances. Clear and tinted appearances use the system glass treatment.

After editing the SVG, run `swift scripts/icon.swift` from the repository root to regenerate the Apple TV Home and Store layers and both Top Shelf sizes. To refresh the icon preview and test image with the selected Xcode installation, run

```sh
developer="${DEVELOPER_DIR:-$(xcode-select -p)}"
"$developer/../Applications/Icon Composer.app/Contents/Executables/ictool" Config/Kater.icon \
  --export-image --output-file Config/Kater.png --platform iOS --rendition Default --width 256 --height 256 --scale 1
```
