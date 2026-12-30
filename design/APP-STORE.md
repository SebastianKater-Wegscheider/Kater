# Finding Kater in the App Store

A visitor wants to install Kater from the [website](https://player.kater.cloud/) or the [README](../README.md). Previously the primary action opened a [beta message](store/beta.png) with a link to Apple’s TestFlight app. The visitor had to leave without reaching Kater.

## Walkthrough before implementation

Open the local `design/App Store links.figcraft` in Present. The frames isolate the changed web content. They use original text and shapes. The destination stands in for Apple’s product page.

| Start | Task | Expected result |
| --- | --- | --- |
| 01 · Compact web and 02 · Wide web | Identify the supported devices and follow the first link. | Reach 06 · Apple destination in one action. Back returns to the starting page. GitHub remains a separate choice. |
| 03 · FAQ and footer | Try the download links and look up the source. | Both download links reach 06. Source information leads to 04 · Support. |
| 04 · Support and 05 · README | Find the English or German link on Support or the first download in the README. | Reach the same product. Return to the referring page. |
| 07 · Offline from home | Go back or retry after reconnecting. | Return to the site or reach 06. The browser handles navigation errors. |

The compact action reached frame 06 in FigCraft Present. The interactive FigCraft export passed all 15 links, including Back from each destination, the GitHub path and both offline choices. Put GitHub below the longer download link on compact screens. Use a standard HTML link so keyboard activation, browser history and navigation without scripts work. Keep the old FAQ fragment for bookmarks.

On 23 December 2026 Apple listed [Kater](https://apps.apple.com/app/id6850197414) for iPhone and iPad from OS 26. The [German](https://apps.apple.com/de/app/kater/id6850197414) and [US](https://apps.apple.com/us/app/kater-media-player/id6850197414) names differ. Link by product ID without fixing the storefront. Label Mac and Apple TV screenshots as development previews. [Release verification](https://github.com/SebastianKater-Wegscheider/Kater/issues/2) tracks the shipped builds separately.

## Browser comparison

The [previous compact layout](store/before.png) kept both actions on one line. The new label wraps onto two lines at enlarged text sizes. Its arrow stays beside it. The site keeps the existing typography and background.

| FigCraft | Browser |
| --- | --- |
| ![Compact study with GitHub below the primary link](store/compact.png) | ![Download followed by GitHub at 390 pixels](store/phone.png) |
| ![Wide study with both links in one row](store/wide.png) | ![Download followed by GitHub at 1280 pixels](store/desktop.png) |

- Chromium and WebKit kept the download in bounds at eleven widths from 320 to 1440 CSS pixels. Checked the primary and secondary links in both keyboard directions, using Option-Tab for links in WebKit. The screenshot tour still opens, changes slides and closes. The old FAQ bookmark reaches the download question. Both languages on Support point to Kater.
- Chromium reached the live product by pressing Enter and by tapping with JavaScript off. Back returned to the site. On a reload the browser focused the document. The site does not override history or focus. Also checked enlarged text at 320 pixels, light and dark browser preferences, increased contrast and reduced motion.
- GitHub rendered the English README download as a direct link. The website and README use the same product ID. No Apple UI kit assets, native controls, app strings, TV remote actions or CarPlay screens change. These are browser checks. Physical installation, VoiceOver and an uncoached viewer session were not tested.

## Apple TV availability

The [previous page](store/phone.png) names only iPhone and iPad. A visitor with an Apple TV should see whether they can download Kater before following the Store link. Keep the download first, put the system requirements in the FAQ and README, and keep the native Mac build instructions separate. The screenshot tour can show development builds without implying that their features have shipped.

In the local `design/Apple TV availability.figcraft`, start at **1 · Compact** or **2 · Wide**. Follow the download to **6 · Store destination** and go back. Check **3 · Devices and FAQ** and **4 · README** for the same destination. In **5 · Offline**, retry or go back to Kater. The destination represents the product link only. FigCraft Present opened all five starts. The interactive export passed all 11 forward links and the return paths. There is no new interaction or native app change.

| FigCraft copy study | Browser |
| --- | --- |
| ![Compact download and devices](store/tv-compact.png) | ![Updated introduction at 390 pixels](store/tv-phone.png) |
| ![Wide download and devices](store/tv-wide.png) | ![Updated introduction at 1280 pixels](store/tv-desktop.png) |

Compared with the earlier [compact](store/phone.png) and [wide](store/desktop.png) pages, the actions stay in the same order. Chromium and WebKit kept the copy in bounds at 11 widths from 320 to 1440 pixels. Checked forward and reverse keyboard navigation, the Apple TV screenshot and return, the FAQ bookmark, the English and German Support links and the primary link with scripts off. GitHub rendered the README link with the same product ID. No app strings, native screens or remote actions change. These browser checks do not verify device installation, VoiceOver or an uncoached walkthrough.
