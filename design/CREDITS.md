# Offline credits and licensing

## Task and design review

An unconnected viewer should be able to check the source licence and the services a build uses. Someone already signed in should reach the same information without disturbing playback, signing in again or switching profiles.

The [previous walkthrough](FEATURE-JOURNEYS.md) reaches Privacy in Kater from T0. Only the hybrid build offered a licence link there. The TMDB credit lived in file identification and Trakt had no attribution in Settings. Keep the existing sheet, add the service credits after the privacy information and group legal texts below them. A separate destination for each document avoids a long combined scroll before reaching Kater’s own terms. Keep the usual Done and Back actions, standard focus and system text sizes. No tracking, web view or network fetch is needed.

The local editable file `design/Credits.figcraft` covers the end of the privacy form. On iPhone, iPad, Mac and Apple TV, start at T0, open T7, read T8 and return. For builds with an additional player, open T9 and return. Done closes the sheet. Use Back or Escape to check the return path. These are reading tasks with no destructive actions. The base AVPlayer build omits T9. TV omits the file identification credit where the action is unavailable. CarPlay has no settings flow. A missing resource must be caught before distribution and the reader must show an error if it cannot load the document.

On 18 December 2026 the linked prototype passed a reachability and return-path check for all 16 frames and 46 interactions. All 16 frames opened in FigCraft Present. The iPhone and Mac use linked Apple kit elements and the iPad uses the sidebar material. The TV focus study uses original controls. Preserve required provider wording and original legal texts while localising the surrounding navigation. The prototype uses a text label in place of the TMDB logo. Use the existing full-colour service mark in the app.

## Native acceptance

Open Privacy before sign-in and from Services & Privacy. Check the two languages, narrow and wide layouts, text size, VoiceOver order, keyboard navigation and remote focus. Confirm a scrollable licence opens offline, closing it preserves the caller and the displayed credits match the packaged build. Check the actual resources in the archived apps. Record device and accessibility gaps separately.
