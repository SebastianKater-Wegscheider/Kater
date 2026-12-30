# Filtering channels below the picture

**Open review for [#63](https://github.com/SebastianKater-Wegscheider/Kater/issues/63) and [#34](https://github.com/SebastianKater-Wegscheider/Kater/issues/34).** See the [preview restrictions](README.md#design-sources-and-limits).

## Before implementation

In the [previous player](native/live35-pause.png), a viewer watching Field One could browse channels both above and below the video. The compact simulator also showed inward arrows when offering to enter full screen. Keep one list in portrait and point the arrows towards the intended size. On a paused match, choose Travel, find Alpine, switch once and return to Live TV. Changing a filter must keep the station, pause state, guide scope and stepping order intact. Clear filters without leaving the player.

Start at **00 Live TV** or **01 Field One** in the local editable `design/Portrait groups.figcraft`. These [player](previews/iphone-portrait-groups.png) and [group menu](previews/iphone-portrait-menu.png) previews use original schematic controls and fictional listings. The system menu, text input and playback in the walkthrough are simulated. The Apple template library was unavailable locally.

The linked Present walkthrough covered 36 transitions before implementation.

| Frames | Decision |
| --- | --- |
| 00 → 01 ↔ 12, 01 ↔ 02 | Keep Pause and the picture above a labelled group menu. Dismiss without tuning. |
| 02 → 03 → 04 → 07 → 03 | Selecting Travel only narrows the rows. Opening Alpine can fail. Keep the list available for another choice. |
| 03 → 04 → 05 ↔ 10 | Change only on a row tap. Preserve the selection and group on return from full screen. |
| 01 → 08 → 09 → 11 | Find City News even without programme data. Return to the guide. |
| 03 → 06 → 01, 05 → 14 → 13 | Combine favourites with a group, recover from no matches and keep station actions on a long press. |

Use native controls with separate touch targets. Only the single live picture on iPhone has room for this list. Keep the full browser in landscape and on iPad, and keep episodes, replay and two-picture controls separate. Mac, Apple TV, iPod touch and CarPlay use other players or controls.

## Native comparison

The native captures and run logs stay local. The previews above are original FigCraft drawings created for this review. They use no Apple kit elements or provider media. The running app used the loopback test pattern, two fictional groups and a station without listings.

| Task | Earlier player | Native comparison with the frames |
| --- | --- | --- |
| Pause and browse | Two ways to open a list and inward arrows in portrait | One list below the transport. The system also provides a route button when available. The double arrow expands in portrait and contracts in landscape. |
| Choose a group | The sheet offered a favourites toggle and search | A native picker marks the chosen group. Tap outside to cancel. The system chooses the menu direction. The fixture uses Local and Travel. |
| Watch Field One and choose Travel | All rows stayed visible | Field One remained paused above Alpine. The filter survived a full-screen round trip. A filled star marked favourites mode. Clearing empty results restored Field One. |
| Find Alpine | Search opened in a sheet | On a compact phone the software keyboard leaves room for the picture, playback buttons and results by temporarily collapsing the programme and volume rows. Cancel restores the original controls. |
| Return | The sheet handled station actions | Long press on Alpine offered Add Favourite. Closing after a switch returned to Alpine in the guide. Catch Up moves to More where supported. |

### Results and revisions

On iOS 27.3 the iPhone 17 Pro simulator exercised a station without listings, both kinds of rotation and returning to the guide. The iPhone SE (3rd generation) repeated the filter flow with the largest accessibility text size, dark appearance and Increase Contrast. English controls ran with German system preferences and German controls with English preferences. An initial crash on cancelling search led to separate state for the field text and its visibility. The compact repeat passed. Large rows also prompted a top-aligned selection mark and scrolling to the station name. Tests scroll to offscreen rows and check the visible app bounds when a system window has no width.

The remaining review includes spoken VoiceOver order, Reduce Motion, orientation lock on hardware, live replay and multiview accounts, and an uncoached walkthrough. There is no viewer observation yet for the new controls. No device build of this change has been installed or distributed.

On the iPad Pro 11-inch (M4) simulator with iOS 27.3, the German controls, live playback in portrait and landscape, and the guide-to-sheet channel switch passed. The iPad kept its toolbar entry point.
