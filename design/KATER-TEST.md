# Choosing Kater Test

Start from the Home Screen, Dock or app list. Select the orange icon with three dots and the name **Kater Test**. Opening it should leave the main app and its library untouched. Return to the launcher and choose **Kater** to get back to the original library.

Before implementation, reviewed [W00 and the compiled iPhone icon](IPHONE-FIRST-SOURCE.md#native-build-and-device) and the existing [TV artwork](../scripts/icon.swift). The local copy on Apple TV still used the regular icon and name. The Mac development app also had the regular name.

In the local editable `design/Kater Test devices.figcraft`, start at 01 iPhone, 02 iPad, 03 Mac or 04 Apple TV. Each has a pair of launch targets and a return path. FigCraft Present opened all twelve frames. The exported prototype passed all sixteen links. The library labels represent destinations, not additional app screens. There are no new controls or CarPlay scenes. An installation error belongs in the developer command.

| Mac | Apple TV |
| --- | --- |
| ![Separate orange application in the Mac launcher](previews/test-devices-mac.png) | ![Two wide icons with dots under the test mark](previews/test-devices-tv.png) |

Reuse the existing Icon Composer test design on the square platforms and place the mark and dots on a separate foreground layer for TV parallax. Use the same product name in English and German. The original shapes and names distinguish the apps when colour is unavailable.

## Native comparison

| Mac, compiled icon | Apple TV, generated layers composited at rest |
| --- | --- |
| ![Mac test icon](previews/test-native-mac.png) | ![TV test icon](previews/test-native-tv.png) |

The Mac system mask adds a rim. The wide TV mark keeps the three dots clear of the head and the orange background on its own layer. The iPhone icon still matches [the existing comparison](previews/iphone-test-icon.png). These are artwork checks. No system Home Screen captures or personal libraries are published.

Local development build 0.1.2 (46) included the pending TV work. Verified an iPhone upgrade and fresh installs on Apple TV and Mac. Each launched as a separate process. The previous iPhone preferences file survived the upgrade, even though its container path changed. Checked the regular app identities and versions before and after each installation. The existing Mac executable also retained its checksum.

The product name is identical in German and English. Compiler localisation checks passed on all three targets. No in-app screens, text, focus order, playback or navigation changed. Physical iPad, tinted and increased-contrast launcher appearances, VoiceOver announcements and remote focus on the system Home Screen remain unobserved. No viewer study or simulator observation is claimed.
