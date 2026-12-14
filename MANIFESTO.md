# One player for personal media and live TV

A film started on an iPhone should be ready to resume on Apple TV with the same soundtrack and subtitles. A favourite channel should still work when the server holding the film goes offline.

These two requirements shaped Kater’s [first designs](design/README.md). The [simulator tests](docs/SIMULATORS.md) now check playback continuity in both directions. The [alpha plan](ALPHA.md) defines the next milestone for Jellyfin and live TV on iPhone, iPad, Mac and Apple TV. The principles below also guide future support for Emby, Plex and CarPlay.

## One library, many sources

A single source should feel complete. Adding another should preserve one search, one set of favourites and one place to continue watching.

If two servers carry the same film, show it once when the match is reliable. Let people choose the edition, quality or source. If a server goes offline, keep the rest of the library usable.

Live TV deserves equal care. Add an M3U playlist or Xtream Codes account directly, bring in an XMLTV guide and see what’s on now and next. A favourite channel should be as easy to reach as the next episode.

## Each device gets its own design

Share the playback engine, source integrations and viewing state. Design the controls around the person holding them.

Apply product and design changes across all supported devices by default. Check each affected screen on every platform and document any exceptions. For example, show film and series titles in the system typeface on Home and detail pages. Keep the whole featured image in view and adapt the layout to the screen.

- **Apple TV** should work by feel. Focus moves predictably, Back returns to the previous screen, and playback controls fade away cleanly.
- **iPhone and iPad** should make it easy to browse by touch, take a download on a trip and keep watching in Picture in Picture.
- **Mac** should feel at home alongside other Mac apps, with real windows, menus, keyboard shortcuts and a player that stays light on the battery.
- **CarPlay** should keep playback going in every CarPlay vehicle. Watch a match on a supported display while parked. Pull away and the commentary continues without a break. Park again and the picture returns automatically, in sync with the sound, as soon as the car allows it. In cars without video support, keep audio, playback controls and voice commands available from the start.

VoiceOver, readable captions, sensible contrast and reduced motion belong in the first designs.

## The viewer decides

Follow the device language by default. Let people choose the interface language, the language of titles and descriptions, and whether to show original titles. Keep the library text when a translation is missing. Remember audio and subtitle choices independently.

Let people choose where search starts, what appears on Home and whether the next item plays. A queue someone built is a different decision from autoplaying a recommendation.

The player should open quickly, seek accurately and get out of the picture. Prefer direct playback when the device can handle it. When a stream fails, explain what happened and give the viewer a useful next step.

## Free to use, free to build

Kater adds no advertising. No subscriptions, in-app purchases, locked codecs or paid device tiers. No tracking or mandatory Kater account. People bring their own media and provider access. Viewing history stays on their devices and chosen servers unless they explicitly enable additional sync.

Kater’s [own code](NOTICE.md) uses the [Mozilla Public License 2.0](LICENSE). If someone improves how the player remembers a subtitle choice and shares a build with that change, the people using it should be able to see how it works.

With every release, publish the matching source and instructions that work from a clean checkout. Make decisions in public, welcome contributions and write release notes people can understand.

Keep the name and icon recognisable across platforms. Installation from the App Store should be straightforward for anyone, including people who have never used a code repository.

## The first milestone

Prove the experience with Jellyfin and direct IPTV first. On a real iPhone, Mac and Apple TV, play an episode, change the subtitle track, switch devices, resume in the right place and tune into a favourite channel. Repeat with one source offline. Measure startup time, channel changes and resume accuracy.

Bring Emby and Plex through the same test. Explore YouTube and other services later, where their integrations can respect the same commitments to privacy, control and reliable playback.

**The measure of success is how easily playback can resume on another device.**
