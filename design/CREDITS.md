# Offline credits and licensing

## Task and design review

An unconnected viewer should be able to check the source licence and the services a build uses. Someone already signed in should reach the same information without disturbing playback, signing in again or switching profiles.

The [previous walkthrough](FEATURE-JOURNEYS.md) reaches Privacy in Kater from T0. Only the hybrid build offered a licence link there. The TMDB credit lived in file identification and Trakt had no attribution in Settings. Keep the existing sheet, add the service credits after the privacy information and group legal texts below them. A separate destination for each document avoids a long combined scroll before reaching Kater’s own terms. Keep the usual Done and Back actions, standard focus and system text sizes. No tracking, web view or network fetch is needed.

The local editable file `design/Credits.figcraft` covers the end of the privacy form. On iPhone, iPad, Mac and Apple TV, start at T0, open T7, read T8 and return. For builds with an additional player, open T9 and return. Done closes the sheet. Use Back or Escape to check the return path. These are reading tasks with no destructive actions. The base AVPlayer build omits T9. TV omits the file identification credit where the action is unavailable. CarPlay has no settings flow. A missing resource must be caught before distribution and the reader must show an error if it cannot load the document.

On 18 December 2026 the linked prototype passed a reachability and return-path check for all 16 frames and 46 interactions. All 16 frames opened in FigCraft Present. The iPhone and Mac use linked Apple kit elements and the iPad uses the sidebar material. The TV focus study uses original controls. Preserve required provider wording and original legal texts while localising the surrounding navigation. The prototype uses a text label in place of the TMDB logo. Use the existing full-colour service mark in the app.

## Native acceptance

Open Privacy before sign-in and from Services & Privacy. Check the two languages, narrow and wide layouts, text size, VoiceOver order, keyboard navigation and remote focus. Confirm a scrollable licence opens offline, closing it preserves the caller and the displayed credits match the packaged build. Check the actual resources in the archived apps. Record device and accessibility gaps separately.

## Comparison on 18 December 2026

The iPhone 17 Pro Simulator on iOS 27.2 opened Privacy in Kater from the welcome screen without a configured account. Both German and English showed the service credits, opened the bundled MPL text and returned to the licence row. The screenshots use dark appearance and a fictional empty profile. These runs used the implementation immediately before the build number change. They exercise the AVPlayer path, with no second player link.

| T7 · Provider credits | T8 · Reading the source licence |
| --- | --- |
| [![Credits and the single licence row](native/iphone-credits.png)](native/iphone-credits.png) | [![Opening paragraphs of the MPL](native/iphone-mpl.png)](native/iphone-mpl.png) |

The native form uses the actual TMDB mark and a standard toolbar dismissal. The original board duplicated Done below the rows. The revised private boards move Done to the toolbar for touch and Mac and use the native German heading. TV keeps Done in the form. The revised 16 frames opened in Present, with 43 verified connections. The TV screen has no file identification credit. T9 remains available for development and hybrid builds.

The default artwork and attribution fit the compact width in both recordings. The licence text retains its original language and line breaks. The iOS compilation check covered 737 extracted keys, 124 dynamic keys and 963 catalogue entries. No account was configured. This does not establish traffic isolation. Check a disconnected device, the signed-in route, actual keyboard and remote navigation, VoiceOver order, large text, light appearance, contrast, reduced motion and a first-time viewer before closing the review.

## Remote focus revision

In the first tvOS 27.2 Simulator run the narrow sheet stayed at the first paragraphs after sixteen Down presses. The remote could open the sheet but never focus the licence row. The recording is retained locally. Before changing the implementation, the TV prototype gained T5 and T6 for the first privacy section and the transition from diagnostics to credits. All 18 frames opened in Present, with 50 valid connections. On TV, use the larger reading surface, a fixed title and native focus targets for the prose. The storyboard condenses the intervening sections. Down must reach the licence, Select must open it and Menu must return to the same entry. Keep the existing sheet and text behaviour on touch and Mac.

The [iPad Pro 11-inch capture](native/ipad-credits.png) shows the native form before the TV refactor. The first run exceeded the time limit during launch. On a fresh iPadOS 27.2 Simulator, both English and German reached the service acknowledgements, opened the source licence and returned to the form. The native modal keeps the welcome screen behind it instead of the prototype’s example sidebar.

A later test could navigate in both directions. Inspection of the actual images caught two additional defects. The active row lost its label against the bright focus background, and pressing Down in the reader left the same lines visible. T7’s contrasting selected row and the T8 reading task are the acceptance references. Check the first and later paragraphs side by side and assert scrolling separately from returning.

The final Apple TV 4K Simulator run on tvOS 27.2 passed in German and English. The screen now uses an opaque background and a fixed title beside the focusable content. The [active licence row](native/tv-credits.png) has a readable label. Seven Down presses moved the [reading position](native/tv-mpl.png) past the opening section. Up and Menu returned to the original row, then Menu restored focus on Privacy. Both the row and its containing cell are valid focus targets in the native list.

Long legal paragraphs are broken into smaller focus targets on TV. Rejoining all blocks preserved every nonempty paragraph of the MPL, development notes and local player notices. With both mobile and TV Xcode outputs, the language check covered 758 compiler keys. Physical remote behaviour, alternative text sizes and assistive technologies still need a device check. The mobile screenshots predate the extraction of the shared form sections.
