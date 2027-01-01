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

Simulator checks and a first uncoached walkthrough are pending.
