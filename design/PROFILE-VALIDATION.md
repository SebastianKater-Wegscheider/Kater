# Reading a profile error in the selected language

A viewer creating or opening a profile needs to know what to correct, how to retry and how to leave the existing profile unchanged. On the iPhone 17 Pro simulator with iOS 27.3, a blank name containing a space produced [English guidance in a German form](native/profile-error-before.jpg). The English control with German as the system language showed the expected English sentence. Both started from an empty synthetic profile. The mismatch affected text coming from the profile store, outside the compiler’s list of interface strings.

## Walkthrough

The local editable file is `design/Profile Validation.figcraft`. The two flows on each platform start in Profiles with a fictional, selected main profile. No real credentials, accounts or system captures are embedded. The frames use editable text and shapes. No Apple UI kit was present in the checkout.

| Platform | German start | English start | Check |
| --- | --- | --- | --- |
| iPhone | P00 | P09 | [Invalid name](previews/profile-invalid.png), correction and Back |
| iPad | P18 | P27 | [Wrong PIN](previews/profile-unlock.png), Cancel and another choice |
| Mac | P36 | P45 | Retry in the form and return to the list |
| Apple TV | P54 | P63 | [Temporary lock](previews/profile-retry.png), focus on Unlock and Back |
| Compact interface | P72 | P81 | Wrapping, guidance above the PIN and selection by profile name |

In each flow, open the editor, try a duplicate name, then tap the name to correct it or go back. Saving a valid name simulates the successful outcome. On the second path select the protected profile. Unlock simulates a wrong entry, further attempts and the existing waiting period. The last retry simulates expiry, followed by a successful selection. The walkthrough compresses the wait and simulates outcomes. Restart links are for review only. No account or network is needed for either path.

Before implementation, FigCraft Present followed all 212 links in the 90 frames. The first review exposed an English Back label in the German TV sketch. The revised pass uses the German label and keeps the compact message above the field. Keep the existing native forms, focus targets, dismissal, validation and retry timing. Translate the three runtime messages at presentation. Keep user-entered names and provider metadata unchanged. CarPlay has no profile editor.

## Native comparison

On the iPhone 17 Pro simulator with iOS 27.3, `testProfileValidation` passed both language combinations in 72.4 seconds at `e0d2407`. With a whitespace-only name the [German form](native/profile-validation-de.jpg) now shows three complete German lines above Profil sichern. The [English form](native/profile-validation-en.jpg) keeps its two lines. Both use the same validation path as duplicate names in P02 and P11. Each app launch used the other system language. Neither capture uses a real name or PIN.

Removing the space disabled Save. Entering a valid fictional name enabled it again. Back left the main profile selected and a new editor showed no stale message. Done returned to the starting screen. No profile was saved. Xcode 27.3 string extraction passed for 879 compiler keys and 139 dynamic keys.

The native checks for wrong PIN, the actual timed lock, larger text, increased contrast, other platforms, keyboard and remote focus, spoken feedback, hardware and an uncoached walkthrough remain open.
