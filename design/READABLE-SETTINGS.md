# Read the selected playback preferences

The task in [#168](https://github.com/SebastianKater-Wegscheider/Kater/issues/168) starts at Profiles & Settings. Open Playback and read the countdown, subtitles and player without opening a menu. Change each value, dismiss a menu without committing another choice, restore the original and return. Open Privacy from Services and the Playback Report from Sources. Read the heading and use Done to return to the correct page.

## Review before implementation

On the third-generation iPhone SE simulator at the largest accessibility text size, German values showed a middle ellipsis. Wiedergabebericht and Datenschutz in Kater ended in an ellipsis. The navigation and dismissal paths still worked. I also ran the English baseline on iPad. After reviewing the product principles, walkthroughs and builds 20–39, I walked the editable local `Readable Settings Values.figcraft` in Present. All 588 links reached their expected destination across 216 frames. The original study elements use fictional settings and no Apple kit assets.

| Starts | German default / largest | English default / largest |
| --- | --- | --- |
| iPhone | 00 / 18 | 36 / 54 |
| Narrow iPad | 72 / 90 | 108 / 126 |
| Wide iPad | 144 / 162 | 180 / 198 |

The study shows representative choices, including Cancel for tapping outside the native menu. It does not change player defaults, language codes or playback behaviour. A two-line label with a wrapping value is preferable to a middle ellipsis. Keep native menus, selection marks and accessibility actions. Name the control and expose its value separately. Keep the report and privacy headings inline beside Done. Selection and dismissal are local, with no background operation, connection requirement or destructive step. Mac and Apple TV retain their native pickers. CarPlay has no corresponding page.

## Second review after the first native pass

The light appearance audit reported low contrast on selected values. The first native Automatic sample was 3.44 to 1 on white. In the reviewed R11 player frame it was 5.92 to 1. Use the same adaptive detail color as the iPhone guide for the value and indicator. R03 and R21 have one Autoplay heading. The native form repeated that same heading below the navigation bar and broke it into three lines at the largest size. Keep only the navigation title on iOS. Mac and Apple TV keep their section headers. The original Present routes and menus cover both adjustments.

## Native comparison

| Task | FigCraft | Simulator |
| --- | --- | --- |
| Read the countdown without a duplicate heading | [R03](previews/selected-countdown.jpg) | [Initial pass](native/selected-initial.jpg) · [Final](native/selected-countdown.jpg) |
| Read the selected player in English | [R47](previews/selected-player.jpg) | [Light appearance](native/selected-player.jpg) |
| Read the selected subtitle on iPhone SE | [R25](previews/selected-phone.jpg) | [Before](native/selected-before.jpg) · [After](native/selected-phone.jpg) |
| Read the same value at 390 points on iPad | [R97](previews/selected-narrow.jpg) | [German](native/selected-narrow.jpg) |
| Use the standard iPad sheet | [R205](previews/selected-wide.jpg) | [English](native/selected-wide.jpg) |

The two-line menu label lets the value wrap without shrinking the text. In a narrow iPad sheet, Jellyfin-Standard breaks at the hyphen and both words remain readable. The [report](native/selected-report.jpg) and [privacy](native/selected-privacy.jpg) headings fit beside Done.

On the light iPhone SE at the default size, the solid glyphs in the German countdown, [subtitle default](native/selected-light.jpg) and English player value went from RGB (138, 138, 142) to (71, 71, 71) on white. Relative luminance contrast rose from 3.44 to 9.29 to 1 in the original PNGs. The repeated audit no longer flagged these selected values. The native iOS menu remains responsible for the choices and checkmark. The visible text and the accessibility value come from the same item.

An accessibility audit also warned about Done in both sheets. The original German screenshots measured 19.70 to 1 in Privacy and 20.65 to 1 in Playback Report, including solid black title pixels. The separate Copy Report button measured only 3.57 to 1. [#174](https://github.com/SebastianKater-Wegscheider/Kater/issues/174) tracks that control and the explanatory copy. The audit also flagged secondary section text and potential clipping at larger sizes. These checks do not certify every item in Settings.

In the dark, high-contrast iPhone SE capture, the selected German subtitle value measured 9.75 to 1. Samples within the white Done labels and their backgrounds were 16.47 to 1 for Privacy and 16.48 to 1 for Playback Report. The two titles fit beside the buttons. The clipping warning on “Deine Verbindungen” refers to the section heading at the bottom of the scrolling Privacy form. [#142](https://github.com/SebastianKater-Wegscheider/Kater/issues/142) tracks the presentation from setup.

## Simulator checks

The private comparison harness used the same controls on iOS 27.3. All 12 combinations passed. Each used the opposite launch language.

| Simulator layout | Light, default type | Dark, largest type and increased contrast |
| --- | --- | --- |
| iPhone SE (3rd generation) | German and English | German and English |
| iPad Pro 11-inch, settings constrained to 390 points | German and English | German and English |
| iPad Pro 11-inch, standard sheet | German and English | German and English |

Each run dismissed the countdown menu without changing it, then changed, reopened and restored all three selections. The accessibility hierarchy presented each control name with its selected value, in order from Countdown to Still Watching, Audio to Subtitles and Player to Server Transcoding. Privacy and Playback Report each returned to their own opener with Done. The diagnostic audit recorded warnings separately. It did not flag any of the three selected values.

A separate iPad run changed the width while each German page was open. The normally 548-point-wide rows shrank by more than 40 points when the Settings content switched to 390 points. Each kept its selection, stayed reachable and returned to 548 points when the constraint was removed. The harness changes the sheet content and size class. It does not drag an iPadOS window. Nested sheets still use native presentation.

A second private iPhone SE run set and read back Reduce Motion in the SwiftUI environment of the settings view. It changed Stop After, Still Watching, Audio, Server Transcoding and Streaming Quality, reopened their pages and restored the defaults. The quality row appeared with When Needed, retained 8 Mbps after returning and disappeared when transcoding was turned off. This covers the remaining menus that share the new label. The system motion setting was unchanged.

The measurements describe simulator screenshots and the ordered elements describe XCTest observations. Spoken VoiceOver, physical input and an uncoached walkthrough remain unobserved.
