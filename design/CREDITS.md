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
