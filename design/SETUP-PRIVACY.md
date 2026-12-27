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

The phone change removes the footnote font, plain button style and secondary foreground from the Privacy presenter. It keeps the 44-point target, bottom spacing, sheet contents and navigation. Repeat from setup and Services in English with a German system language, then in German with an English system language.

| Sample | German setup before |
| --- | --- |
| First paragraph | `#8A8A8E` on white, 3.44∶1 |
| Policy link | `#8A8A8E` on white, 3.44∶1 |
| Done | `#909094` on `#F8F7FC`, 2.98∶1 |

These are screenshot samples. Compare the most common background and the darkest repeated ink colour within each text region using linear sRGB relative luminance. Ignore colours occurring fewer than nine times. Sample the full-resolution image before resizing. At a reference width of 360, the original rectangles (left, top, right, bottom) were (30, 313, 332, 402), (30, 177, 200, 202) and (22, 78, 68, 101).

Both post-change routes, larger text, dark appearance, spoken VoiceOver, hardware and an uncoached walkthrough remain unverified.
