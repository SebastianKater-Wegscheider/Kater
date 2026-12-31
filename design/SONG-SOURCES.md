# Choosing a song source

In the two-library search, two identical rows for the same song leave the playback host unclear. See [the previous iPhone search](native/source-before.png) with fictional libraries.

In the local editable **Choose a Music Source.figcraft**, open R000/R042 for iPhone, R084/R126 for iPad, R168/R210 for Mac or R252/R294 for Apple TV (English/German). Walked all 336 frames and 1,024 links in Present. From search, open [the matching song](previews/source-results.png), use [More](previews/source-choices.png) to select a library and return to [the same row](previews/source-other.png). Play starts only on request. Check that the selected copy owns playback, favourite and playlist actions. Back or Cancel leaves the selection and playing queue alone. A native inline picker fits into the existing menu and retains the standard focus, keyboard and dismissal behaviour.

At offset 12 check live versions, at 13 uncertain metadata, at 16 [a disconnected source](previews/source-outage.png), at 17 retry and at 18 a single library. Different releases and unresolved tracks stay separate. The working library stays available. A new search or changed reader invalidates the previous selection. Search does not reorder playlists. CarPlay has no search screen.

The iPhone simulation opened [the native More menu](native/source-more.png), [switched from Navidrome to DroppedNeedle](native/source-switched.png) and [started playback](native/source-playing.png). Two libraries answered the same query. Only the chosen host received a stream request and the service observed no request submission. The first run truncated the source. Captions now wrap when needed. A second scenario with the preferred library empty verified one submission, indexing and playback on the library that could actually play the result.

The Swift suite covered conflicting metadata, missing release details, different profiles and revocation. Mac and tvOS builds passed. The paired interaction was run on an iPhone simulator with fictional data, not physical hardware.
