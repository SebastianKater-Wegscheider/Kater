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

At this stage larger text, increased contrast, dark appearance, spoken VoiceOver, reduced motion, hardware and an uncoached walkthrough remained open on iPhone. The checks never followed either online link.

## Link contrast review

The second native comparison exposed a gap between the study and the system link tint. Before adjusting the two links, I repeated the Present walkthrough of `Setup Privacy.figcraft`. All 54 links passed. F03 and F06 use `#0064D4` on the light card. F12 and F15 use `#6AB2FF` on the dark card. F21 and F24 keep the same contrast at larger sizes. The iPad uses the same Links section in a sheet. The [iPad study](https://github.com/SebastianKater-Wegscheider/Kater/pull/140) follows I00 to I24 and back. Its chooser remains a separate change.

Use those colours on the two native links on iPhone and iPad. Keep the system treatment of Done and the surrounding text, the localized destinations and the existing accessibility identifiers. Leave other platforms unchanged. Check the link labels in the sheet, open only the bundled licence and verify that the viewer can get back to the original screen.

### Section labels

The second contrast pass measured 5.57 to 1 for both links on white. The system section header “Your connections” still measured 3.29 to 1 on the grouped background from both entry points. The existing study uses a stronger neutral for these labels. F03 and F04 show the same treatment at the top and the licence section. F12, F13, F21 and F22 cover the dark and enlarged versions. Apply that treatment to the five section titles in this sheet. Preserve native section semantics, font, spacing and wrapping. Let increased contrast use the system label colour.

### Final simulator comparison

The repeat used synthetic sources, opposite app and launch languages and iOS 27.3. The phone opened Privacy first from setup and then from Services. The iPad checked the shared sheet from Services. The larger phone and iPad opened the bundled licence, returned to the scrolled section, used Done and returned to the chooser. The compact phone scrolled from the links into the first paragraph, then used Done. Both links were located by their accessibility identifiers. The checks stayed inside the app.

| Capture | Time for the run | Result |
| --- | --- | --- |
| [German setup](native/privacy-contrast-phone-de.png) | 56.5 seconds | Both links measured 5.57 to 1 on white. The first section title measured 5.35 to 1. |
| [English Services](native/privacy-contrast-services-en.png) | 54.2 seconds | Both routes passed, including returning from the licence. |
| [iPhone SE, German](native/privacy-contrast-large-de.png) | 47.3 seconds | The two links wrapped at the largest text size. Dark appearance with increased contrast measured 5.41 to 1 for the links and 15.49 to 1 for the section title. |
| [iPad Pro 11-inch, English](native/privacy-contrast-pad-en.png) | 35.7 seconds | The policy link measured 5.57 to 1 and the section title measured 5.35 to 1. |

The audit no longer raised contrast warnings for the two links or the first section title. It flagged Done, parts of paragraphs near the scroll boundary and possible clipping in the German header and Plex paragraph. The light German capture showed the end of the paragraph, both words of the header and a Done label measuring 19.70 to 1. The compact capture shows the heading on two lines. These are samples of the rendered controls. Spoken order, reduced motion, uncoached use and hardware remain unverified.
