# Reading a song in Now Playing

Use the [previous player](native/music-iphone-player.png) as the starting point. The listener wants to read their own authorised words while a recording keeps playing. Keep the existing transport, route picker and Playing Next available. Replace only the artwork area. Closing the text restores the artwork without changing the song, position or route.

## FigCraft Present

Open the editable local `Song Lyrics.figcraft`. The English and German starts are L000/L016 for iPhone, L032/L048 for iPad, L064/L080 for Mac and L096/L112 for Apple TV. Start eight frames later for plain text. The 32 paths and all 544 links passed in Present. The original drawings use fictional text. Follow the [preview rules](previews/README.md).

1. Open Lyrics, [cancel the permission prompt](previews/lyrics-permission.png) and open again. Continue only for your own words hosted directly by your library with permission for display and timing. Loading illustrates cancellation, retry and an empty response.
2. [Read alongside the track](previews/lyrics-player.png). Select a timed line, pause and scrub back. Browsing away from the highlighted line pauses following. Return with Follow Along. Scrolling and focus are simulated. Keep focus under the viewer’s control on TV.
3. Open Playing Next and return to the same song. Changing recordings while a request is pending must discard both the request and its permission. The revised plain-text path returns from an empty queue to the final song. No untimed line should appear tappable.

The player uses the library’s [OpenSubsonic song lyrics extension](https://opensubsonic.github.io/docs/extensions/songlyrics/) for a recording ID. No artist/title search or fallback host is used. [Provider review](../docs/OPTIONAL-SERVICES.md) still excludes this operation from distribution. There is no lyrics view on CarPlay.

A German iPhone simulator run with the app and device in different languages used the fictional Navidrome fixture. It cancelled permission, explicitly approved one recording, selected a timed line, visited Playing Next, returned to the lines and closed them. The same run moved a song, kept the queue after cancellation, confirmed clearing and restored the paused song on relaunch.
