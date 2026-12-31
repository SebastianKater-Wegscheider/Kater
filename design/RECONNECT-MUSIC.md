# Return to the same music library

31 December 2026 · [#190](https://github.com/SebastianKater-Wegscheider/Kater/issues/190) · [#191](https://github.com/SebastianKater-Wegscheider/Kater/issues/191).

A listener opens Harbour Lights or returns to a paused song. A revoked login interrupts the task. In the [earlier connection flow](CONNECT-MUSIC.md), the generic Music action led to the source chooser and offered a new account. Capture the starting point with a synthetic service. A single sign-in action should target only the affected library, preserve the current view and keep other libraries usable.

| Native starting point | Named login | API key confirmation |
| --- | --- | --- |
| ![Generic Music link on the album](native/renew-before.png) | ![Only the password is editable](previews/renew-password.png) | ![German confirmation for an unidentifiable key](previews/renew-key-de.png) |

## FigCraft review before implementation

Use the local editable Reconnect Music.figcraft. English and German starts are R000/R028 on iPhone, R056/R084 on iPad, R112/R140 on Mac and R168/R196 on Apple TV. Start at offset 8 for a missing recording. Compare the source management and key entry in Connect Music.figcraft. Use only fictional labels and media. See the [preview rules](previews/README.md).

1. In Listen, open the album. Sign in again directly. Check that the library, user and address are fixed. Cancel from the editor, then during validation. An incorrect password or offline response leaves the original login intact. Tap the test status to simulate validation. A success fetches the same album. No automatic retry of a rejected credential.
2. Open the paused song. Renew the login and return at the same time. Wait for Play before making sound. Back and Cancel must never start music. Check the same path for a named Navidrome login.
3. For an opaque API key, the server may authenticate a different account. Explain the loss of that library’s saved entries and queue before confirmation. Cancel and verify no change. On success discard the old identity and return to the new library. Keep the unrelated source available. A missing item remains unavailable.
4. Use a standard form, secure field, progress view, native confirmation and standard navigation on compact and wide screens. On TV keep the prompt in a narrow column and let Back dismiss it. A keyboard can cancel on Mac. CarPlay has no credential entry.

The first complete pass exercised 544 links. The review found that replacing an opaque key warranted a separate confirmation. The revision exercised 48 task routes and all 568 links across 224 frames. These are prototype checks, separate from simulator, keyboard, assistive technology or viewer observations.

## Native comparison

| Named account on iPad | Replace on iPhone | Return on iPhone | Return on Apple TV |
| --- | --- | --- | --- |
| ![The server and account stay fixed](native/renew-tablet.png) | ![Cancel or replace an opaque key](native/renew-key.png) | ![German album and playback actions](native/renew-german.png) | ![Album after Back, cancel and retry](native/renew-tv.png) |

Compare the [expired album](native/renew-album.png) with the [restored album](native/renew-return.png). The form uses the native password field. Back or Cancel returns to the failed item. A rejected password leaves that item and the other libraries alone. The key confirmation sits above the form so cancellation preserves the entry. A named login returns to the same album without starting playback. A new opaque key takes the listener back to the library to choose an item under the new identity.

The simulator runs used a fictional service under a URL prefix, with a different system and app language. They exercised expiry at album load, Cancel or remote Back, a bad login, a successful login and relaunch in English and German on iPhone and Apple TV and in English on iPad. German on iPhone also covered cancelling and confirming replacement of a Navidrome API key. After integrating the music editor changes the German phone and TV tasks and English tablet task passed again. The storage tests exercised both providers, competing changes, cancellation, queue preservation and profile isolation.

Open review items include independent viewer observation, VoiceOver, larger text, increased contrast, reduced motion, Mac keyboard interaction, a live queue interruption and versioned provider instances. These captures demonstrate simulator behaviour with fictional data. Hardware and public service compatibility have separate evidence requirements.
