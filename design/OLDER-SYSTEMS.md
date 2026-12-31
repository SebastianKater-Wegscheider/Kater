# A single launch on older iPhones and iPads

[Issue 91](https://github.com/SebastianKater-Wegscheider/Kater/issues/91) · [Mac and TV controls and updated mobile build checks](OLDER-DISPLAYS.md)

## Task and review before implementation

Start Kater, connect a library or return to an existing one, resume a title, pause and close it. Keep the same account, selected profile and position on the next launch, including after an OS upgrade. No separate compatibility setting or second download. Leave the existing interface on iOS 26 and later in place. The earlier systems should open the [compact flow](IPOD-TOUCH.md) directly. Mac, TV and CarPlay have different window, remote and dashboard requirements and are outside this mobile walkthrough.

Captured the current regular Live TV view on a compact phone and a tablet with the generated lineup, and the standalone compact source picker on a phone. The regular tablet has a sidebar. The compact path retains its existing single stack on both widths. Its file row mentioned an iPod even on a phone. Use device-neutral copy in English and German.

Open the private editable `design/Older systems.figcraft` in Present. Start at **Phone 0 Start** or **Pad 0 Start**. These original task sketches use fictional data. The local 27 kit references describe newer controls. No older Apple components or artwork were imported.

| Frames | Expected outcome |
| --- | --- |
| [0](previews/older-start.png) → 1 → 2 | Expand Media Server, choose Jellyfin, cancel back to setup. |
| 3 → 4 → 3 or 3 → 5 | Simulate offline by selecting Connecting. Retry or cancel. Select the sample account for an empty library and refresh it. |
| 3 → [6](previews/older-home.png) → 7 → [8](previews/older-pause.png) | Select the sample address to complete login. Resume at 18:34, pause, continue or close to the same shelf. |
| 6 → 9 → 10 → 9 | Artwork simulates a relaunch after an OS upgrade. Resume the same title, then return to the current Home. |

In Present, walked both paths including cancellation, failure, retry, empty and populated results, pause, close and the upgrade scenario. Revised the file row and separated the post-upgrade player return from the compact return. The scenario links stand in for system and server events. This verifies destinations only. It cannot establish persistence, performance or assistive technology behaviour.

## Native comparison

| Prototype | Compact launch | Larger text, dark, increased contrast |
| --- | --- | --- |
| ![Setup sketch](previews/older-start.png) | ![German on a phone simulator](previews/older-native.png) | ![Accessible size on a phone simulator](previews/older-accessible.png) |

The simulator keeps the existing source rows, settings, privacy link and system menus. The German description now fits the regular size and names the device generically. At accessibility large the heading wraps and lower rows require scrolling. The current tablet keeps its direct Jellyfin action. The compact tablet, like the phone, uses the media server menu.

On iPhone SE and iPad mini simulators running 27.3, the Debug override exercised the compact path in German and English against the opposite system preference. Both passed opening Jellyfin, cancelling and relaunching the current setup, including its distinct phone and tablet routes. The existing welcome test also passed with English selected and the synthetic playlist available. Its fixed English error assertion fails on a German system on both the base revision and the experiment.

On both simulators, the [loopback test](../docs/OLDER-MOBILE.md#run-on-a-disposable-simulator) imported a fictional M3U channel, opened it, paused, resumed, closed and found it after switching to the current interface and back. The optimized simulator build reopened the saved source on the phone and ignored the Debug override. An early unsigned simulator launch could not read profiles. Keeping local simulator signing enabled resolved it. Explicitly loading the selected framework before finding its Swift entry point fixed launch under XCTest.

Unsigned arm64 Release archives passed the [mobile binary checks](../scripts/check-touch-binaries.py) with AVPlayer alone and with the private iOS 15 player and SMB inputs. Localization extraction passed for both variants. These are compiler and packaging checks. The earlier physical iPod results cover only the standalone app.

Still open are installation and launch on older systems, OS upgrade with a saved account and progress, hybrid playback on hardware, VoiceOver order, reduced motion, broader layout and language coverage, offline recovery and an independent viewer walkthrough. No store availability is implied.
