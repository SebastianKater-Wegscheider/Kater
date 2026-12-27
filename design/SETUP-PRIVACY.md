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

Open pending independent phone captures in both languages and larger text. Check the sheet from both routes, including Done, distinct links, body size and foreground contrast. Hardware, spoken VoiceOver and an uncoached walkthrough remain unverified.
