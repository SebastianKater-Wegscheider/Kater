# Connect a personal music catalogue

A listener has a working music account and no albums yet. In [the first walkthrough](REQUEST-PREVIEW.md) even the approval and result were examples. The next design is for Kater Test with a separately registered DroppedNeedle connection. Open Discover, choose Catalogue, connect deliberately, find a song or album, ask for that choice and come back to it. Keep Library selected on first use.

| Choose a scope | Approve on the same server | Browse | Confirm a recording |
| --- | --- | --- | --- |
| ![Separate consent](previews/device-consent.png) | ![Short code](previews/device-approval.png) | ![Albums and search](previews/device-browse.png) | ![One recording](previews/device-request.png) |

## Present walkthrough · 31 December

Use the local editable Connect Catalogue.figcraft alongside [Explore Music](EXPLORE-MUSIC.md) and [Find and Save](FIND-AND-SAVE.md). The [preview restrictions](previews/README.md) apply. English and German starts are L000 and L031 on iPhone, L062 and L093 on iPad, L124 and L155 on Mac, L186 and L217 on Apple TV. Each has 31 frames in the same order. Present passed 96 routes plus individual checks covering all 632 links across 248 frames.

1. L000–006. Explain the account’s full permissions and onward search before asking for a code. Open the approval page on the configured service, check the code and return. Apple TV shows the address and waits while the listener uses a separate browser. Waiting captions advance simulated service replies in Present. Stop waiting at any time. Switching back to Library keeps the connection.
2. L005–016. Browse popular albums, search deliberately and compare the live and studio versions. Artist opens a search for music by that artist. Review the exact recording or an album whose edition may vary. Only Send Request submits. The confirmation explains that the server might start immediately. If the recording is already held, the server can add its existing album to the library. After adding that warning, Present passed all 632 links again, including confirmation and cancellation in both languages. Back and Cancel retain the search. No action on an artist follows future releases.
3. L017–022. Retry after denial, expiry, an account mismatch, a network outage or no matches. Reconnect only the catalogue when its session expires. Confirm local disconnection separately in L010. Neither operation removes music.
4. L023–030. Check personal activity after a missed reply. Wait for the library to resolve the correct version before offering Play. A refusal or quota limit returns to browsing. Keep the queue unchanged until playback is chosen.

Use native scope, confirmation, navigation and progress controls. Preserve the sidebar on wide layouts, keep the code legible at TV distance, return focus to the selected row and support keyboard dismissal. CarPlay has no account or request actions. This review covers the linked prototype. Compare the native implementation against the earlier fictional screens, test both languages and accessibility, and record uncoached use separately. No account or real media was used for this walkthrough. See [the private development decision](https://github.com/SebastianKater-Wegscheider/Kater/issues/187#issuecomment-8248896078) for scope.
