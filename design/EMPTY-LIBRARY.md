# Returning to a profile without sources

When the last source is gone, a viewer should still be able to open a file, choose a different source or switch profiles. Keep this distinct from first launch. A saved connection with a sign-in or storage problem still needs its own recovery route.

## Starting point

On the [iPhone 17 Pro](native/empty-phone-before.jpg) and [iPad Pro 11-inch](native/empty-pad-before.jpg) simulators at `dcf10b4`, the screen devoted a banner and three repeated descriptions to the first three services. On the phone, even at standard text size, Files and Profiles & Settings required scrolling. These captures used a disposable profile with the first connection flag already set.

At the largest accessibility text size on an [iPhone SE simulator](native/empty-compact-before.jpg), the German question and the first provider occupy almost the whole visible area. The second provider begins at the bottom edge. The file and settings actions are several screens away.

## FigCraft review

The local editable file is `design/Empty Library.figcraft`. The review starts with the completed setup flag and no current source. Use one primary action for adding a source, a direct alternative for local or network files and the same gear as on the mobile first run. The empty state needs no marketing text or provider descriptions. Keep the system menu grouped by source type, with fixed order. The Kater mark is decorative. All controls need native sizing and a scrollable fallback.

| Entry | Walkthrough | Return |
| --- | --- | --- |
| [R00 · Empty library](previews/empty-library.png) | Open [R01 · Add Source](previews/empty-library-menu.png). Try Jellyfin with an invalid address, correct it, simulate a failed connection, then retry (R08–11). Open Emby and Plex (R12–13). | Dismiss the menu directly or use Back to Sources, then Done. A successful connection leads to Home (R25). |
| R01 | Open Audiobookshelf, cancel a check or try an empty response, then choose a library (R14–18). Open M3U and Xtream Codes (R19–24), cancel and retry. | Close the standalone book form directly. Back from video providers restores Sources. |
| R02 · Files | Open the file chooser or select a network service (R03–04, R31–32). | Cancel and return to Files. Done restores the empty state. |
| R05 · Sources | Open Profiles and Language (R06–07). Check the last selected profile and interface language. | Back restores Sources. Done returns to the choices. |
| R27 · German, [R28 · large type](previews/empty-library-large.png), [R29 · wide iPad](previews/empty-library-wide.png), R30 · iPad portrait | Check the title, button order and access to Settings. | The variants share the same task storyboards. |

Before implementation, FigCraft Present traversed all 84 links on the 33 frames, including dismissal, correction, progress, failure and cancellation. The first review replaced the generic network destination with individual SMB, NFS and WebDAV forms. The preference and connection frames illustrate existing routes. Response and replay links simulate the outcomes. Native sheets, menu placement and system button sizes take precedence. No Apple UI kit was present in the checkout. The study uses editable shapes, labels and the [Kater mark](../Config/Brand.xcassets/KaterMark.imageset/Kater.svg).

## Native comparison

On a fresh iPhone 17 Pro simulator with iOS 27.3 at `3c0ee1f`, `testEmptyLibrary` passed both language combinations in 153.2 seconds. Each launch set the other system language. The revised [English](native/empty-phone-en.jpg) and [German](native/empty-phone-de.jpg) views fit the title, Add Source, Files & Folders and gear at the standard size without scrolling. R00 and R27 keep the title with the two actions. The native gear remains in the toolbar.

The [system menu](native/empty-phone-choices.jpg) showed all six providers, grouped as in R01. It floats above the button, leaving the file action visible. The [Jellyfin editor](native/empty-phone-server.jpg) used the returning sign-in form without the first-run address step. Both Jellyfin and the playlist form returned to Sources. The standalone Audiobookshelf form dismissed directly. Files, Profiles and Language all returned to the starting profile without saving or making a request. Xcode string extraction passed for 876 compiler keys and 136 dynamic keys.

The native iPad and larger text comparisons, increased contrast, recovery from storage failures and connected profiles remain open. The Mac sidebar, Apple TV interface and compact legacy target have separate views. CarPlay does not manage connections. Hardware, spoken VoiceOver and an uncoached viewer walkthrough remain open.
