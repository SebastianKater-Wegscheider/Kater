# Back from the Apple TV guide

[Issue #163](https://github.com/SebastianKater-Wegscheider/Kater/issues/163) starts with Field 1 HD selected in Live TV. Browse the next guide window, return to the current time, inspect a station without listings, then stay on Field 1 HD until Match Day ends. Back must restore the same row showing Extra Time with a short elapsed bar and Trackside next. Looking ahead never changes the live clock. The task only reads cached listings.

## Before the change

English and German tvOS Simulator journeys shifted the fictional programme boundary to 38 seconds after the launch fixture was created. Both guides showed Extra Time and restored the correct row. Both channel lists still showed Match Day with a nearly full bar and Extra Time next. The list and the separate guide ran 30-second timers starting at different moments.

## FigCraft review before implementation

Start at R00 or R10 in the local editable `design/Guide Return.figcraft`. The two flows use original Apple TV focus studies. Use the Guide action, Later, Earlier, move to Field 2 HD and back, then select the upcoming slot in Present to simulate the clock crossing the boundary. Compare R04 to R05 or R14 to R15 and use Back from a later window and the row without listings. The revised walkthrough exercised 66 links across 20 frames. It corrected the return from a station without listings on either side of the boundary. The Back hotspot represents the remote button. Native UI needs no new controls, progress indicators or strings.

iPhone, iPad and Mac use the embedded guide in `TVGuide.swift` or the portrait list. They do not present this remote layer. CarPlay has no guide grid. Keep the change to the Apple TV clock and preserve the existing focus, search and selection paths.

## Native comparison

| Step | FigCraft | tvOS 27.3 Simulator at 1080p |
| --- | --- | --- |
| Programme changes in the guide | ![R14, Extra Time](previews/guide-return-now.jpg) | ![Extra Time on the focused row](native/guide-return-now.jpg) |
| Back to the selected channel | ![R15, short elapsed bar](previews/guide-return-back.jpg) | ![Extra Time and Trackside](native/guide-return-back.jpg) |

Compare the [previous return](native/guide-return-before.jpg) with the [English return](native/guide-return-english.jpg). The native timeline clips the narrow tail of an expired slot to fit its actual remaining width. Its footer still identifies the full current title. The app keeps the existing dark appearance, system focus treatment and remote Back action.

Run `python3 scripts/check-simulator.py tv --only testRemoteGuideBoundary` on a fresh simulator. The test switches the app between English and German against opposite launch languages. It checks the later schedule, the unchanged live footer, a missing listing, the return focus and the order of the current and upcoming titles in the accessible row. Both languages passed. In both sets of captures the bar reset close to zero immediately after Back. A deterministic Swift test checks the exact boundary, a gap and a station without listings. The tvOS build emitted 806 localisation keys and passed the catalogue check.

This timing correction changes no controls, typography, animations or accessibility grouping. The evidence covers simulator focus and accessible text. It makes no claim about spoken VoiceOver, a physical remote, viewing distance or hardware playback.
