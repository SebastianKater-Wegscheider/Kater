# Kater’s visual identity

![Kater beside a canoe on North Lake at sunset.](images/kater.png)

**Kater** means *tomcat* in German. The ears make the silhouette recognisable on a crowded Home Screen. The play button is cut out of the mark so the background shows through.

## The banner

The sunset over the lake comes from *North Lake*, the fictional series in our screenshots. The progress bar picks up the warm light on the water. It echoes the bars under unfinished films and episodes on Home.

## Using the artwork

- Write **Kater** in running text. Keep the cat and its play cutout together. Use the icon for a square space and the wide illustration when there is room for the name and landscape.
- The [banner source](images/kater.svg) uses midnight blue `#101C30` behind the wordmark. The playhead uses peach `#FFB08A`. The [PNG](images/kater.png) keeps the lettering consistent across repository viewers. To render it with librsvg on Mac, run `rsvg-convert -w 2160 docs/images/kater.svg -o docs/images/kater.png` from the repository root.
- A fork should be easy to tell apart from the original. We suggest choosing a distinct name, icon and bundle identifier, and crediting Kater in the project description. See the [source and trademark notice](../NOTICE.md).

## Screenshots

[![Kater on Apple TV with the cat and wordmark above the three source choices](images/apple-tv-welcome.jpg)](images/apple-tv-welcome.jpg)

The [README](../README.md) and [guide](GUIDE.md) show running Kater views with fictional titles and purpose-made artwork. The screenshots come from an isolated preview build running on Mac and in Apple’s simulators. The guide uses the app’s sample schedule. These images illustrate the interface. [Playback checks](PLAYBACK.md) record what we have tested.

For a new set, use an isolated build with a fictional library. Keep the episode, progress, language and artwork consistent across screens. Capture the window or simulator directly. Check every frame for server addresses, accounts, private titles and third-party artwork before sharing it.

## App icon

<img src="../Config/Kater.png" width="100" alt="Kater app icon with a triangular play cutout">

[Config/Kater.icon](../Config/Kater.icon) is the Icon Composer document for iPhone, iPad and Mac. Its [vector artwork](../Config/Kater.icon/Assets/Kater.svg) defines the silhouette, transparent play cutout and diagonal graphite gradient. Icon Composer applies a silver gradient in dark mode and controls the highlight and shadow in both appearances. Clear and tinted appearances use the system glass treatment. The welcome screen uses the SVG as a template image.

After editing the SVG, run `swift scripts/icon.swift` from the repository root to regenerate the Apple TV Home and Store layers and both Top Shelf sizes. To refresh the icon preview and test image with the selected Xcode installation, run

```sh
developer="${DEVELOPER_DIR:-$(xcode-select -p)}"
"$developer/../Applications/Icon Composer.app/Contents/Executables/ictool" Config/Kater.icon \
  --export-image --output-file Config/Kater.png --platform iOS --rendition Default --width 256 --height 256 --scale 1
```
