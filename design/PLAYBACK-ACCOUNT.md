# Sign back into the playback account

[Issue #162](https://github.com/SebastianKater-Wegscheider/Kater/issues/162) concerns the native video player. A viewer who opens Hill from Valley needs to sign back into Valley and preserve their place. Cliffs uses the same service and must stay connected. A denied file needs file access, and a removed account has no renewal destination.

## Starting point and acceptance

A pre-change isolated probe rejected the second of two fictional accounts. The regular film lookup stopped returning the account. The inline recovery action chose Jellyfin for all three media services and a denied local file. On iPhone the Emby error opened an empty Jellyfin form. The independent Mac window only returned to Home. Live channels have their own retry and stepping actions.

Use the account attached to the failed film, check that it is still the same connection in the current library and open its renewal form. Do this before stopping playback clears the choice. Keep the existing stop, progress and reporting paths. Show the connection label and user before requesting any credentials. Back or Done should return to browsing without another source picker. Keep cancellation and retry within the same connection. Return a detached player to its main window. Never send a file to a sign-in form.

## FigCraft review before implementation

The local editable `design/Playback Account Recovery.figcraft` uses original study elements. The converted Apple kits were unavailable here. Start with the fictional library, then choose Hill for Emby, Lake for Jellyfin or Creek for Plex. Inspect Valley and Robin, cancel a pending request, try a failure, retry and return. Open Pier to check the sibling connection. Check Hill.mp4 for retry and Pass for the removed source. On Mac repeat from the separate window.

| Platform | English | German | Emby form |
| --- | --- | --- | --- |
| iPhone | R00 | R22 | R03, R25 |
| iPad | R44 | R66 | R47, R69 |
| Mac | R88 | R109 | R90, R111. Separate player starts at R103 and R124. |
| Apple TV | R130 | R152 | R133, R155 |

Present followed all 400 links across 174 frames. The buttons for a simulated response and a successful connection stand in for server events. Keep the native authentication controls, provider pairing and report sheet. The affected path has no destructive step. Connection removal stays in Manage Connection with its existing warning. No changes to the separate CarPlay audio controls, Live TV or the legacy touch player.

The first native pass showed a further entry point after Back. Home displayed a sign-in notice for Valley, but its action still led to a provider picker. Before changing that action, added one return state for each service, language and platform (R174–R197). Present followed all 472 links in the revised study. Reopening from this notice should lead to the same renewal form.

## Native comparison

Verification pending.
