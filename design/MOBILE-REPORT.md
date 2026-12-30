# Reading and copying a playback report on iPhone and iPad

## What the viewer needs

Open Playback Report from Sources with no current player or from the failed file in the player. Read what the report contains and where it goes. Copy only on request, see the confirmation and use Done to return to the same screen. Closing the sheet without copying must work at any point. Preserve the local-only copy, its five-minute expiry and the diagnostic text, including the language used for support.

## Before the change

At `88ad3e5` the German report on an iPhone 17 Pro simulator with English system language showed two problems. In [Settings](native/mobile-report-settings-before.png) white lettering on blue measured 3.57 to 1 and the first explanation measured 3.44 to 1 on white. In the [failed player](native/mobile-report-player-before.png) light text inherited from the dark player appeared on a white sheet. The first explanation measured 1.11 to 1. The audit flagged both actions and the German advice. The last words were visible even where the audit suspected clipping.

## Design review

The editable local file is `design/Mobile Playback Report.figcraft`. The schematic frames use original editable shapes and text. No Apple UI kit was present in the working files. The settings flow starts at Sources. The failed file flow starts after access to the fictional Hill.mp4 was denied. Surrounding controls give context. The linked actions cover the report, copying, scrolling and leaving the sheet.

| Layout | English starts, Sources and player | German starts, Sources and player |
| --- | --- | --- |
| iPhone | R00, R03 | R06, R09 |
| Compact iPhone with larger text | R12, R17 | R22, R27 |
| iPad | R32, R35 | R38, R41 |
| Narrow iPad with larger text | R44, R49 | R54, R59 |

The first draft used an English access warning in the German entry. The revised wording follows the file error. After comparing the native failure with the first walkthrough, I changed the player path to carry its dark appearance through the whole sheet. Settings follows its presenter. Match text and background in the same appearance. Keep the system toolbar and native action, use the primary text colour for explanations and an inverse label for the filled button. Keep the document symbol before copying and the checkmark with Copied afterward. The action stays in the scroll view. No new alert, network request or permission is needed.

[Idle report on iPad](previews/mobile-report-idle.png) · [Player error](previews/mobile-report-player.png) · [Copy](previews/mobile-report-action.png) · [Confirmation](previews/mobile-report-confirmation.png)

Apple TV uses a separate focusable report. Mac uses a separate window. CarPlay has no report sheet. The iOS 15 compatibility build shares this button and keeps its native bordered style.

FigCraft Present followed all 112 links in the 64 frames on both walkthroughs. The second pass covered the revised player appearance before the interface change.

## Simulator comparison

The review used synthetic data in disposable iOS 27.3 simulators. Each launch selected the other language for the system. The native report uses the standard navigation bar and button shape. The label grows vertically with the text size. The diagnostic card uses a system background that adapts with the sheet. A translucent fill in an earlier revision gave little contrast margin at the largest size.

| Task | FigCraft | Running app |
| --- | --- | --- |
| Read an idle report from Sources | [Idle](previews/mobile-report-idle.png) | [iPhone in German](native/mobile-report-settings.png) and [iPad in English](native/mobile-report-ipad.png) |
| Open a report after playback fails | [Player](previews/mobile-report-player.png) | [iPhone in German](native/mobile-report-player.png) |
| Confirm the copy and leave the sheet | [Copied](previews/mobile-report-confirmation.png) | [iPhone in German](native/mobile-report-confirmation.png) and [iPad in English](native/mobile-report-ipad-player.png) |
| Scroll to the action at maximum text size | [Action](previews/mobile-report-action.png) | [Two-line action](native/mobile-report-large.png) and [confirmation](native/mobile-report-large-confirmation.png) |

### Reading the audit

Using the darkest and lightest recurring pixels inside the relevant text and fill gives an approximate contrast ratio. These samples describe the rendered screenshots. They do not measure every pixel or every system appearance.

| iPhone 17 Pro, German | Before | Revised |
| --- | --- | --- |
| Sources, privacy explanation | 3.44 to 1 | 21 to 1 |
| Sources, Copy Report | 3.57 to 1 | 21 to 1 |
| Failed player, privacy explanation | 1.11 to 1 | 17.01 to 1 |
| Failed player, Copy Report and Copied | — | 17.01 to 1 |

XCTest still reported contrast on some navigation titles and Done buttons. In the German dark player, the sampled title was 17.01 to 1 and Done was 11.70 to 1. The text clipping warnings included German advice at standard size and the German privacy statement at maximum size. The screenshots showed the ends of the sentences. Review the [original](native/mobile-report-player-before.png) next to the [revised sheet](native/mobile-report-player.png). The diagnostic text on the small dark phone with increased contrast measured 12.06 to 1. The support report keeps its original wording in both interface languages.

### Interaction checks

A separate simulator harness checked both entry points. It found the localized report and action by accessibility label, scrolled when needed, copied once, found the localized confirmation and used the native Done button. Closing restored the failed player or the Sources list. At large text sizes the list needed another scroll to reach the report row. An initial test assumed that row would be onscreen. The repeat checked the return destination and then scrolled to the row.

The iPhone 17 Pro, iPad Pro 11-inch and iPhone SE (third generation) completed both routes in German and English. The SE used dark appearance, increased contrast and the largest accessibility text. The English iPhone audit also flagged clipping in the diagnostic card. Its final line remained visible in the capture.

The regression in `testRejectedPlayback` repeats the file failure, copy, confirmation and return in both languages alongside the other five failure cases. It passed on iPhone in 166.7 seconds. A screenshot request timed out on the first full iPad run under load. A fresh standalone repeat passed in 152.4 seconds. The tests never read the host clipboard. The system pasteboard options still request a local-only copy with a 300-second expiry. The test verifies the confirmation. Expiry timing was not measured.

### Narrow iPad study

For [R54 and R59](native/mobile-report-narrow-top.png) the test build constrained the report to 350 points inside an iPad sheet. It set compact horizontal size and requested reduced motion in the SwiftUI environment. The simulator used the largest accessibility text, increased contrast and dark appearance. This models a narrow content area in a fixed window. The German run dismissed the report before copying, reopened it and checked the [wrapped action](native/mobile-report-narrow-action.png), confirmation and both return paths. The audit flagged the diagnostic card while scrolled to the bottom. A visible sample of its first line at the top measured 12.06 to 1. The wrapped label measured 15.49 to 1.

The English repeat also passed both routes. In the first Sources capture only the top of Copy Report was visible. XCTest already accepted a tap and flagged its contrast. The corresponding fully visible action in the player measured 15.49 to 1. Opening the report, cancelling it, reopening it and copying took 69.0 seconds across both German routes and 67.7 seconds in English.

With one extra scroll before the audit, the [entire English action](native/mobile-report-narrow-english.png) was visible. The 70.9-second repeat passed both routes. The warning on Copy Report disappeared. The audit still flagged Done, the diagnostic card and some advice. The visible advice and Copy Report label both sampled at 15.49 to 1.

Spoken VoiceOver, hardware keyboard operation, an adjustable iPad window, an iOS 15 runtime and an uncoached walkthrough remain unobserved. All media and sessions were simulated. No live credentials were used.
