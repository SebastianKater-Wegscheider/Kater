# Live TV when the guide cannot refresh

A viewer opened Live TV on an iPhone with a saved schedule and an empty Favourites group. The message ran nearly to the display edge and repeated the same information. The instructions for an empty list read like an error. The original viewer screenshot stays private.

The viewer wants to watch a channel. Keep the group picker, search and guide available. Explain whether saved listings are still shown. Reload the affected guide without changing groups, navigating away or requiring a full channel refresh when a guide-only refresh is possible.

## Acceptance

- Align the status with the page margins. Use a short title, a localized timestamp when available and a separate retry action. Identify the source when several live providers are connected.
- Show a progress indicator and prevent another request while updating. On failure retain the last saved time and allow another attempt. On success remove the notice. With no saved listings, explain that the channels still work.
- Keep an empty favourites group distinct from a guide problem. Give the empty state a short heading and put the star instruction in supporting text. Preserve normal browsing and return paths.
- Cover iPhone, iPad, Mac and Apple TV. CarPlay does not render this screen.

## FigCraft review before implementation

> Keep Apple template elements inside eligible Apple UI mock-ups. See the [preview restrictions](previews/README.md).

Start at **00 Saved listings** in the local editable `design/Guide notice.figcraft` on [iPhone](previews/iphone-guide-notice.png), [iPad](previews/ipad-guide-notice.png), [Mac](previews/mac-guide-notice.png) or [Apple TV](previews/tv-guide-notice.png). The mobile and desktop pages use local Apple kits. The TV page is a focus study.

- Select Reload in 00 and simulate another failed request with F in 01. Retry from 04, finish in 01 and verify the notice disappears in 02. N models no saved data, M shows two sources and S isolates the empty group. Escape returns to the preceding study.
- Select the group in 00, choose All in 07 and open a station from 05. Return from 08 and switch back to Favourites. The diagram abstracts the wider group rail. In the app, the selected group and guide controls stay available during retry. An inline refresh has no modal or destructive step.
- Headless Present and the route check covered 80 steps, 40 reachable frames and 192 valid connections. The first exported mobile materials were dark behind dark navigation labels. Revised the label colours and repeated the walkthrough.

Use a quiet inset status row, a native button and a progress indicator. Keep the saved time visible, show the provider name for multiple live sources and use the platform’s empty-state title and description. No custom controls. Retain the existing full refresh in the toolbar.

## Comparison with the running app

Used fictional channels and schedules in a separate local test build. The [iPhone baseline](native/iphone-guide-notice-before.png) reproduced the viewer’s layout. The [Mac baseline](native/mac-guide-notice-before.png) centred a column of ungrouped text above both panes.

In the first native revision, a flexible container reserved space for multiple warnings around a single notice. The follow-up gives an ordinary notice its natural height and limits the scrolling area only for stacked notices and accessibility sizes. The mobile background follows the system’s secondary background colour. The native date includes the year. On Mac the reload control uses the standard button height.

| Surface | Previous layout | Design | Native revision |
| --- | --- | --- | --- |
| iPhone | [Before](native/iphone-guide-notice-before.png) | [FigCraft](previews/iphone-guide-notice.png) | [Saved guide and empty favourites](native/iphone-guide-notice.png) |
| iPad | [Before](native/ipad-guide-notice-before.png) | [FigCraft](previews/ipad-guide-notice.png) | [Saved guide and empty favourites](native/ipad-guide-notice.png) |
| Mac | [Before](native/mac-guide-notice-before.png) | [FigCraft](previews/mac-guide-notice.png) | [Saved guide and empty favourites](native/mac-guide-notice.png) |
| Apple TV | [Before](native/tv-guide-notice-before.png) | [FigCraft](previews/tv-guide-notice.png) | [Sidebar](native/tv-guide-notice.png) and [Reload focused above the lineup](native/tv-guide-notice-saved.png) |

On iPad the first revision touched the shaded sidebar. Added a 12-point gap at regular width. The compact layout already has space above the group picker. On tvOS the system sidebar dims the content while open. With the sidebar closed, the focused Reload action has dark text on a light background.

## Recovery checks

- A separate build hosted the native Mac view with nine fictional channels and a local XMLTV endpoint. The app requested the guide twice, with no channel list request. The first response was an HTML page. The second returned updated XMLTV listings. The check invoked the app’s refresh method directly.
- [During the request](native/mac-guide-notice-progress.png) the group and channels remained available. [After failure](native/mac-guide-notice-retry.png) the saved time was unchanged and Reload returned. [After recovery](native/mac-guide-notice-recovered.png) the warning disappeared and the schedule changed. Both attempts retained the channel IDs and selected group.
- All 13 guide cache tests passed in an isolated Swift package with the local HTTP fixture. The new regression covers a successful retry that returns an identical schedule. The success updates the timestamp and clears the warning even when the channel data stays the same.
- The first iPhone UI test stalled while connecting to the simulator. The repeat passed on an iPhone 17 Pro simulator with the app in German and the system language override in English. A temporary XCUITest tapped Reload, verified it was [disabled during the request](native/iphone-guide-notice-progress.png), waited for the failed response and tapped again. It verified that [Favourites stayed selected after success](native/iphone-guide-notice-recovered.png), then opened the group picker, selected All Channels and found [the updated list](native/iphone-guide-notice-channels.png).
- With an English interface and German system language override, checked [missing guide data](native/iphone-guide-notice-missing.png) in light appearance. Checked [larger accessibility text in dark appearance with increased contrast](native/iphone-guide-notice-large.png). Reload moves below the saved time and remains reachable. On Mac, compared a narrow English window and a wide German window, including multiple sources with a long name.
- On the Apple TV 4K simulator, a temporary remote test entered Live TV with an empty Favourites group. The focus moved from [Reload](native/tv-guide-notice-focus.png) down to [Guide](native/tv-guide-notice-below.png) and back up. Pressing Menu cleared the action’s focus. The remote test passed. The focused text stayed dark against the native light button.
- Verified the iPad spacing revision on an 11-inch iPad Pro simulator in portrait, both with empty Favourites in German and [saved programmes in English](native/ipad-guide-notice-dark.png). The host language override was opposite to the app language. The mobile UI checks used temporary launch arguments with fictional data, independent of any viewer’s account.

## Review status

All three Debug schemes built from an isolated snapshot using the distribution project’s native playback configuration, without the temporary fixture code. KaterMobile and KaterTV targeted the simulators. KaterMac targeted Apple silicon. The builds emitted localization data. The localization check passed for 957 entries, 125 dynamic keys and 772 compiler keys. The snapshot includes the final Live TV code and excludes subsequent independent edits to the metadata cache.

This review stays open for a VoiceOver pass, Reduce Motion, Mac keyboard traversal, iPad resizing, a complete guide and playback round trip, and verification with a viewer on physical devices. The simulator tests used a local fixture server. They do not establish why a particular provider’s guide failed to refresh.
