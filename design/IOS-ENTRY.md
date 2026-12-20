# Switching between Home, Library and Live TV

> Keep Apple template content inside eligible Apple UI mock-ups. Do not extract it. See the [preview restrictions](previews/README.md) before sharing.

## Task and acceptance criteria

Start with a connected library and a channel list. Resume the featured title, return, open Library and choose TV Shows. Switch to Live TV, open the guide and close it. Return to Library, then Home.

- The three roots need a consistent title, content edge and Sources position at each width. All labels should fit. The featured action, media picker and channel selector should be usable immediately.
- Opening and dismissing Sources, Collections or Surprise Me should return to the current context. Tab switches should preserve the media type, filters and playback progress.
- Check empty results, missing guide data, recovery, both languages, narrow and wide layouts, appearance, larger text, keyboard navigation and VoiceOver.

This change covers iPhone and iPad. Search retains its field and results. The window toolbar on Mac, remote focus on Apple TV and CarPlay navigation have separate designs.

## FigCraft review

Open the local editable `design/Kater iOS Navigation.figcraft`, page **Kater · iOS**. Use **Present** from frames **00 Home**, **01 Library**, **02 Live**, **07 Offline**, **27–29** and **34** on iPad, or **54 Large text**. The first review covered 54 frames. The final CLI Present pass covered 55 frames with 437 valid connections including Escape. Verified 16 tap paths independently of Escape, including Sources from each tab, both Library tools, empty filters, channel search, guide, playback, retry and return. The mock-ups use Apple kit materials, drawn symbols and fictional artwork. Native captures use loopback fixtures, so counts, artwork and programme times differ.

## What changed during review

1. **Baseline.** On iPhone the old Library placed two icons in a separate row taking 44 pt plus 18 pt spacing. Home and Library had large headings with 24 pt content margins. Live TV changed to a small centred title and 14 pt margins when channels arrived. We grouped contextual actions with Sources and kept filters beside the content.
2. **Tab placement.** In the first iPad run, integrating tabs and actions suppressed the title. A leading item truncated Mediathek to “Me…” and sent actions into overflow. The viewer also questioned reaching up to switch tabs. Reworked frames 27–53 and repeated Present. The native tab bar now uses compact width for its own layout. Each navigation stack receives the real window width, preserving the wide grid and the Live TV group column. The bottom bar removes the iPad switch to an app-wide sidebar.
3. **Spacing.** The viewer found the first bottom-bar layout crowded against the status area and media picker. The next review added space above the tablet stack and increased the gap before content to 24 pt at regular width, 18 pt on phones and 12 pt in short windows. Side margins are 20 pt and 16 pt respectively for regular and compact widths.
4. **iPhone title.** The viewer also found the single-row phone heading cramped. Compared it with Files → Recents in the iPhone simulator and [Apple’s toolbar guidance](https://developer.apple.com/design/human-interface-guidelines/toolbars). Revisited frames 00–02 and 54 in Present. The phone now uses a native large title below the actions in portrait. Wide and short windows keep a single row. The three Library actions fit above the title without an extra menu.
5. **Larger text.** The group picker floated in the middle on Live TV. Frame 54 aligns the stacked tools with the heading and station names. The system provides the controls, gesture handling and focus behaviour.

## iPhone comparison

| Destination | Before | FigCraft | Simulator |
| --- | --- | --- | --- |
| Home | ![iPhone Home, before](native/iphone-entry-home-before.png) | ![iPhone Home, proposed](previews/iphone-entry-home.png) | ![iPhone Home, after](native/iphone-entry-home.png) |
| Library | ![iPhone Library, before](native/iphone-entry-library-before.png) | ![iPhone Library, proposed](previews/iphone-entry-library.png) | ![iPhone Library, after](native/iphone-entry-library.png) |
| Live TV | ![iPhone Live TV, before](native/iphone-entry-live-before.png) | ![iPhone Live TV, proposed](previews/iphone-entry-live.png) | ![iPhone Live TV, after](native/iphone-entry-live.png) |

## iPad comparison

| Destination | Before | FigCraft | Simulator |
| --- | --- | --- | --- |
| Home | ![iPad Home, before](native/ipad-entry-home-before.png) | ![iPad Home, proposed](previews/ipad-entry-home.png) | ![iPad Home, after](native/ipad-entry-home.png) |
| Library | ![iPad Library, before](native/ipad-entry-library-before.png) | ![iPad Library, proposed](previews/ipad-entry-library.png) | ![iPad Library, after](native/ipad-entry-library.png) |
| Live TV | ![iPad Live TV, before](native/ipad-entry-live-before.png) | ![iPad Live TV, proposed](previews/ipad-entry-live.png) | ![iPad Live TV, after](native/ipad-entry-live.png) |
## Larger text on iPhone

| Before | FigCraft | Simulator |
| --- | --- | --- | --- |
| Home | ![iPhone Home, before](native/iphone-entry-home-before.png) | ![iPhone Home, proposed](previews/iphone-entry-home.png) | ![iPhone Home, after](native/iphone-entry-home.png) |
| Library | ![iPhone Library, before](native/iphone-entry-library-before.png) | ![iPhone Library, proposed](previews/iphone-entry-library.png) | ![iPhone Library, after](native/iphone-entry-library.png) |
| Live TV | ![iPhone Live TV, before](native/iphone-entry-live-before.png) | ![iPhone Live TV, proposed](previews/iphone-entry-live.png) | ![iPhone Live TV, after](native/iphone-entry-live.png) |

## iPad comparison

| Destination | Before | FigCraft | Simulator |
| --- | --- | --- | --- |
| Home | ![iPad Home, before](native/ipad-entry-home-before.png) | ![iPad Home, proposed](previews/ipad-entry-home.png) | ![iPad Home, after](native/ipad-entry-home.png) |
| Library | ![iPad Library, before](native/ipad-entry-library-before.png) | ![iPad Library, proposed](previews/ipad-entry-library.png) | ![iPad Library, after](native/ipad-entry-library.png) |
| Live TV | ![iPad Live TV, before](native/ipad-entry-live-before.png) | ![iPad Live TV, proposed](previews/ipad-entry-live.png) | ![iPad Live TV, after](native/ipad-entry-live.png) |
### Larger text

The first accessibility-size capture centred the Live TV group picker in the available width. In FigCraft **54 Large text**, stack the tools under the picker and align the whole group with the heading and station names. Keep the existing labelled buttons, order and hit targets. Reviewed the additional Present start before changing the layout. The final file has 55 frames and 437 valid connections.

| Before | FigCraft | Simulator |
| --- | --- | --- |
| ![Centred group picker](native/iphone-entry-large-before.png) | ![Leading group picker](previews/iphone-entry-large.png) | ![Larger text and increased contrast](native/iphone-entry-large.png) |

## Native verification

Built KaterMobile in Debug from the AVPlayer-only project on Xcode 27.2 with `SWIFT_EMIT_LOC_STRINGS=YES`. Ran `scripts/check-localizations.py` against its build intermediates. It passed with 953 entries, 125 dynamic keys and 721 compiler keys.

| Check | Observation |
| --- | --- |
| iPhone 17e and 11-inch iPad Pro, iOS and iPadOS 27.2 simulators | Tested German over English and [English over German](native/iphone-entry-library-en.png). The language overrides are launch arguments. The screenshots use fixed fictional media, including a station with no listings. |
| EntryScreens and EnglishEntryScreens | Switched roots, checked bottom placement and the Sources button position, opened and closed the guide, returned to the selected series and then Home. The German test also opened and dismissed Sources on each tab. |
| LibraryToolbar | Opened Collections, went back, presented Surprise Me and dismissed it. Verified the movie remained available. |
| Discovery and LiveLineup | Checked the Library genre filter and reset, future broadcasts, group search, channel search and guide. These passed during the layout iterations. |
| HeroNavigation | The original test read the offscreen neighbour after paging. A control run against the initial build showed page two on screen while the accessibility tree contained both cards. The test now checks the visible card and its play button. Paging, alignment, both detail entry points, return, reverse paging and playback passed on rerun. |
| [Larger type](native/iphone-entry-library-large.png) | Verified the German phone flow with the accessibility-medium content size, dark appearance and increased contrast. The large title and all three actions fit. |

## Open review

Viewer feedback concerned tab placement and spacing. There was no uncoached task observation. Real hardware reachability, VoiceOver order, keyboard navigation, reduced motion, landscape and live window resizing still need review. Also check offline recovery, multiple servers, locally saved downloads and position sync with a returning viewer. The simulator tests cover specific flows and fixture data.
