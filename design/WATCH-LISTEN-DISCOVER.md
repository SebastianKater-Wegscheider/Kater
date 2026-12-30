# Watch, Listen and Discover across profiles

**First prototype · 30 December 2026 · [#188](https://github.com/SebastianKater-Wegscheider/Kater/issues/188) remains open.** Can a listener find the studio album, change the next song and return after a book and a live channel? Can someone who watches every day still reach a favourite in one action from Watch? The study compares where Library belongs and whether Home should be the first destination for a mixed household. It makes no change to the app.

## Starting point in Kater

On revision `645c0a0`, the English iPhone welcome asks what to watch. Jellyfin, Emby and Plex fill most of the first screen. A listener needs a way to recognise music or books before choosing a service. With one fictional M3U lineup, Home exposes Files & Folders and Manage Sources. Home, Library, Live TV and Search sit in the tab bar. The Live TV screen offers the group, Search and Guide directly above the channel list.

These observations come from three local captures of the Debug AVPlayer app on a fresh iPhone 17 simulator running iOS 27.3. To repeat, build KaterMobile from `testflight.yml` with normal simulator signing. Launch once without arguments, again with `--lineup-fixture`, then with `--lineup-fixture --live-tab`. The last launch selects the tab directly. It measures neither taps nor tuning time. An unsigned first launch produced a Keychain error, so the baseline uses the signed simulator build.

Use the earlier [iPhone and iPad entry screens](IOS-ENTRY.md), [book controls and return paths](LISTENING-PLATFORMS.md), [Apple TV guide return](GUIDE-RETURN.md) and [offline library](DOWNLOADS.md) to compare tasks. Those captures predate this study. Keep first setup, last-source removal and Settings coordinated with [#118](https://github.com/SebastianKater-Wegscheider/Kater/issues/118), [#126](https://github.com/SebastianKater-Wegscheider/Kater/issues/126) and [#139](https://github.com/SebastianKater-Wegscheider/Kater/issues/139).

## What should feel familiar

The first study gave each row a card, used text-only tabs and put a server action on Listen. In the rendered frames, books and albums looked like settings. Kater’s existing accessory was easier to distinguish from navigation. The revision keeps navigation quiet, gives albums a shelf and carries the current book’s progress above it. Selecting *Saltwater* now reveals the test outage in context.

| Current Kater reference | Revised FigCraft frame | What to check in SwiftUI |
| --- | --- | --- |
| [iPhone audiobook accessory](native/iphone-audiobooks-mini.png) and [expanded player](native/iphone-audiobooks-english.png) | [K023 · Listen](previews/modes-playing.png) and [K002 · Now Playing](previews/modes-play.png) | Keep the large title, symbol tabs and compact Sources toolbar. Use a single native accessory above the tabs. Tap the title to expand, then dismiss the sheet without stopping or resetting selection. A music queue needs Next where a book currently has Stop. Keep Stop discoverable in the expanded player. |
| [iPad Home](native/ipad-entry-home.png) | [K093 · Listen](previews/modes-pad.png) | Compare the existing bottom tabs with an adaptive sidebar. Preserve the selection, accessory and album position as the window narrows. Keep Library reachable from the compact layout. |
| [Mac Home](native/mac-listening-home.png) and [compact player](native/mac-listening-mini.png) | [K147 · Active queue](previews/modes-desktop.png) | Keep the title bar, source commands and a slim player anchored to the content. Verify keyboard focus between sidebar, shelf and transport, including the reverse path. |
| [Apple TV Continue Listening](native/tv-listening-home.png) | [K193 · Watch](previews/modes-watch.png) and [K241 · Listen](previews/modes-tvmix.png) | Compare full-width row focus with focus on an individual channel or album. A selected destination and focused item must look distinct. Select should tune North TV directly. Back should restore focus there. |

The drawings use original symbol approximations, Helvetica Neue and static surfaces. The proposed top navigation on TV and wide sidebar on iPad need comparison with Kater’s existing controls. Use the platform’s own tab, list, split view, toolbar, material, text styles and focus behaviour in the app. No custom navigation control is proposed. Compare the rendered result with the same task in today’s app at each size before deciding.

## Native app and FigCraft side by side

The left column uses earlier Kater captures with fictional libraries. The right column shows the proposed experience. Content, language and screen sizes vary. Compare the placement and purpose of the controls here. Repeat the same task with matching settings before accepting a design.

### iPhone

| Kater · Audiobooks | FigCraft · Music |
| --- | --- |
| <img src="native/iphone-audiobooks-mini.png" width="300" alt="Kater book player above four symbol tabs"> | <img src="previews/modes-playing.png" width="300" alt="Listen with an active song above four symbol tabs"> |
| <img src="native/iphone-audiobooks-english.png" width="300" alt="Book sheet with chapter, timed skips, speed and sleep timer"> | <img src="previews/modes-play.png" width="300" alt="Music sheet with track controls, audio route and Playing Next"> |

Keep the same dismissal gesture, artwork position and transport order. The draft scrubber has a smaller thumb than the book player. Use the system slider and check touch and VoiceOver adjustment. Keep chapter controls and the sleep timer with the book. Check that the music player returns to the original row without starting a second stream.

### iPad, Mac and Apple TV

| Kater · Existing navigation | FigCraft · Listen |
| --- | --- |
| ![iPad Home with compact tabs](native/ipad-entry-home.png) | ![iPad Listen with a sidebar](previews/modes-pad.png) |
| ![Mac compact audiobook player](native/mac-listening-mini.png) | ![Mac window with a bottom music player](previews/modes-desktop.png) |
| ![Apple TV focus on the current book](native/tv-listening-home.png) | ![Apple TV focus on an album below the current book](previews/modes-tvmix.png) |

On iPad, resize while inside an album and return to it after hiding the sidebar. On Mac, use only the keyboard to reach the player, then return to the selected album. On Apple TV, compare entering the content directly with moving through the top destinations. Reject a layout that adds a detour to resume the current book or tune a favourite channel. Check the smaller secondary labels at viewing distance.

### Keep direct access to audiobooks on TV

| Kater · TV simulator at `5c41c21` | C · Returning to the book in K456 |
| --- | --- |
| ![Current book with time left, progress and an adjacent All Audiobooks action](native/tv-listening-card-1.jpg) | ![Home showing the current book above a music shelf with the book focused](previews/modes-home-tv-book.png) |

The [current native row](TV-LISTENING-CARD.md#native-review) gives the cover 184 points, makes time left explicit and puts All Audiobooks one move to the right. [Back restores the previous focus](native/tv-listening-card-4.jpg). The earlier draft shrank the cover, showed an unexplained time and omitted the collection action. K456 now keeps a 184-point square, a prominent title and **44 min left** for an example at 18:42 with 43:38 remaining. The complete card resumes the book. Its neighbour opens the library without starting playback.

| Focus on All Audiobooks | Audiobook shelf | Compact equivalent |
| --- | --- | --- |
| ![German TV shortcut with focus](previews/modes-home-tv-all.png) | ![TV book library with a separate resume action](previews/modes-home-tv-books.png) | ![iPhone collection reached from All](previews/modes-home-books.png) |

In Present, choose Continue Listening to simulate moving focus to the TV book. Select the card and collapse the player. Open **All Audiobooks** or **Alle Hörbücher**, then Back. Focus should return to that shortcut. Choose the heading above the music shelf from either control to illustrate moving down. On iPhone the short **All** or **Alle** action sits beside Continue Listening. Check that VoiceOver announces the complete destination. Verify the TV directional transitions with a real remote.

### Continue Watching in widescreen

| First episode | Another episode on the same shelf |
| --- | --- |
| <img src="previews/modes-home.png" width="300" alt="Blue Line in a widescreen card on iPhone"> | <img src="previews/modes-home-video.png" width="300" alt="Silver Bay at the other end of the shelf"> |

The original fixed-height posters cropped the landscape too tightly in wide windows. In C each episode uses a **16:9** frame. The first card measures 320 × 180 on iPhone, 416 × 234 on iPad, 336 × 189 on Mac and 672 × 378 on TV. Choose the exposed edge to move to *Silver Bay*, resume and return. The second episode stays in view. Choose the previous edge to go back to *Blue Line*. The artwork is clipped by the shelf viewport at its edges. Keep the ratio as the window changes and let portrait posters use their own proportions elsewhere.

The first active-player render covered a favourite on iPad and the album captions on Mac. Compare the [iPad with playback](previews/modes-home-pad-playing.png) and [Mac with playback](previews/modes-home-mac-playing.png). These frames simulate a shorter toolbar and another vertical position. The iPad also illustrates a narrower 352 × 198 card. In the app prefer scrolling to resizing cards just because the player appeared. Test that selecting a new episode never starts audio underneath it.

## Proposed Home for a mixed household

I recommend C for the next round of testing. Keep Home, Watch, Listen, Discover and Search in that order. Home answers “What can I pick up again?” Watch and Listen open the full collections. Discover is where the person goes for something new or to follow a request. Keep the existing choice of starting destination and saved Home row order. A profile with only music can still open straight into its library.

### What the Apple references suggest

| Reference | What stands out | What to try in Kater |
| --- | --- | --- |
| [Music on iPhone](https://support.apple.com/guide/iphone/get-personalized-recommendations-iph2b1748696/27/ios/27) | In the Home example, the top pick has more space than the smaller Recently Played covers. Part of the next cover remains visible. The song stays in a compact player above the tabs. | Give the music row room for recognisable covers and a glimpse of the next item. Use the existing player position for the active track. |
| [Apple TV browsing](https://support.apple.com/guide/tvapp/find-things-to-watch-atvbb35c9fc3/web) and [navigation](https://support.apple.com/guide/tvapp/navigate-the-apple-tv-app-atvb5e608b5e/web) | The featured artwork leads. Continue Watching returns directly to playback, and a collection title can lead to more items. | Give a resumable episode a wide image, one play action and a progress indicator. Try a section title link only when a full collection exists. |
| [Apple’s tab bars](https://developer.apple.com/design/human-interface-guidelines/tab-bars) and [materials](https://developer.apple.com/design/human-interface-guidelines/materials) | The mini-player can share the navigation area. System materials keep controls visually separate from the media. | Keep one native player accessory. Use the system toolbar, tabs and sidebar. Leave section backgrounds plain and let Kater’s artwork supply the colour. |
| [Apple’s scroll views](https://developer.apple.com/design/human-interface-guidelines/scroll-views) and [collections](https://developer.apple.com/design/human-interface-guidelines/collections) | A partial edge signals more content. Focus and hover need space around each image. | Use a horizontal shelf inside a vertically scrolling page. Keep focus clear at both ends. Returning from a detail should restore the selected cover, even after a refresh. |

Compare these published examples with the [existing Home and Library views](IOS-ENTRY.md) and [listening controls](LISTENING-PLATFORMS.md). The study uses fictional media and original drawings. A static drawing cannot demonstrate system materials, scrolling physics or focus movement.

### Spacing and behaviour to test

- **Let Home scroll vertically.** Try 24–32 points between iPhone sections and 10–14 from heading to content at standard type size. These are starting values for this study. Place book progress on its own line below the time. Allow more space for longer labels and larger text. Let the page grow vertically before shrinking artwork, text or controls.
- **Keep the first action obvious.** Selecting an episode, current book or favourite channel resumes playback or tunes directly. Selecting an album, playlist or artist opens that collection. Starting playback is a separate choice. Keep the current queue intact while browsing.
- **Choose useful listening history.** Show the collections the listener played from, most recent first. Avoid turning one track into three adjacent entries for its album, artist and playlist. Show the album artist, playlist owner or item type when it helps distinguish entries. Omit empty sections. Keep an existing row stable if its server briefly goes offline.
- **Protect the last row.** Check the page with and without the player, with VoiceOver and at larger text sizes. The last item must scroll fully clear of the controls. The compact mixed layout needs a scroll to reach Favourite Channels. For someone who primarily watches live, test their saved channel row first or their preferred start destination. Require one action from launch to tune a favourite in that profile. Count scrolls and focus moves separately.
- **Use the available width.** On iPad and Mac, reveal more covers as the window grows. Keep the sidebar selection and scroll position when it narrows. On TV, use native directional focus and allow the focused cover to grow without obscuring its neighbour or caption.

## Compare three layouts for a mixed household on iPhone

Each column shows the first destination in that test. A and B start in Listen to compare two paths to Library. C tests a household that starts in Home. The choice remains open.

| A · Library inside Listen | B · Library alongside Discover | C · Home first |
| --- | --- | --- |
| ![Four destinations and a Library action](previews/modes-listen.png) | ![Five destinations including Library](previews/modes-alternate.png) | ![Five destinations including a shared Home](previews/modes-home.png) |

**What belongs on Home?** Resume an episode or a book, browse music recently played by the active profile and tune a favourite channel. Keep full collections inside [Watch](previews/modes-home-watch.png) and [Listen](previews/modes-home-listen.png). Use Discover for something new.

### Browse music before starting playback

| Start | Scroll sideways | Select an artist | Play and collapse |
| --- | --- | --- | --- |
| ![Album and playlist with the next portrait peeking in](previews/modes-home.png) | ![Mara Vale and Night Windows at the end of the shelf](previews/modes-home-shelf.png) | ![Mara Vale with an explicit Play action](previews/modes-home-artist.png) | ![Same shelf position with Red Ferry in the mini-player](previews/modes-home-music.png) |

The old single-song shortcut made Home repeat the mini-player. **Recently Played** now shows square albums and playlists alongside round artist portraits. Open *Harbour Lights*, [*After Hours*](previews/modes-home-playlist.png) or *Mara Vale* without starting playback. Back should restore the selected item. Choose Play to start the first song. Collapsing the player keeps the collection in view and puts the current track in the accessory. Reopen it from the track title.

Two covers and part of the next one fit across this iPhone. The wider gaps between sections keep the book’s progress clear of the music heading. Compare [Zuletzt gespielt in German](previews/modes-home-de.png) with [the lower position on Home](previews/modes-home-lower.png). A favourite channel now takes a scroll and a tap from the compact start. Test a saved Live TV first order or preferred starting destination separately. Someone who normally tunes a favourite should still be able to do that in one action.

### Activation counts in the prototype

| Task from the illustrated start | A | B | C |
| --- | --- | --- | --- |
| Resume *The Glass Ferry* | 1 | No playback link in this comparison | 1 |
| Tune North TV | 2 via Watch | Watch path pending | 1 after scrolling on iPhone, 1 on wider screens |
| Resume *Blue Line* directly | No direct shortcut here | No direct shortcut here | 1 |
| Play *Harbour Lights* | 2 | Album path pending | 2, open the album and choose Play |
| Play a playlist or artist | Path pending | Path pending | 2, plus a horizontal scroll for the artist on iPhone |
| Open the music library | 1 in Listen | 1 via the Library tab | 2 via Listen, then Library |

Counts exclude scrolling, focus moves, loading and player setup. Watch, Listen, Discover and Search each take one activation from Home. C adds a step to reach the music library from launch and gives each tab less space than A. A music-only household can still start directly in its library.

### Walk C in Present

| Platform | Home EN / DE | What to inspect |
| --- | --- | --- |
| iPhone | K280 / K307 | Resume the episode and return. Choose the space below the music captions to simulate scrolling down. Tune North TV, return and choose Home to go back to the top. |
| iPad | K334 / K361 | Compare [Home with a sidebar](previews/modes-home-pad.png) and the existing [iPad Home](native/ipad-entry-home.png). Open Watch, then Library. Go back to Watch and choose Home. Repeat with Listen. |
| Mac | K388 / K415 | In the [wide window](previews/modes-home-mac.png), the episode and channel share the first row. Open Discover and Search in turn. Use Home to return each time. Check keyboard movement between the sidebar, shelf and player in both directions in a native build. |
| Apple TV | K442 / K469 | Enter content on *Blue Line*. After tuning North TV, check [focus on the channel](previews/modes-home-tv.png). Choose Recently Played to simulate moving down. Compare [return to the book](previews/modes-home-tv-book.png) with [return to the artist](previews/modes-home-tv-focus.png). Choose Home to simulate moving back up. |

On all four layouts, choose the exposed artwork at either edge to simulate moving between two horizontal positions. In the native app, use horizontal scrolling on touch devices and a trackpad. Try Left and Right on the keyboard or remote, then Select and Back. Verify that focus follows the same collection, the page stays at the same vertical position and the player never hides the labels. Keep destination selection distinct from item focus.

The first TV draft crowded progress against the book metadata. The 1920 × 1080 layout drops the redundant Home heading and separates video and music into two scroll positions. In K456, 44 clear pixels separate the heading and book card, with another 64 between the card and the next heading. The artist ring in K667 starts 39 pixels below the music heading. These are measurements of the drawings. Verify native type sizes, focus animation, viewing distance and the last row with the player visible.

The links model collection choices before playback and returning to the same horizontal position. They do not model free scrolling, choosing every background cover, starting another collection while playing or retaining every vertical offset. The lower iPhone position also appears on return with an active player. Some destinations use a fixed example session. Test real streaming, switching sources, empty and restricted profiles, offline recovery and restoring focus before choosing a default.

Vary the starting order across participants. Ask an uncoached listener and viewer to pick up last night’s episode, play a playlist, find an artist and tune a favourite. Record the first wrong turn, where each expected Library, activations, scrolling, focus moves and where Back lands. Test the same destinations from the same starting context in all three variants before deciding.

## Present A, B and the music-only study

Open the local `design/Watch Listen Discover.figcraft` in FigCraft 0.21.0, select a frame and choose **Present**. Each pair below gives the English and German starts. Original editable shapes stand in for native controls. The local Apple kit files were absent. Keep the working file local and follow the [preview rules](previews/README.md).

| Platform | A · Mixed | B · Fifth destination | Music only · Empty |
| --- | --- | --- | --- |
| iPhone | K000 / K031 | K017 / K048 | K019 / K050 |
| iPad | K062 / K093 | K079 / K110 | K081 / K112 |
| Mac | K124 / K155 | K141 / K172 | K143 / K174 |
| Apple TV | K186 / K217 | K203 / K234 | K205 / K236 |

1. **Play the studio recording.** In A choose Mara Vale’s *Harbour Lights* studio album, then *Red Ferry*. Use the down chevron to collapse the player and reopen it via the mini-player. In Playing Next, select the *Outer Bay* handle to simulate moving it above *Soundings*. Choose Done in the toolbar. The current song stays at 1:02 in this simulation. [Studio album](previews/modes-record.png) · [German queue](previews/modes-queue.png)
2. **Change activities.** Collapse the player and go back from the album to Listen. Check that the [mini-player still shows Pause](previews/modes-playing.png). Open *The Glass Ferry* at 18:42, return, open Watch and select North TV. Return to Watch, then Listen. The music accessory should now show Play because another source took over. Tap the song title to inspect the saved session and reopen Playing Next. *Outer Bay* should still be first. A destination change alone should never resume audio. [Watch on TV](previews/modes-watch.png) · [Return to Listen](previews/modes-return.png)
3. **Find a missing volume.** From A open Discover, select *A Second Crossing* in German with Lena Voss and cancel. Repeat, confirm the simulated ReadMeABook request and choose View decision to see a decline. On a separate run choose Refresh twice to simulate a delayed Audiobookshelf scan and a copy narrated by Nell Ward. Keep waiting, reopen volume one and check 18:42. These scripted choices stand in for service responses. The alternate recording never inherits progress. [Discover on Mac](previews/modes-missing.png) · [Different narrator on iPad](previews/modes-books.png)
4. **Recover a library.** From A choose *Saltwater* in Recently Added and retry the simulated outage. The destinations should stay fixed. From the music-only empty start, refresh after an album appears, then open Library and return Home. No video setup is involved.

## Evidence and next revision

For A, B and the music-only study, the first automated FigCraft Present pass exercised 616 links across 248 frames. The revised pass exercised 688 links across 280 frames, including 48 scripted paths and individual actions. The desktop harness checked the destination after each simulated click. The audiobook path was repeated after correcting the second volume’s artwork.

The current **Watch Listen Discover** document contains 850 frames and 3,616 links. For C, 122 scripted FigCraft Present paths visited all 570 frames in English and German across four layouts. The 1,260 simulated activations covered 1,006 distinct links. The harness then exercised the other 1,922 links individually. All 2,928 links in C opened the expected destination. A geometry check found 192 full episode cards at 16:9 and 76 TV book cards with 184-point covers. Scrolling, focus and time are scripted states. Native navigation, accessibility and remote behaviour remain open.

The first draft lost the edited queue on re-entry. The initial walkthrough also exposed a missing Library action on return to Listen. The revision keeps Library visible, carries the changed order through a book and a channel and explicitly labels the paused queue. In A, Play and the first track both open Now Playing. Shuffle, Audio, More, transport controls, background rows and Search are static references. Design the native audio route picker, Stop, album menus and shuffle behaviour in the next pass. The TV highlight illustrates a focus target. None of these frames tests real playback, remote focus or accessibility.

- Review [the linked music setup walkthrough](CONNECT-MUSIC.md) for adding a source, loading, cancellation, no permission, removing the last source with confirmation and changing profiles. Exercise music and books together and existing video-only and book-only routes. Keep Files, Sources, profiles and Settings reachable. Check that artwork and activity never cross profiles.
- Compare [the connected-library Search study](FIND-AND-SAVE.md) with the navigation bar, keep the query and filter on return and show no duplicate recordings. Keep the song, album, film, season and book status examples isolated under [#187](https://github.com/SebastianKater-Wegscheider/Kater/issues/187).
- Repeat all three variants at compact and wide widths with long labels, opposing app and device languages, large type, light and dark appearance, contrast, reduced motion and spoken VoiceOver. Try sidebar collapse, Mac keyboard navigation and remote focus and Back in both directions. CarPlay has a [separate audio study](https://github.com/SebastianKater-Wegscheider/Kater/issues/207).
- The first design pass used scripted navigation. No uncoached viewer or hardware evidence is available. Record the first uncoached wrong turn and compare the selected design with each running platform before closing the review.

## Native comparison after the first implementation

The [simulator walkthrough in #221](https://github.com/SebastianKater-Wegscheider/Kater/blob/2d15e2244fabbb316826279f1cf4de5b3dd67e2d/design/MUSIC-CANDIDATE.md) covers a subset of C with fictional libraries. The test deliberately included missing artwork. Compare the card bounds, time remaining and focus, allowing for the native accessory and system sidebar.

| FigCraft | Running Kater in Simulator |
| --- | --- |
| [Mixed iPhone Home](previews/modes-home.png) | [Continue Watching and Continue Listening](https://github.com/SebastianKater-Wegscheider/Kater/blob/2d15e2244fabbb316826279f1cf4de5b3dd67e2d/design/native/music-iphone-home.png) |
| [TV book focus](previews/modes-home-tv-book.png) | [184-point cover with a separate progress line](https://github.com/SebastianKater-Wegscheider/Kater/blob/2d15e2244fabbb316826279f1cf4de5b3dd67e2d/design/native/music-tv-book.png) |
| [All Audiobooks](previews/modes-home-tv-all.png) | [Back restored focus to the shortcut](https://github.com/SebastianKater-Wegscheider/Kater/blob/2d15e2244fabbb316826279f1cf4de5b3dd67e2d/design/native/music-tv-back.png) |

The remote exposed a problem the scripted path missed. A player outside the active destination could receive focus and make Back leave Kater. Keep the accessory in the current TV destination. Give Play or Pause initial focus in the expanded player. The next comparison needs an uncoached viewer, a real remote and a library containing several recent albums, playlists and artists.
