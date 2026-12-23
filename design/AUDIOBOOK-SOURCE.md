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

## Mac and Apple TV follow-up

The Mac walkthrough used a separate development app with a temporary vault and fictional services. Compare **00**, **01**, **02**, **03**, **06** and **08**.

- At 1,120 and 680 points wide, Home and the sidebar showed the same green Active status. Both opened the saved library. At the narrow width the adjacent M3U account name used two lines with an ellipsis in the sidebar. Its Online label and the audiobook status remained readable. A delayed catalogue response replaced the green marker with a spinner and Checking in both locations, then restored Active.
- Hiding removed both active shortcuts and left a Hidden row in Sources. Showing it again required no login. Switching to an empty profile cleared the status. Returning to the original profile restored it.
- The Mac Sources sheet initially followed the system language even when the sidebar used the chosen app language. Passing the current locale to the sheet fixed both English on a German system and German on an English system.
- Command-1 and Command-2 switched between Home and Library. Escape cancelled the removal prompt and closed management. With keyboard navigation off, moving down the sidebar reached Search and the search field took focus. Both entry points opened by pointer. Simulating the AppKit keyboard access flag in the test process left Home selected. The follow-up below uses the actual system setting.

On the tvOS 27.3 Apple TV 4K simulator, a temporary XCUITest used the simulated remote with English and German app languages, each opposite to the system language. After sign-in, navigate from Library to Settings in the sidebar. Move down from Network Folders, continue to Jellyfin and move back up. Both directions focused the single Audiobookshelf row. Select opened the saved library. Back restored focus to that row and Select reopened it. In German, hiding the last library returned to setup. The remote reached the saved **Ausgeblendet** row there. Re-enabling it restored exactly one **Aktiv** row in Settings without another login.

## Mac keyboard and VoiceOver review

Before changing the controls, replayed 15 transitions from **Mac 00** in Present, including **08 → 01**, **01 → 06 → 01**, hide and offline recovery. Use the same buttons, editor and return paths for the keyboard and VoiceOver. The schematic Back link returns to Sources. In the native sheet Escape should return to the opener and leave the selected destination unchanged. When the source disappears, keep Manage Sources reachable. The reading order should give the provider and current state together, with no separate stop for the dot or spinner. This is a Mac input review of the existing flow. It adds no destinations on touch devices or Apple TV.

With Keyboard navigation enabled in macOS, the existing controls supported the following checks in a narrow window with two fictional providers. The app ran in German and English, each with the opposite system language.

1. Use Command-1 and Tab through Home. M3U, Audiobookshelf and Manage Sources each took one stop. Shift-Tab returned to Audiobookshelf. Space opened the saved library and Escape restored focus to Audiobookshelf.
2. In German, use Space on **Hörbücher anzeigen**. Both shortcuts disappeared and focus moved to **Quellen verwalten**. Space opened Sources. Tab through Jellyfin, Emby and Plex to the hidden library. Open it, Shift-Tab to the switch and press Space. Both shortcuts returned with **Aktiv** after closing, without another login.
3. In English, simulate an unavailable catalogue. Home showed the retry view. Tab to Sources in the toolbar and press Space. The **Offline** row was reachable from both Plex and M3U. Space opened the editor with Refresh focused. After a successful retry and Escape, both the sidebar and Home exposed **Active**. The Home button opened and regained focus again.

VoiceOver spoke the comma between the provider and state in the original combined label. On Mac the shared source row now exposes the state as its accessibility value. The visible status stays in place. VoiceOver read **Aktiv**, **Ausgeblendet** and **Offline** with the provider and button role, once each, without speaking the separator. The M3U row retained the account name and Online value. The Mac build passed the compiler localization check with 885 keys.

These are native keyboard and spoken feedback checks. The automated Control-Option-Space chord was echoed as individual keys. Direct activation with that VoiceOver command remains unverified. The arrow-key path through Search still focuses its text field. Use the tested Home or toolbar path for keyboard access. Reduced motion and physical mobile and TV checks remain open.
