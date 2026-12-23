# Finding a connected audiobook library

**Review open for [#69](https://github.com/SebastianKater-Wegscheider/Kater/issues/69).** A listener can play books but cannot tell from Sources whether sign-in worked. The source picker always showed headphones. Home listed only the video and TV accounts. Keep the existing connection editor and expose the audiobook library for the current profile.

## Walkthrough before implementation

Start at **00 Sources** for iPhone, iPad, Mac or Apple TV in the local, editable `design/Audio source.figcraft`. The [iPhone sketch](previews/iphone-audio-source.png) uses original artwork and fictional connections. See [preview restrictions](README.md#design-sources-and-limits). Present exercised 108 transitions across four layouts. Navigation between review states is schematic. Preserve the native grouping of libraries and live TV.

- **07 → 00 → 08 → 01**. Connect, see Active in Sources, then open the same saved connection from the source overview. Use the existing management destination.
- **01 → 02 → 00**. Hide and show books again. Hidden is a saved connection with no active shortcut. Removing the last active source can return to setup.
- **01 → 03 → 00, 04, 05 or 09**. Refresh, recover offline, sign in again or inspect a connection issue. Indicate the state in text and keep addresses out of the list.
- **01 → 06 → 01 or 07**. Cancel removal or confirm and return to setup. Keep the current warning and cancellation action.

Use the green dot with Active for an enabled library. Cached books can appear before the first network response. Reserve Online for the existing providers. A visible text label also carries the state for people who cannot distinguish colours. Apple TV has a combined source list. Mac also has a sidebar. The separate iOS 15 Touch interface is outside this review.

## Native comparison

On a fresh iPhone simulator with a fictional library, Continue Listening already offered a book. In the same session Home omitted Audiobookshelf from Your sources and Sources still showed the setup headphones. Compare the source line in **00** and the shortcut in **08** with that starting point.

The native picker keeps its section headers, chevrons and Back button. The overview opens the existing editor as a sheet with Close. The first implementation left a gap between the name and Active where tapping did nothing. The entire row now has a rectangular hit area. If the two labels do not fit on one line, the state can sit below the name. The progress spinner and dot are decorative. The accessible row carries the provider name and state. No new account fields or additional server checks are needed.

The Mac sidebar uses the same active shortcut. The combined Apple TV list keeps the server address prompt before sign-in. CarPlay has no source editor. The standalone Touch interface uses a separate picker.

## Verification and gaps

- On iOS 27.3 the iPhone simulator passed the full listening flow in English on a German system in light appearance and in German on an English system in dark appearance with increased contrast. The first German attempt ran without its test service and stopped at login. With the service available, **Aktiv** appeared beside the same library on both screens. Both languages passed playback, return from management, hide, cancel removal and confirm removal. The list returned to setup without an active marker.
- A separate English iPhone run used a temporary loopback fixture to change catalogue responses between refreshes. A 503 produced **Offline**, rejected credentials and rejected renewal produced **Sign in**, and a missing endpoint produced **Check**. Each successful retry restored **Active**. The orange dots and their labels fit without truncation. These simulated faults were a local experiment. The checked-in listening tests use the ordinary fixture.
- On the 11-inch iPad simulator, hiding the last library revealed setup behind the open source sheet. Both controls shared the same test identifier. A distinct provider identifier targets the visible row. The repeated English walkthrough passed from setup through removal in dark appearance with increased contrast and extra-extra-large text. Both labels fit in the sheet.
- The iOS and tvOS test builds and German catalogue checks passed, including 916 compiler keys across both builds. Swift built the Mac app and 226 tests passed. Another 46 tests require dedicated media, provider, storage or account fixtures and were skipped.

Keep the review open for a physical device, spoken VoiceOver, reduced motion, the transient Checking state, re-enabling a hidden library, profile switching, mixed providers and long account names. Mac keyboard and resizing checks and Apple TV remote focus in both directions still need native review.
