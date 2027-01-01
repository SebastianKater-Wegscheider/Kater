# Watch, Listen and Discover

A film started on an iPhone should be ready to resume on Apple TV with the same soundtrack and subtitles. A favourite channel should still work when the server holding the film goes offline. Someone who only plays music should feel at home in Kater from the first album.

These are the principles behind our [designs](design/README.md) and [roadmap](ROADMAP.md).

**Home** should feel like coming back to your own collection. Show the episode you paused, the book you are halfway through and albums, playlists or artists you have returned to lately. Help people find something else they might like in their own library. Leave room for a title, remaining time and progress without crowding the artwork.

**Watch** should open close to the next episode, the live match or the film saved for the train. Keep a favourite channel one action away and make the guide easy to find.

**Listen** should give music and audiobooks equal care. Browse an artist’s releases, play the live edition and put a song next. Collapse the player to keep browsing. Start a book at the saved chapter and come back to the same music queue. The lock screen should always control what is playing.

**Discover** begins in Search. Give each kind of media its own row of matches. Omit empty rows and keep the query and selection when someone comes back. An unheard album, a new series and the next book in a collection should be easy to find before opening an outside catalogue.

On an iPhone with a mixed library, give Home, Library, Live TV and Music familiar places beside a separate magnifying glass. Put new films, series and audiobooks side by side in importance and give each a direct route to the whole collection. A music-only profile needs fewer destinations.

## One library, many sources

A single source should feel complete. Adding another should preserve one search, one way to reach favourites and a clear way to resume each activity. Show the destinations that make sense for the profile. A temporary outage should never rearrange them.

If two servers carry the same film, show it once when the match is reliable. Let people choose the edition, quality or source. If a server goes offline, keep the rest of the library usable.

Live TV deserves equal care. Add an M3U playlist or Xtream Codes account directly, bring in an XMLTV guide and see what’s on now and next. A favourite channel should be as easy to reach as the next episode.

## Each device gets its own design

Keep the native feel of Kater as it grows. Share playback and library state across the app. Use each platform’s navigation, typography, controls and materials. Let artwork carry the character of an album or film.

Compare new designs with the same task in today’s app. Can someone still reach a channel, dismiss the player and get back to the same row by feel? Explain any extra step or custom control and test it with the people who will use it.

Apply product and design changes across all supported devices by default. Check each affected screen on every platform and document any exceptions. For example, show film and series titles in the system typeface on Home and detail pages. Keep the whole featured image in view and adapt the layout to the screen.

- **Apple TV** should work by feel. Focus moves predictably, Back returns to the previous screen, and playback controls fade away cleanly.
- **iPhone** should keep familiar tabs, toolbar actions and the back gesture. Keep the mini-player within reach and let video continue in Picture in Picture.
- **iPad** should make room for a sidebar and the collection beside it. Keep the selection when a window narrows or rotates.
- **Mac** should feel at home alongside other Mac apps, with real windows, menus, keyboard shortcuts and a player that stays light on the battery.
- **CarPlay** should keep playback going in every CarPlay vehicle. Watch a match on a supported display while parked. Pull away and the commentary continues without a break. Park again and the picture returns automatically, in sync with the sound, as soon as the car allows it. In cars without video support, keep audio, playback controls and voice commands available from the start.

VoiceOver, readable captions, sensible contrast and reduced motion belong in the first designs.

## The viewer decides

Connecting a library should be enough to play what is there. Ask before sending a search to a wider catalogue. Keep Saved for Later private and local. Marking a favourite or editing a playlist must never request missing media.

A request should say exactly what will be sent and where. Ask for one song, selected seasons or a particular narration. Show personal progress in Discover and on the original item. Play the selected recording from the listener’s library or an authorised stream for that account. Let the listener decide whether to wait for playback after a request. Leaving the page must stop the wait. Keep browsing and preparing the next song separate from requesting music.

Follow the device language by default. Let people choose the interface language, the language of titles and descriptions, and whether to show original titles. Keep the library text when a translation is missing. Remember audio and subtitle choices independently.

Let people choose where search starts, what appears on Home and whether the next item plays. A queue someone built is a different decision from autoplaying a recommendation.

The player should open quickly, seek accurately and get out of the picture. Prefer direct playback when the device can handle it. When a stream fails, explain what happened and give the viewer a useful next step.

## Free to use, free to build

Kater adds no advertising. No subscriptions, in-app purchases, locked codecs or paid device tiers. No tracking or mandatory Kater account. People bring their own media and provider access. Viewing and listening history stays on their devices and chosen servers unless they explicitly enable additional sync.

Kater’s [own code](NOTICE.md) uses the [Mozilla Public License 2.0](LICENSE). If someone improves how the player remembers a subtitle choice and shares a build with that change, the people using it should be able to see how it works.

With every release, publish the matching source and instructions that work from a clean checkout. Make decisions in public, welcome contributions and write release notes people can understand.

Keep the name and icon recognisable across platforms. Installation from the App Store should be straightforward for anyone, including people who have never used a code repository.

## How we judge the experience

Repeat the [original handoff](docs/SIMULATORS.md) with a real iPhone, Mac and Apple TV. Change subtitles, resume on another device and tune a favourite channel. Repeat with one source offline. Measure startup time, channel changes and resume accuracy.

Then play an album, rearrange two songs, continue a book and return to the album. Check what happens when the same song appears twice, a different narrator becomes available or someone else picks up the remote.

**People should be able to change what they watch or listen to without losing their place.**
