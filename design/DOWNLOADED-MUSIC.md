# Downloaded music

A listener wants to take an album on a trip and know which recordings will actually play. Compare the [current album](native/music-iphone-album-de.png) and the [downloads review](DOWNLOADS.md). Keep saving a bookmark, subscribing to changes and downloading personal originals separate. Show the song count and storage impact before [confirming a local copy](previews/music-offline-approval.png). A streaming account alone cannot offer this action.

Open the local editable `Downloaded Music.figcraft`. The English and German starts are M000/M017 for iPhone, M034/M051 for iPad and M068/M085 for Mac. Start nine frames later for the offline path. The drawings use original fictional material and [the preview rules](previews/README.md) apply. The 18 Present paths and all 444 links reached their intended frames.

1. Open an authorised album, cancel Download, confirm, pause and retry. Simulate an interrupted file, a changed recording and insufficient space. Keep earlier verified titles playable. Progress and failure buttons stand in for system events.
2. Launch offline and open [Downloaded in Library](previews/music-offline-saved.png). Start a verified song and return. Do not fetch a cover or sign in again to play the local copy.
3. Remove a playlist and keep songs shared with an album. Cancel removal of the final album, then confirm. The library original stays on the server. An account without verified download permission retains its streaming controls.

TV stays streaming-only. CarPlay has no download management interface. Private development builds can use owned original files only with direct library permission. No background session may persist a credential-bearing URL.

## Implementation review

The iPhone simulator used a fictional DroppedNeedle library with the app in English and the system language in German. After cancelling and then approving a transfer, all three songs were verified. The library then refused every request. On cold launch, Library → Downloaded still played the album, accepted a seek, skipped to the next song and resumed after pausing. Cancelling removal kept playback intact. Confirming removed the last local copy and its player. The app uses the existing Download vocabulary and native alerts. VoiceOver, a physical locked device and production provider permissions remain unverified.

Run `python3 scripts/check-music-downloads.py` on Mac for generated audio, interrupted checkpoints, integrity, local file sharing and authorisation failures. The underlying [original download](https://opensubsonic.github.io/docs/endpoints/download/) requires a separate [named account role](https://opensubsonic.github.io/docs/endpoints/getuser/), accurate size, byte ranges and strong file revisions. A server without those properties still supports its normal streaming path.
