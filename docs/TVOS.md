# Kater on Apple TV

## Browsing with the remote

Move right from the sidebar to browse. In a row, move left or right between titles. Move up or down for another row. Back returns from a detail page to its previous selection. From a top-level screen, Back opens the sidebar.

- Home has a featured title and the rows configured in Settings → Home & Search. The first Continue Watching item stays in its row even while highlights rotate.
- Select a landscape thumbnail to play it. Hold Select for playback and library actions. Select a poster or the information button to open the title. Choose a season above the episode row.
- Watchlist uses Jellyfin favourites. Settings contains source management, playback preferences and the playback report.
- Settings → Language follows the device by default. Choose a separate metadata language or enable original titles here. Jellyfin can return the same library text for multiple languages. Audio and subtitle preferences are independent.
- Live TV has channel filters and the programme guide. The guide moves through two-hour windows with Left and Right.

## Checking frame rate on a TV

Enable Settings → Video and Audio → Match Content → Match Frame Rate on Apple TV. Leave the menu at a different refresh rate from the test clip. Use a known constant-frame-rate file and check the TV or receiver's HDMI signal display before playback, during playback and after closing the player. A brief blank screen may accompany a switch.

Kater enables [AVKit display matching](https://developer.apple.com/documentation/avkit/avplayerviewcontroller/appliespreferreddisplaycriteriaautomatically) before assigning the player. The [system settings and supported display modes](https://support.apple.com/en-us/102277) determine the output. Direct Play describes the stream from the server. It cannot confirm HDMI timing.

A physical Apple TV 4K (3rd generation) running tvOS 27.2.1 reported 50 → 24 → 50 Hz with a silent 24/1 fps MP4 in the native full-screen player. The test sampled display link intervals and the screen refresh rate and observed two mode switches. It used a local file, with no Jellyfin playback reporting. This checks tvOS output timing. It does not measure processing inside the TV or cover 24000/1001 fps, HDR, or every IPTV stream.

## Regression tests

With the [local test fixtures](PLAYBACK.md) running, use these isolated simulator checks.

~~~sh
python3 scripts/check-simulator.py tv --only testRemoteLibrary
python3 scripts/check-simulator.py tv --only testRemoteGuide
~~~

The simulator can verify focus navigation. Check display mode changes on hardware.
