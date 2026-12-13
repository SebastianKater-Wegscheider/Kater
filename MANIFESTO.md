# One player for the media you choose

Start a film on the train. Pause it when you get home. Pick up the Apple TV remote and find the film waiting, at the right second, with the original soundtrack and the subtitles you chose. When the match starts, switch to live TV without leaving the app.

That evening is our design brief.

We’re building a free, fully open-source media player in Swift for iPhone, iPad, Mac, Apple TV and CarPlay. It brings Jellyfin, Emby, Plex and IPTV together. People should be able to use it every day without having to think about which server, playlist or device holds what they want to watch.

## One library, many sources

Connect one source and the app should already feel complete. Connect three and you should still have one search, one set of favourites and one place to continue watching.

If two servers carry the same film, show it once when we can match it reliably. Let people choose the edition, quality or source. If a server goes offline, keep the rest of the library usable.

Live TV deserves equal care. Add an M3U playlist or Xtream Codes account directly, bring in an XMLTV guide and see what’s on now and next. A favourite channel should be as easy to reach as the next episode.

## Each device gets its own design

Share the playback engine, source integrations and viewing state. Design the controls around the person holding them.

Apply product and design changes across all supported devices by default. Check each affected screen on every platform and document any exceptions. For example, show film and series titles in the system typeface on Home and detail pages. Keep the whole featured image in view and adapt the layout to the screen.

- **Apple TV** should work by feel. Focus moves predictably, Back takes you where you expect, and playback controls fade away cleanly.
- **iPhone and iPad** should make it easy to browse by touch, take a download on a trip and keep watching in Picture in Picture.
- **Mac** should feel at home alongside other Mac apps, with real windows, menus, keyboard shortcuts and a player that stays light on the battery.
- **CarPlay** should keep playback going in every CarPlay vehicle. Watch a match on a supported display while parked. Pull away and the commentary continues without a break. Park again and the picture returns automatically, in sync with the sound, as soon as the car allows it. In cars without video support, keep audio, playback controls and voice commands available from the start.

VoiceOver, readable captions, sensible contrast and reduced motion belong in the first designs.

## The viewer decides

Follow the device language by default. Let people choose the interface language, the language of titles and descriptions, and whether to show original titles. Keep the library text when a translation is missing. Remember audio and subtitle choices independently.

Let people choose where search starts, what appears on Home and whether the next item plays. A queue someone built is a different decision from autoplaying a recommendation.

The player should open quickly, seek accurately and get out of the picture. Prefer direct playback when the device can handle it. When a stream fails, explain what happened and give the viewer a useful next step.

## Free to use, free to build

No ads of our own. No subscriptions, in-app purchases, locked codecs or paid device tiers. No tracking or mandatory account with us. People bring their own media and provider access. Viewing history stays on their devices and chosen servers unless they explicitly enable additional sync.

Publish the complete app under an open-source licence, with build instructions that work from a clean checkout. Anyone should be able to inspect, modify and build the same player we ship. Make decisions in public, welcome contributions and publish release notes people can understand.

We want a recognisable identity and a straightforward App Store install on every supported platform. A family member should be able to get the player without ever opening GitHub.

## The first milestone

Prove the experience with Jellyfin and direct IPTV first. On a real iPhone, Mac and Apple TV, play an episode, change the subtitle track, switch devices, resume in the right place and tune into a favourite channel. Repeat with one source offline. Measure startup time, channel changes and resume accuracy.

Bring Emby and Plex through the same test. Explore YouTube and other services later, where their integrations can respect the same commitments to privacy, control and reliable playback.

**Our measure of success is how little work it takes to get back to what you were watching.**
