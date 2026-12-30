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

## Compare three layouts for a mixed household on iPhone

Each column shows the first destination in that test. A and B start in Listen to compare two paths to Library. C tests a household that starts in Home. The choice remains open.

| A · Library inside Listen | B · Library alongside Discover | C · Home first |
| --- | --- | --- |
| ![Four destinations and a Library action](previews/modes-listen.png) | ![Five destinations including Library](previews/modes-alternate.png) | ![Five destinations including a shared Home](previews/modes-home.png) |

**What belongs on Home?** Pick up an episode, resume a book or a queued song, or tune a favourite channel. These items come from the active profile. Keep full collections inside [Watch](previews/modes-home-watch.png) and [Listen](previews/modes-home-listen.png). Use Discover for something new. The first page in C has no requests, recommendations or setup carousel.

### Activation counts in the prototype

| Task from the illustrated start | A | B | C |
| --- | --- | --- | --- |
| Resume *The Glass Ferry* | 1 | No playback link in this comparison | 1 |
| Tune North TV | 2 via Watch | Watch path pending | 1 |
| Resume *Blue Line* or *Red Ferry* directly | No direct shortcut here | No direct shortcut here | 1 each |
| Open the music library | 1 in Listen | 1 via the Library tab | 2 via Listen, then Library |

These counts follow scripted links, excluding focus moves, scrolling, loading and player setup. C gives a mixed household a single starting point for four activities. It adds a step to reach the music library from launch and gives each tab less space than A. Compare [German at compact width](previews/modes-home-de.png) with [the active music accessory](previews/modes-home-music.png). The favourite remains above the accessory at this size. Test longer titles and larger text before assuming it remains visible. A music-only household can still start directly in its library.

### Walk C in Present

| Platform | Home EN / DE | What to inspect |
| --- | --- | --- |
| iPhone | K280 / K307 | Open the episode and return, tune North TV and return. Resume *Red Ferry*, collapse the sheet and find its title in the accessory. |
| iPad | K334 / K361 | Compare [Home with a sidebar](previews/modes-home-pad.png) and the existing [iPad Home](native/ipad-entry-home.png). Open Watch, then Library. Go back to Watch and choose Home. Repeat with Listen. |
| Mac | K388 / K415 | In the [wide window](previews/modes-home-mac.png), the episode and channel share the first row. Open Discover and Search in turn. Use Home to return each time. |
| Apple TV | K442 / K469 | Enter content on *Blue Line*. After tuning North TV, check [focus on the channel](previews/modes-home-tv.png). After collapsing music, check [focus on the song](previews/modes-home-tv-focus.png). |

Repeat the four tasks on each platform in both languages. From Home, opening Watch, Listen, Discover or Search takes one activation. While a song or book plays, each destination should keep the same accessory. Select its title to reopen the player, then collapse to the Home return frame in this study. Verify whether people expect to return to the intervening destination instead. Keep a single focus highlight separate from the selected tab. The first rendering highlighted the episode and the current song together on TV. The revision gives focus to the returning item and uses an audio indicator on its row.

The C study links the Home shortcuts, destinations, library entry, player and return paths. Media in the deeper collections, text entry, real streaming, scroll restoration, remote movement and keyboard traversal remain outside this simulation. The same fixed rows stand in for all households with video, music and books. Test empty, restricted, personalised and offline profiles before choosing a default. In particular, check whether a person who normally goes straight to Live TV can still reach the guide as quickly.

Vary the starting order across participants. Ask an uncoached listener and viewer to pick up last night’s episode, play the next song, find an album and tune a favourite. Record the first wrong turn, where each expected Library, activations, focus moves and where Back lands. Test the same destinations from the same starting context in all three variants before deciding.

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

For C, 24 scripted FigCraft Present paths visited all 216 new frames on the four layouts in English and German. The 448 simulated activations covered 400 distinct links. The harness exercised the remaining 304 links individually. After the TV focus revision, it repeated all 704 links in two complementary runs. The combined local file contains 496 frames and 1,392 links. These checks cover the wired actions only. No native navigation, controller or accessibility results can be inferred from them.

The first draft lost the edited queue on re-entry. The initial walkthrough also exposed a missing Library action on return to Listen. The revision keeps Library visible, carries the changed order through a book and a channel and explicitly labels the paused queue. In A, Play and the first track both open Now Playing. Shuffle, Audio, More, transport controls, background rows and Search are static references. Design the native audio route picker, Stop, album menus and shuffle behaviour in the next pass. The TV highlight illustrates a focus target. None of these frames tests real playback, remote focus or accessibility.

- Extend the linked prototype through adding a source, loading, cancellation, no permission, removing the last source with confirmation and changing profiles. Exercise music and books together and existing video-only and book-only routes. Keep Files, Sources, profiles and Settings reachable. Check that artwork and activity never cross profiles.
- Compare compact Search with the navigation bar, keep the query and filter on return and show no duplicate recordings. Add song requests and the same result after a pending or declined request. Use fictional data under [#187](https://github.com/SebastianKater-Wegscheider/Kater/issues/187).
- Repeat all three variants at compact and wide widths with long labels, opposing app and device languages, large type, light and dark appearance, contrast, reduced motion and spoken VoiceOver. Try sidebar collapse, Mac keyboard navigation and remote focus and Back in both directions. CarPlay has a [separate audio study](https://github.com/SebastianKater-Wegscheider/Kater/issues/207).
- No viewer, hardware or new native interface was tested. Record the first uncoached wrong turn and compare the selected design with each running platform before closing the review.
