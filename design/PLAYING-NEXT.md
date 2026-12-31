# Editing Playing Next

Start in Now Playing with *Soundings* at 0:12. Move *Outer Bay* between two occurrences of *Red Ferry*. Cancel clearing the remaining songs, then confirm. Done or Back returns to the same song. Clearing changes only this profile’s queue. It preserves the current song, position and earlier listening history.

The [previous iPhone queue](native/music-iphone-next.png) and [Apple TV queue](native/music-tv-next-de.png) had individual actions but no way to clear the remaining songs. Put the destructive action after the list, confirm it separately and show [what stays](previews/playing-next-clear.png). Keep [the current song above the list and history below](previews/playing-next-de.png). A song skipped before playback must not appear in history. If Repeat changes what comes next, say so. A missing recording should allow Retry and Skip.

## FigCraft Present

Open the local editable `Playing Next.figcraft`. The English and German starts are Q000/Q016 for iPhone, Q032/Q048 for iPad, Q064/Q080 for Mac and Q096/Q112 for TV. Add ten for unavailable media, thirteen for Repeat One and fifteen for wrapping around the queue. The original drawings use fictional media. See the [preview rules](previews/README.md).

The first walkthrough sent both move directions to the same drawing. Separate outcomes and a Repeat All example fixed that ambiguity. The revised 64 paths and all 452 linked actions reached their intended frames in Present. The times, progress and focus are illustrations. Keep the existing drag handles and native menu, offer VoiceOver actions and use Option with the arrow keys to reorder on Mac. On TV, use the remote’s menu button in each row and Back to leave the list. CarPlay has no queue editor in this task.

The [earlier player review](MUSIC-CANDIDATE.md) covers collapse and switching activities. No claim about seamless audio on an output route follows from a timeline measurement.
