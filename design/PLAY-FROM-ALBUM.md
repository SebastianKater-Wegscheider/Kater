# Play from an album

[Issue #255](https://github.com/SebastianKater-Wegscheider/Kater/issues/255) refines the [previous walkthrough](PLAY-WHEN-READY.md). In build 55, opening [an album](previews/ready-album.png) and selecting a recording pushed a second page. The starting flow was also inspected on a phone. Private material stays outside the repository.

## Review before implementation

Start on the catalogue album *Harbour Lights*. Select *Red Ferry*. Keep the album visible while checking the recording. The mini player should appear on this page. Another selection supersedes pending work. Back should leave the album. Preserve a clear route to retry, check status, or explicitly confirm a single recording request after failure. The row itself must never submit a request. Unidentified recordings stay inactive.

Open the editable local file `design/Play From Album.figcraft` in Present. Start at the album, select a row, then choose the checking status for success or the cover for a missing provider. Try another row during the check, cancel, retry and follow the optional request, wait and timeout branches. The third row models a connection failure. The results list also links to missing metadata and an empty collection.

| Platform | English album | German album |
| --- | --- | --- |
| iPhone | P001 | P014 |
| iPad | P027 | P040 |
| Mac | P053 | P066 |
| Apple TV | P079 | P092 |

| Playing on iPhone | Unavailable in German | Remote focus |
| --- | --- | --- |
| ![Album and mini player](native/listen-album-playing.png) | ![Recovery below the song](native/listen-album-failure.png) | ![Album and focused song](native/listen-album-tv.png) |

All 544 hotspots across 104 frames passed in Present, including 32 task paths. Use a native button and the existing mini player. Keep focus on the recording and show recovery underneath. Retain the native sheet on touch and Mac and full-screen confirmation on TV. Preserve the separate album action. The prototype uses original illustrations. No local Apple library was available. CarPlay has no external catalogue album screen. The compact compatibility build does not expose this task.

## Native comparison

This replaces the song destination in the previous walkthrough **only when starting on an album**. An individual search result still has its own details. The first compact run put the request control just above the tab bar. The revised path keeps the check and button in the same list row and scrolls the controls into view when recovery is needed. A successful response removes the controls without forcing a scroll.

| iPhone playback | iPhone recovery | iPad playback | Apple TV playback |
| --- | --- | --- | --- |
| ![Second track in the mini player](native/listen-album-iphone.png) | ![Recovery at the selected track](native/listen-album-recovery.png) | ![Wide album with mini player](native/listen-album-ipad.png) | ![Remote selection and mini player](native/listen-album-appletv.png) |

These are local simulator captures of Kater with the project's fictional music service, generated artwork and test signal. They contain no personal accounts or third-party media. Compare the button, song list and mini player to the frames above. The app keeps its existing album controls and system navigation. The mini player occupies the lower edge and the rest of the track list scrolls.

- On iPhone and iPad the English path selected the second song in *Night Windows*. Apple TV selected the first song with the remote. All three kept the list onscreen, showed the selected recording playing and returned to the results in one step with playback active. The server observed playback and no request.
- German iPhone and TV checks without a streaming source showed retry and a recording request below the selected song. Opening and cancelling the confirmation left both playback and submissions idle. The TV remote reached confirmation and returned to results. The app and device used opposite languages. The iPhone check also passed with dark appearance, extra extra large text and increased contrast. At this size the lower control sits close to the tab bar and remains tappable.
- The AVPlayer Mac build and compiler localization checks passed. The simulator exercises playback and navigation. Live service timing and availability remain unverified.

Keep #255 open for interactive Mac and keyboard checks, VoiceOver, Reduce Motion, wider accessibility coverage, rapid switching on a slow connection and an uncoached walkthrough.
