# Editing a song or playlist

31 December 2026 · [#199](https://github.com/SebastianKater-Wegscheider/Kater/issues/199). Compare the [current album](native/music-iphone-album-de.png), [player](native/music-iphone-player.png) and [earlier simulation](MANAGE-MUSIC.md) with the connected-library task. A listener wants to favourite a song and add it twice to a private playlist, move the second occurrence and remove that occurrence alone. The music should continue. Back must preserve the player or list and library selection.

## FigCraft review before implementation

Start in the local **Edit Music.figcraft** file. English and German start at E000/E029 for iPhone, E058/E087 for iPad, E116/E145 for Mac and E174/E203 for Apple TV. Each set has 29 frames. The first Present pass connected 648 actions, including a return from the player to the album and a way out of a locked playlist that lost the original picker. Correct both origins and make only Red Ferry selectable in the album example. The revised pass checked 64 routes and all 720 links.

| Choose the owning library | Recover a changed list |
| --- | --- |
| ![A playlist in the same library](previews/edit-list-choice.png) | ![Refresh before applying another change](previews/edit-list-refresh.png) |

1. From Library, an album or Now Playing, open song options. Review the destination, toggle the favourite, check Favourites and return. A denied change leaves the previous value. Keep the queue, local Save and favourites independent.
2. In Add to Playlist, choose a list belonging to the song’s source or name a new one. Do not copy items across servers. Check the owner before sending. Back or Cancel changes nothing. A missing entry or uncertain permission keeps the list read-only.
3. Pick one occurrence of Red Ferry in After Hours. Move it up, cancel removal and check the same entry. Confirm removal once and return to the updated list. Use native menus and confirmations. Expose both directions on TV and keep Back available.
4. Start at offset 21 for a missed acknowledgement, 22 for concurrent editing, 23 for loss of connection or 24 for a missing name. Reload the server’s version before another edit. Never replay a write automatically. The caption links in progress frames advance fictional responses in Present.

Use native type, controls and scrolling, including larger text and VoiceOver descriptions. The remote or keyboard must reach the same actions. Keep a playing song audible. CarPlay has no edit controls. The prototype covers the task with fictional data. Keep native comparisons, language and accessibility evidence separate and open until exercised. See [preview limits](previews/README.md).

## Native review

The German iPhone 17 simulation (Navidrome, dark, English system language) showed a confirmation that hid Cancel. Swapping the presentation to a native alert kept both choices visible. The repeat passed creation, a second addition, moving the second Red Ferry, cancelling and then confirming a single removal. The list still contains the original recording and both neighbours. Refresh the actual count along with the rows so a successful removal cannot make a complete playlist look incomplete.

| Choose a playlist | Confirm removal | Remaining songs |
| --- | --- | --- |
| ![German playlist choices](native/edit-iphone-choose-de.png) | ![Cancel or remove](native/edit-iphone-confirm-de.png) | ![The first Red Ferry remains](native/edit-iphone-removed-de.png) |

An iPhone 17e simulation used English against a German system, XX-Large type, increased contrast and the DroppedNeedle fixture. The same edits passed. An incomplete list had no move or removal actions. Starting a song, opening options from the player and returning preserved the active playback state. Both iPhone runs used 27.3. See [the missing row](native/edit-iphone-missing.png) and [the new player action](native/edit-iphone-player.png).

The first Apple TV run showed a dim system title and an unnecessarily wide list. Keep the title inside the high-contrast content, narrow the list and increase row height. In 27.3 the remote reached the menu, favourite and playlist picker, appended once and returned to the focused ellipsis. English covered the initial layout, German the revision. The native list keeps the system button shapes and focus animation.

| TV song options | Return to the same album |
| --- | --- |
| ![A focused favourite action](native/edit-tv-options-de.png) | ![Focused More button and star](native/edit-tv-return-de.png) |

The two simulated services share the same collection. The transport tests reject a different account, missing rows, stale order, stale revision, read-only lists and permission loss, and do not resubmit on timeout. A server edit after the last read is still possible. See [protocol and limits](../docs/PERSONAL-MUSIC.md#favourite-songs-and-playlists-in-kater-test). Neither hardware nor a live account was used. This review does not establish an uncoached viewer result, a spoken VoiceOver pass, reduced motion or Mac keyboard navigation.

The German iPad Pro 11-inch run against the Navidrome fixture passed adding, moving and cancelling or confirming removal. The [wide picker](native/edit-ipad-choose-de.png) retained the album underneath the native sheet. In the first revision the tablet still compared the refreshed rows with the old count. The later phone run showed the corrected count. Keep the explicit assertion that a complete list must stay complete after a confirmed removal.
