# Reading Privacy before connecting on iPhone

From the first source chooser, read what the selected server receives, check an offline licence and get back without adding an account. Compare the same sheet from Services & Privacy. Policy and support links should be distinguishable from surrounding prose. Do not follow either link in an offline check.

## Starting point

The [existing phone capture](native/iphone-first-source.png) shows a small secondary footer. Setup applies a footnote font, plain button style and secondary foreground around the whole presenter. The Services route uses the regular control. A separate iPad comparison found that a subdued launcher also changed the sheet text, links and Done. Check the phone independently before implementation.

## FigCraft review

Use the local editable file `design/Setup Privacy.figcraft`. The prototype compares the two sheet entrances. Other setup controls and links to online documents are context only. Each reading surface uses a tap on the text area to represent scrolling. The app keeps native scrolling, sheets, navigation and buttons.

| Start | Read | Return |
| --- | --- | --- |
| F00 · German, light | Choose Privacy and read [F03](previews/privacy-setup.png). Scroll to the licences and open Kater · MPL 2.0. | Back retains the scrolled section. Done at either height returns to setup. |
| F09 · English, dark | Open the gear, go to Services & Privacy and check [F15](previews/privacy-services.png). Compare the same route through the licence. | Done restores Services. Back and Done return to the chooser. |
| F18 · Larger German text | Check [F21](previews/privacy-large.png) for a natural wrap and readable text. Repeat from Services. | Both routes have their own dismissal destination. |

FigCraft Present followed all 54 links across the 27 frames. The first pass incorrectly gave Services a Privacy back label. After correction a second pass covered all 54 links. Keep system action colour for the opener, primary reading text and standard type in the sheet. No separate styling for descendants. The study uses editable shapes and text. No local Apple UI kit was present in the checkout.

The iPad chooser is covered in [#118](https://github.com/SebastianKater-Wegscheider/Kater/issues/118). The Mac, Apple TV and legacy interfaces do not use this phone footer. CarPlay has no setup flow.

## Native comparison

On a fresh iPhone 17 Pro simulator running iOS 27.3, the [German setup sheet before the change](native/privacy-setup-before.png) used the same subdued colour for both links and reading text. The smaller size also carried into the sheet. The initial check opened the bundled Kater licence, then failed its return assertion because the test addressed the setup gear behind the sheet. That run supplies starting images only.

The [revised footer](native/privacy-setup-footer.png) removes the footnote font, plain button style and secondary foreground from the Privacy presenter. It keeps the 44-point target, bottom spacing, sheet contents and navigation. The [German sheet](native/privacy-setup-after.png) now wraps the first paragraph across six lines instead of five. Both links are visibly distinct in [English](native/privacy-setup-english.png) and German.

| Sample | German setup before | German and English setup after |
| --- | --- | --- |
| First paragraph | `#8A8A8E` on white, 3.44∶1 | Black on white, 21.00∶1 |
| Policy link | `#8A8A8E` on white, 3.44∶1 | `#0088FF` on white, 3.52∶1 |
| Done | `#909094` on `#F8F7FC`, 2.98∶1 | Black on `#F8F7FC`, 19.70∶1 |

These are screenshot samples. Compare the most common background and the darkest repeated ink colour within each text region using linear sRGB relative luminance. Ignore colours occurring fewer than nine times. Sample the full-resolution image before resizing. At a reference width of 360, the rectangles (left, top, right, bottom) were (30, 313, 332, 402), (30, 177, 200, 202) and (22, 78, 68, 101). The system blue on white still falls below 4.5∶1.

### Simulator results

The local `MobileUITests.SetupPrivacyUITests` probe ran on a fresh iPhone 17 Pro simulator with iOS 27.3. The app built with localization extraction enabled and the catalogue check passed for 879 compiler keys.

- `testOfflineCredits` passed using the corrected iOS method from [#159](https://github.com/SebastianKater-Wegscheider/Kater/issues/159) and the revised footer together. It opened the bundled Kater licence in the German interface and returned to the scrolled credits.
- `testSetupPrivacy` opened the sheet with English selected over German, read the licence, returned to the same section and dismissed to setup. It reached Services & Privacy, then failed to find a tappable opener. Both routes use the same accessibility identifier. The run did not verify the Services sheet, its return or German selected over English.

### Comparing both routes

The follow-up at `2a158eb` selected the Services button by its identifier and localized label. The app code stayed unchanged. On the iPhone 17 Pro simulator with iOS 27.3, `testSetupPrivacy` passed in 112.517 seconds. The check recorded 20 captures. It ran English over German, then German over English. Each time it opened Privacy first from setup and then from Services, opened the bundled licence and returned to the scrolled credits. Done dismissed the sheet to the correct starting screen. Back and Done from Services returned to the chooser.

The [English Services sheet](native/privacy-services-en.png) and [German Services sheet](native/privacy-services-de.png) match the text and action colours of the revised setup sheet. The nested sheet starts slightly lower. Using the same measurement method, the body (30, 339, 332, 423), policy link (30, 188, 200, 211) and Done (22, 86, 68, 109) measured 21.00∶1, 3.52∶1 and 19.70∶1 respectively. The link still needs a contrast review on both routes. The catalogue check covered 1,174 entries, 136 dynamic keys and 879 compiler keys.

Larger text, increased contrast, dark appearance, spoken VoiceOver, reduced motion, hardware and an uncoached walkthrough remain open on iPhone. The checks never followed either online link.
