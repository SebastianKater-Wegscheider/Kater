# Opening Playback Info while watching live TV

**Review open for [#66](https://github.com/SebastianKater-Wegscheider/Kater/issues/66).** The viewer wants to find the active player and close the details without interrupting the station. On an iPhone the viewer selected Playback Info and saw no result. In the original simulator capture, More stayed open over the moving Field One picture after the tap. The animation did not settle.

Start with **00 Field One** in the local, editable `design/Playback info.figcraft`. The [flow preview](previews/iphone-playback-info.png) uses fictional content and original shapes. See [preview restrictions](README.md#design-sources-and-limits). The Present walkthrough covered 19 transitions.

- **00 → 01 → 02 → 00**. Tap More and Playback Info. Read the current player. Done returns to Field One with playback moving. Tapping outside the menu cancels.
- **00 → 03 → 04 → 05 → 03 → 00**. Repeat while paused. Playback resumes only with Play.
- **00 → 06 → 07 → 08 → 06 → 00**. Switch to Alpine and repeat. Previous returns to Field One.

Keep the native menu, details sheet, symbols, and existing localized names. Only offer actions available in the current live window. The same mobile menu serves landscape and iPad. This path adds no connection request, destructive action or navigation state. If playback ends, the existing sheet dismissal applies.

## Native comparison

The original menu stayed dimmed over the picture. Moving the menu into its own view alone still missed a tap. Publishing just the seek choices alone also left the presentation animation running. Together, the two changes let the native menu settle while the live clock moves. The same seek thresholds apply. The selected action uses the current range when executed.

The English simulator capture showed the player and transport type in the sheet. The German audio timing test with English system settings opened the menu repeatedly, adjusted and reset the delay, reopened the station and reached Wiedergabeinfo. The native dark menu uses the system foreground for its symbols. The timing section precedes the player row, which the sketch abbreviates. No new strings or custom menu controls are needed.

On the iOS 27.3 phone simulator with German system settings, the English test opened and closed the sheet on Field One while playing, repeated while paused and checked Alpine after Next. All three returns preserved the selection and expected transport state. The test checks the Player row and the visible MPEG-TS route. The player name alone is a value in the row.

Still open for device confirmation, landscape, iPad, contrast, large text, reduced motion and spoken VoiceOver order. The shared seek choices also serve Mac and Apple TV. Check those menus with keyboard and remote. No change to their layout is intended.
