# Connect a music library and listen

**Design review open · [#188](https://github.com/SebastianKater-Wegscheider/Kater/issues/188).** Can a listener connect one server, play the right studio recording and return to it after browsing? Can a second household member use a different profile without seeing the first listener’s queue?

This study extends [Watch, Listen and Discover](WATCH-LISTEN-DISCOVER.md). It covers the first routes into [DroppedNeedle](https://github.com/SebastianKater-Wegscheider/Kater/issues/190) and [Navidrome](https://github.com/SebastianKater-Wegscheider/Kater/issues/191), [library selection](https://github.com/SebastianKater-Wegscheider/Kater/issues/192) and [playback](https://github.com/SebastianKater-Wegscheider/Kater/issues/193). It does not establish server compatibility or authorise distribution.

## Entry and sign-in

| Current iPhone setup | Proposed Sources | DroppedNeedle | Navidrome |
| --- | --- | --- | --- |
| ![Existing source choices](native/iphone-first-source-english.png) | ![Music before other libraries](previews/connect-music-source.png) | ![Separate app password field](previews/connect-music-dn.png) | ![Navidrome sign-in and alternate API key action in German](previews/connect-music-navi.png) |

Keep the system menu and toolbar from [first setup](IPHONE-FIRST-SOURCE.md). Choose Media Server, then the provider. On an existing profile, open Sources. Compare with [Kater’s active audiobook source](AUDIOBOOK-SOURCE.md) and [the Mac source list](native/icloud-mac-sources.png). Keep video, live TV and file options available. A music-only household can open Library directly.

- **DroppedNeedle** uses the server address, username and device app password. Enable access for music apps on the server. Keep the primary account password and any separate discovery session out of this editor.
- **Navidrome** illustrates username and password sign-in and [a separate player API key form](previews/connect-music-key.png). Prefer a player-specific key where the server advertises support. Changing methods must clear the other secret. Verify capability detection and an older compatible server before choosing a default.
- In both paths, keep credentials masked, including on [Apple TV](previews/connect-music-tv-connect.png). The drawings show an invalid example domain and bullets. Never ask for media requests, device storage or another provider’s account to play an existing album.

## Present walkthrough

Open the local editable `design/Connect Music.figcraft`. The table lists English and German frame pairs. All drawings use fictional media and original shapes. Keep editable files private and follow the [preview rules](previews/README.md).

| Platform | First source | DroppedNeedle | Navidrome | Mixed Listen |
| --- | --- | --- | --- | --- |
| iPhone | S000 / S118 | S007 / S125 | S037 / S155 | S094 / S212 |
| iPad | S236 / S354 | S243 / S361 | S273 / S391 | S330 / S448 |
| Mac | S472 / S590 | S479 / S597 | S509 / S627 | S566 / S684 |
| TV | S708 / S826 | S715 / S833 | S745 / S863 | S802 / S920 |

1. **Connect.** From First source open Media Server, select the provider and select each field in order to fill it. Choose Save. In the [access check](previews/connect-music-checking.png), select the status to advance to loading, then select the loading text to simulate the first response. Only verified access should replace a saved login. Cancel before verification and confirm the old connection is intact. Cancelling a check returns to the filled form. Cancelling the form returns to Sources.
2. **Recover.** During verification choose the provider title to simulate a network failure. Try Again should check access once. The introductory text and the upper part of the form stand in for rejected credentials, [no permission](previews/connect-music-denied.png) and disabled music app access. During loading select the title for [an empty library](previews/connect-music-empty.png), then Refresh. These test links stand in for service responses. They are never controls in the app.
3. **Manage a connection.** From Library select Sources, then the active server. Choose Edit, replace the secret and save, or cancel. Refresh illustrates an [offline server](previews/connect-music-offline.png). Keep the saved provider and destinations available and choose Try Again to return. Opening another profile must clear prior selection, artwork and media controls. Switch back to Studio. Cancel [removal](previews/connect-music-tv-remove.png), check the source is still present, then confirm removal and return to setup. The confirmation explains that the server’s music remains intact.
4. **Play one recording.** In [the music-only library](previews/connect-music-library.png) select *Harbour Lights* and choose Play, Shuffle or an individual track. A single tap on an album only opens its details. The first song takes two activations from Library. The examples distinguish *Red Ferry*, *Soundings* and *Outer Bay*. Collapse the player to the chosen album and check the accessory. The examples use one predetermined shuffle outcome.
5. **Browse a mixed household.** From [Listen](previews/connect-music-listen.png) choose [Library](previews/connect-music-mixed.png). Open Artists, Mara Vale and *Harbour Lights*. Go back through each selection. Compare the Songs, Playlists and Albums entries. The small test library links Albums to the first album. Compare a larger collection with an intermediate grid before fixing that behaviour.
6. **Keep the queue.** From the [studio album](previews/connect-music-album.png) start *Red Ferry*. Open [Playing Next](previews/connect-music-player.png), select the *Outer Bay* handle to simulate moving it ahead of *Soundings* and choose Done. Collapse, return to Library and Listen, then reopen from the track title. Check [the changed order](previews/connect-music-queue.png) and 1:02. Starting the book must hand over playback. Use the [separate queue takeover study](WATCH-LISTEN-DISCOVER.md#present-a-b-and-the-music-only-study) for the return after a book and a live channel.

## Platform review

| Mac | Apple TV |
| --- | --- |
| ![Album above the Mac accessory](previews/connect-music-desktop.png) | ![TV Listen with the book clear of the active music accessory](previews/connect-music-tv-listen.png) |

Use native grouped forms, secure fields, validation errors and confirmation alerts. On iPhone, compare the outlined drawings to the current source menu, swipe dismissal and bottom accessory. On iPad test resizing, sidebar collapse and the keyboard covering Save. On Mac test Tab, Shift-Tab, Return and Escape, then restore focus to the selected album. On TV, the first draft let the book touch the accessory. Removing the redundant Listen title leaves a clear gap. Verify a single focus target and Back with the remote. Keep the [direct All Audiobooks route on Home](WATCH-LISTEN-DISCOVER.md#keep-direct-access-to-audiobooks-on-tv). CarPlay has [its own audio work](https://github.com/SebastianKater-Wegscheider/Kater/issues/207) and no credentials editor here.

## Evidence and limits

The linked document contains 944 frames and 3,112 actions in English and German on four platforms. The 168 Present scripts visited all 944 frames on eight layouts. The 2,144 activations followed 1,424 distinct links. The individual check found a simulated sign-in failure covering the Navidrome credential method action. Moving those failure examples onto the form fields separated the targets. The harness repeated the affected failure and sign-in method paths on all 16 revised frames. It also checked the 1,688 actions outside the scripted paths. All 3,112 wired actions reached their intended destinations. The harness uses simulated pointer input and checks the destination after each action. Track position, responses and focus are illustrations. The setup menu, list and album drawings omit unrelated commands. Only the pictured primary paths are wired. Selecting controls in the prototype cannot modify a server, store a secret or play media.

Before implementation sign-off, test valid and invalid addresses, authentication, cancellation, retry and removing a source in the app. Check late replies after changing profiles, additional music accounts, cached artwork, incomplete playlists, large libraries and restoring the selected edition. Repeat the same tasks with device and app languages opposed. Compare captures with the existing screens, including dark mode, larger text, increased contrast, VoiceOver order and reduced motion. Verify the system route picker, queue gestures, precise playback position and interruptions on hardware. Record the first uncoached wrong turn and any conflicting expectations about Back. No native music build, real sign-in, remote or listening outcome is claimed here.
