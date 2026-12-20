# Audiobooks in Kater

> Implementation review open. Keep Apple template elements inside eligible Apple UI mock-ups. See the [preview restrictions](previews/README.md).

**Recommendation.** Try Audiobookshelf on iPhone first. The useful test is whether someone can fall asleep at the end of a chapter and find the right sentence on another device the next day. Keep the existing Jellyfin and live TV [alpha](../ALPHA.md) independent of this experiment.

Open the local editable `design/Kater Audiobooks.figcraft` in FigCraft 0.20.0. Select **A00** and choose **Present** (⌥⌘Return). For the navigation comparison, start at **A10** or **A40**. There is also a self-contained local tour at `design/.local/Audiobooks.html`. Use **Klickflächen** to see which controls work. The working file, tour and two Apple libraries stay local.

## What should feel easy

Start with a profile that already watches films. Find an episode, then check whether a shared server with books changed the experience. Now choose a listening source, resume *Die letzte Fähre*, set a sleep timer and put the phone away. Pause at the next chapter. Later, pick up the same recording on another device. Return to the movie library and hide books again.

- With no explicit choice, keep the same tabs, film picker, Home, search, focus order and launch work. A server with a Books folder alone must have no effect. Adding Audiobookshelf to the source chooser is the one discovery point for a new connection.
- Compare a third media type after opt-in with a route through the existing library menu. Keep the primary action one tap from the listening position. Preserve the previous video filters.
- Collapsing the player keeps audio playing. Pause keeps the position. Ending the session removes the controls. Stop at a chapter boundary without playing the first word of the next chapter.
- Read the position against the correct recording and profile, including when two devices disagree. Preserve it on cancellation or loss of the server. Keep film and live playback available.
- Test the setup on iPhone and the return to an already enabled library on iPad, Mac and Apple TV. CarPlay adds no new screen in this study. Compare against Kater’s [current iPhone](native/iphone-entry-library.png), [iPad](native/ipad-entry-library.png), [Mac](native/mac-refresh.png) and [TV](native/tv-home-43.png) captures.

## What changes for each profile

| Situation | Proposed behaviour |
| --- | --- |
| No book source, or a household member who never asked for books | Keep Home, Library, Live TV, Search, onboarding and TV recommendations unchanged. No invitation, placeholder, category, background book scan or empty player. The only general addition is Audiobookshelf inside Sources. |
| Jellyfin already connected | If the existing library response includes a Books view, offer the choice inside that connection. Fetch playable entries on request. An ebook-only collection, an empty result or a cancelled check leaves navigation alone. |
| Audiobookshelf added | Show the playable book count before enabling it for this profile. Keep podcasts and ebooks out. For a books-only profile, open the collection directly, with no empty video segments. |
| Both books and video enabled | Keep the current film or series selection when the source is added. Remember the selection and video filters when switching. Include matching books in the existing search after video results. Keep Home and its featured title unchanged. |
| Playing, paused, finished | A compact transport exists only during a session, including a deliberate pause. Collapse keeps playing. Close ends the session and saves the position. Starting video should stop the audio session first. Hiding books retains the connection and progress. |

### Two places to look for the same recording

<p>
 <a href="previews/iphone-audiobooks-off.png"><img src="previews/iphone-audiobooks-off.png" width="31%" alt="A00. The existing two video choices"></a>
 <a href="previews/iphone-audiobooks-on.png"><img src="previews/iphone-audiobooks-on.png" width="31%" alt="A10. Three choices after enabling books"></a>
 <a href="previews/iphone-audiobooks-menu.png"><img src="previews/iphone-audiobooks-menu.png" width="31%" alt="A41. Alternate route in the library menu"></a>
</p>

**A · A third segment after opt-in.** From Movies, tap Hörbücher, then Weiterhören. The cost is a little width for people who asked for it. At large text sizes, switch to a menu with a full-width label. This is the preferred version because the destination is visible and the picker already changes the type of media.

**B · The library menu.** Open Alle Mediatheken, choose Hörbücher, then Weiterhören. It keeps both video labels in place. The extra step and the need to look inside a filter make it easier to miss. B also depends on a control [the current grid](../Sources/MediaPlayer/CatalogueView.swift) only shows when it has folders or collections. Compare both without explaining where to tap.

<p>
 <a href="previews/iphone-audiobooks.png"><img src="previews/iphone-audiobooks.png" width="31%" alt="Continue the last recording"></a>
 <a href="previews/iphone-audiobooks-player.png"><img src="previews/iphone-audiobooks-player.png" width="31%" alt="Time within chapter four, with skips, speed, chapters and timer"></a>
 <a href="previews/iphone-audiobooks-mini.png"><img src="previews/iphone-audiobooks-mini.png" width="31%" alt="Pause or close listening while browsing movies"></a>
</p>

## Present walkthrough

The two setup routes use the same fictional catalogue to compare entry points. They represent separate runs. Alex is the active profile in both. The examples share a recording to make the walkthrough reproducible. Kater should never infer that two editions are identical from a title alone.

| Start | Task | Expected result and return |
| --- | --- | --- |
| A00 | Open Home and Search, then try the rightmost toolbar button. | A33 and A34 show the video profile. A01 opens Sources. Cancel to A00. Compare A32 and A30 after opting in. |
| A01 | Choose Jellyfin → Hörbücher, or Audiobookshelf → Verbinden. | A02 → A04 → A08 or A03 → A05 → A09. A loading step lasts two seconds. Cancel or press E for no playable books, F for a connection failure. Retry or return to Sources. The login fields are illustrative. |
| A10 / A40 | Find the same book in each design. | A11 or A41 → A42. B from A10 and A from A40 switch studies. A48 isolates a profile with no video. A47 tests a larger label. |
| A11 | Resume or try a new title. | A12 resumes *Die letzte Fähre*. A36 shows *Tage aus Glas* before first play. A18 selects chapter 5. A24 tries 1.25×. A26 and A27 show a 15-second rewind and 30-second advance. |
| A12 | Collapse, browse movies, pause and reopen. | A14 → A43 → A44 → A88. Collapse back to movies. Close the compact player to end the session. From A11 open Sources → A16 and switch books off. The two video choices return. |
| A12 | Choose Timer → Am Kapitelende. | A20 → A21. The demo advances after 6.5 seconds, or press T. A22 pauses at 00:00 of chapter 5. Collapse and end the session via A51 → A52. The next play starts with *Land in Sicht*. |
| A11 | Press F for offline, K for conflicting positions, M for missing data. | A28 retries or returns without losing 12:08 in chapter 4. A29 offers the phone and server positions, with cancellation before any write. A39 uses a whole-book timeline and a neutral cover. |
| P00 / M00 | On iPad or Mac, open the enabled section and continue chapter 5. | 01 → 02 → 03 → 05 → 04 → 01. Collapse to the tab accessory or Mac toolbar. Enter and Space simulate playback controls. From 01 use F for retry or cancellation, then return to the selected book. |
| T00 | Use Right twice, Down and Select. | T07 → T01 → T02 → T03. Pause at T04. Back returns to the focused action, then the type selector. Up and Down separate focus from selection. F at T02 shows T05. Retry through T06 or cancel. Enter and Escape stand in for Select and Back. |

<p>
 <a href="previews/iphone-audiobooks-timer.png"><img src="previews/iphone-audiobooks-timer.png" width="31%" alt="Timer set to stop at the boundary"></a>
 <a href="previews/iphone-audiobooks-positions.png"><img src="previews/iphone-audiobooks-positions.png" width="31%" alt="Choose a local or server listening position"></a>
 <a href="previews/iphone-audiobooks-offline.png"><img src="previews/iphone-audiobooks-offline.png" width="31%" alt="Source offline, with a saved position"></a>
</p>

## Apple interaction choices

- **iPhone and iPad.** Keep Kater’s bottom tabs and a scoped SwiftUI Picker. Use a standard sheet for listening, a Slider for chapter time, system Buttons, Menu and List, and SwiftUI’s [tab view accessory](https://developer.apple.com/documentation/swiftui/view/tabviewbottomaccessory%28content%3A%29) while a session exists. On wide iPad, the chapter list fits beside the cover. At compact widths it moves into a sheet. The arrow artwork and cover illustrations are editable mock-up layers. Use SF Symbols and system text styles in the app.
- **Mac.** Preserve the sidebar and keyboard selection. Collapse into the existing window toolbar. Verify Space when playback owns focus and avoid intercepting it during text entry.
- **TV.** Only show books after enabling them for that profile on the shared display. Keep Home and Top Shelf free of listening history. Back from playback saves and stops. Show the previous focus target at viewing distance.
- **Accessibility.** Read book, author, narrator, current chapter and remaining time before transport actions. Announce both jump intervals, the active timer and what Close will do. Give the slider a chapter-relative value. Move focus back to its initiating control on dismiss. Use solid materials for reduced transparency and avoid motion-dependent transitions.
- **CarPlay.** The study proposes no dashboard or menu. Test system audio controls on iPhone first. The [CarPlay plan](../docs/CARPLAY.md) records the current distribution and entitlement gap.

| Platform | Existing native reference | Proposed FigCraft task |
| --- | --- | --- |
| iPhone | [Library](native/iphone-entry-library.png) and [Home](native/iphone-entry-home.png) | [Library after opt-in](previews/iphone-audiobooks.png) |
| iPad | [Library](native/ipad-entry-library.png) | [Continue on iPad](previews/ipad-audiobooks.png) |
| Mac | [Existing video shelves](native/mac-refresh.png) | [Window and chapters](previews/mac-audiobooks.png) |
| Apple TV | [Video focus](native/tv-home-43.png) | [Continue in focus](previews/tv-audiobooks.png) |

## Which provider to prove first

1. **Audiobookshelf first for listening.** Its [API reference](https://api.audiobookshelf.org/#play-a-library-item-or-podcast-episode) describes playback sessions, [chapter boundaries](https://api.audiobookshelf.org/#book-chapter), track offsets and [progress updates](https://api.audiobookshelf.org/#sync-an-open-session). Prove that one multi-track book behaves like a single timeline. Test a seek across files, a locked phone, interrupted playback, a timer and a second client. Confirm authentication and session behaviour on the target server version. The cost is adding a new account integration.
2. **Jellyfin for existing households.** Use the saved account and limit the first trial to explicit AudioBook items with a reliable timeline. A [Books library](https://jellyfin.org/docs/general/server/media/books/) may also contain ebooks or comics. Test single-file M4B first. Jellyfin’s [progress logic](https://github.com/jellyfin/jellyfin/blob/master/Emby.Server.Implementations/Library/UserDataManager.cs#L448-L463) can drop early positions or mark a book finished before the end. [Both defaults](https://github.com/jellyfin/jellyfin/blob/master/MediaBrowser.Model/Configuration/ServerConfiguration.cs#L137-L145) are five minutes in the inspected source. Test at 00:30, at 05:01, and with 04:59 left. Check the actual server settings and read back the result. Do not promise exact handoff until another client can resume at the intended point.
3. **Keep the listening state separate.** [Kater’s Jellyfin client](../Sources/MediaCore/Jellyfin.swift) requests movies and episodes and restricts Resume to video. [SystemPlayback](../Sources/MediaPlayer/SystemPlayback.swift) already handles remote commands but publishes video metadata and ten-second jumps. Reuse the single active session. Add audio metadata and book-specific intervals. Keep a local checkpoint by profile, server account, item and recording, with a book-relative time. Do not merge abridged and unabridged versions. A missing server position alone must never erase the local one. Ask only when independent edits actually conflict. Exclude listening from Trakt and video recommendations.

The first experiment can stream. Before treating this as an everyday travel player, prove offline saving, resumption and reconciliation after reconnecting. A28 only preserves the listening position. It does not claim that the audio is downloaded. Leave bookmarks, series management, podcasts and a configurable Home row for later evidence of demand.

## Review evidence and limits

The local Apple iOS/iPadOS and macOS 27 libraries resolve. TV focus is illustrated. FigCraft CLI 0.20.0 opened 117 frames in Present across four pages. The saved document has 334 click links, 160 keyboard links and seven timed transitions. All destinations resolve on their own page and every frame has a path to a start. The check replayed 32 routes plus individual frames in 250 Present steps. This was a headless design review. The separate HTML check exercised 204 transitions on each of two Chromium window sizes, 402 × 874 and 1280 × 950, advancing timed steps programmatically.

The Home exports for A33, A32 and A46 are byte-identical. The text layers in A00, A17, A33 and A34 contain no listening labels. This comparison checks the mock-ups only.

Review changes included removing a repeated Weiterhören heading, separating the active session from the other books, preserving the movie context after reopening the player, and adding a way to hide books after chapter 5. The prototype covers selected actions. The unrelated tabs, secondary titles, some tempo and chapter choices, and text entry are illustrative. The separate setup walkthrough below adds a destructive removal confirmation. The media, covers and accounts are fictional.

**Concept evidence.** The original study above compares the pre-existing app with the proposed frames. See the iPhone implementation checks below for the current status. German is the primary study. A50, A72, A73 and A82 illustrate English controls with German metadata. A47 is a larger-text layout. See the iPhone comparison below for the subsequent localisation and simulator checks. Other platform sizes, VoiceOver, Reduce Motion and remote hardware still need review. No uncoached participant has tried the design. Record the first wrong turn in A and B, whether a non-listener spotted any new friction, and where the listener expected to resume. Keep this review open until those observations and the native comparisons are available.

## iPhone implementation review · Variant A

The [updated first launch](IPHONE-FIRST-SOURCE.md) now puts Audiobookshelf under Media Server. The earlier S00–01 observations below describe the previous picker. Existing profiles still use Sources.

The owner selected **A**. This iteration covers iPhone only. Keep iPad, Mac, Apple TV and CarPlay navigation unchanged. Preserve one audio owner as the phone moves to the background, starts a video or switches profiles. A later Jellyfin adapter should provide its own authentication, media resolution and progress rules through the listening provider contract.

Before implementation, reviewed A00 → A01 → A03 → A05 → A09 → A10 → A11 and the playback, recovery and return routes above. The additional local file `design/Audiobookshelf setup.figcraft` covers the new connection lifecycle. The FigCraft CLI Present pass walked S00 → S01 → S02, the HTTP warning S09, cancellation and retry S03/S08, enable S04/S05, hide and restore S06/S10, refresh and reauthentication S07/S11/S12/S14, and destructive confirmation S13 including Cancel. All 15 frames have return paths. On a new phone use a generic More Sources action, so a first connection can be an audiobook server. On a connected phone use the existing Sources sheet. Display a warning before sending a password over HTTP. Keep a single Audiobookshelf account per profile for this first version. Hiding retains the sign-in, disconnecting explicitly discards the local copy. No new application assets from the UI kits.

### Native decisions

- Use the existing Library picker with a third segment only after explicit confirmation. With accessibility text sizes the picker becomes a menu. Books-only profiles skip the picker. Search includes the collection only when unfiltered. No new tabs, Home shelf, onboarding tile or video provider type.
- Use SwiftUI navigation, forms, grouped confirmation, a player sheet and the tab bar accessory. iOS 26.0 uses a bottom inset because the conditional accessory API starts with 26.1. Playback uses AVPlayer and spoken audio. The player slider follows the current chapter, while system Now Playing uses the whole recording. The catalogue does not request a playback session to display chapter names. It shows remaining book time until the player has chapter data.
- The [provider contract](../Sources/MediaCore/Audiobook.swift) represents recordings, ordered source files, optional chapter boundaries and absolute positions. The [Audiobookshelf adapter](../Sources/MediaCore/Audiobookshelf.swift) owns login, token renewal, a paged catalogue, artwork, authorised range reads and session reporting. Use a separate provider and connection namespace for Jellyfin. Verify server progress thresholds and version identity before enabling it. An account ID and item ID scope a local checkpoint. A changed duration invalidates it. Replacements that reuse the same item ID and duration remain a limitation.
- Keep this experiment separate from Trakt, recommendations, Top Shelf, video downloads and the video queue. A profile stores its own connection and encrypted local checkpoints. Turning the feature off ends playback and removes the collection. Source removal clears the local sign-in and checkpoints after confirmation. No offline audio copy.
- A real server, headphones, audio interruptions, lock screen commands, background playback and a second client are required before claiming a dependable handoff. The current design stores a pending position on failed sync and compares the next server position before starting that recording again.

### First comparison on iPhone 17 Pro

The initial capture of A12 and A14 displayed only the chapter name. A21 changed the timer label but left the icon white. A39 removed the chapter button yet gave no indication of the slider's range. Rechecked the existing FigCraft frames before revising those details. Restore the chapter number beside a plain name, avoid repeating a number supplied by the recording, distinguish the active timer with both text and colour, and label the whole recording when the slider is independent of chapter tags. Keep the provider's original chapter names in the selection sheet.

With Accessibility Large the bottom accessory cut through its second line. The supplemental local `design/Audiobookshelf Dynamic Type.figcraft` revises A47 and A14. In FigCraft Present, start at X00, resume at X01, collapse to X03, pause to X04, reopen at X02 and stop from the accessory back to X00. Checked all five destinations and 15 links, including pause and resume in both directions. Use one title line when two no longer fit, retaining chapter information in the accessibility value and full player. Use the existing system accessory and keep play and close independent.

The first S04 capture gave Show Audiobooks and Cancel equal weight. Revisited S02 → S09 → S03 → S04 → S05 and Cancel in Present. Restore the prominent confirmation and an optional cover. Keep the system's formatted count and a plain Cancel action. A missing image must never delay confirmation.

The offline pass exposed two more differences. A28 → A12 resumed the audio but the cover stayed on the placeholder after reconnecting. Refresh the player artwork on each new playback attempt. For an empty refresh the action had drifted down next to the tab bar. Extended the local Dynamic Type file and verified X00 → X05 → X06 → X00 and X06 → X05 in Present. Seven frames and 21 links passed. Group Refresh with the empty message and centre progress. For A29 keep the two positions in the sheet, use large native actions and express both times relative to the start of the book.

### Reproducing the checks

Use a disposable iPhone simulator with no saved accounts. Run `python3 scripts/audiobookshelf-fixture.py --rotate` on the Mac. The server binds to loopback only. It simulates a book-only library with an ebook, five silent recordings, a two-file recording with a chapter crossing file boundaries, and a token change at playback. The account is fictional. Optional `--covers` accepts a folder with original PNG artwork named after the fixture IDs. Use `--empty` or `--fail-sync` for recovery checks and restart with `--at 145` to simulate another client's progress.

Run the `AudiobookTests` suite with `KATER_AUDIOBOOK_FIXTURE=1` for HTTP and AVFoundation checks. Use `PLAYER_STORAGE_FIXTURES=1` for the isolated Keychain check. Run `python3 scripts/check-simulator.py phone --only testListening` and repeat with `--only testEnglishListening`. These KaterMobile cases reverse the app and device languages. Run the existing first-launch and video library checks separately with the feature disabled.


### Observations from the source build

- **Build.** Xcode 27.2 built the AVPlayer-only KaterMobile app and its UI test bundle for arm64 iOS Simulator from the source snapshot using `testflight.yml` and `SWIFT_EMIT_LOC_STRINGS=YES`. The localization checker passed with 1,008 entries, 125 dynamic keys and 770 compiler keys. XcodeGen refreshed both local projects.
- **Mac host, isolated MediaCore tests.** A temporary Swift package used the repository's MediaCore and MediaCoreTests source directories with no third-party player libraries. All six [audiobook tests](../Tests/MediaCoreTests/AudiobookTests.swift) ran and passed, including the explicitly enabled fixture and Keychain tests. Two further selections covered catalogue, seeking, progress, files, ranges, sessions, track selection and Jellyfin. They ran 43 and 60 passing tests respectively. Across all three selections, 83 distinct tests passed and 12 requiring other fixtures were skipped. The six audiobook tests passed a second time with the same configuration.
- **Local protocol evidence.** The original [test server](../scripts/audiobookshelf-fixture.py) returned HTTP 401 on the first audio range, accepted a token refresh, then returned 206 ranges for both files. AVFoundation read the duration and audio track of each through the loopback relay. Session sync stored 132 seconds, close stored an intentional rewind to 105 seconds and reopening returned 105 seconds. A separate test restored encrypted state in the original profile, found no connection in a second profile and rejected a late save after removal. These results cover a simulated HTTP service, independent of an installed Audiobookshelf server.


### iPhone simulator comparison

A disposable iPhone 17 Pro running iOS 27.2 eventually completed boot and installation. The earlier attempts stalled or failed migration. The revised AVPlayer-only iPhone build and test bundle passed the build with string extraction enabled. The checker found 1,010 entries, 125 dynamic keys and 772 compiler keys.

For the local side-by-side inspection, open `design/.local/Audiobooks-Review.html` and use the arrow keys to step through the comparisons. The public previews use fictional artwork, accounts and silent recordings. The screen captures are from the iOS simulator. Select an image for a larger view. The [previous Library](native/iphone-entry-library.png) and [Home](native/iphone-entry-home.png) remain available for comparison.

**Server boundary.** A separate URLSession check inside the iOS simulator reached the configured Audiobookshelf 2.37.2 service over HTTPS. Both status and ping returned 200. The unsigned library request returned 401. The screenshots and UI tests use fictional accounts on loopback. The [signed-in hardware checks](#iphone-16-and-a-live-audiobookshelf-server) use a dedicated account on the live service.

**Capture method.** The UI tests launch the regular simulator app, enter fixture credentials and navigate via native controls. A second, local-only build selects a seeded video library and the listening segment, then drives the same SwiftUI views, player and Audiobookshelf client. The seed contains a single fictional Jellyfin film. No Jellyfin audiobook service is involved. These mixed-profile captures demonstrate layout and state changes. They do not establish that a viewer discovered the controls. Both runs use the loopback fixture. The chapter names, sort order and short durations differ from the mock-ups.

| FigCraft task | Native iPhone capture | Observation |
| --- | --- | --- |
| S00 → S02 → S09 → S04 | [Enable](native/iphone-audiobooks-enable.png) | More Sources leads to the provider. The first-connection sheet uses the existing dark appearance. The fixture returned five playable books. The primary confirmation works even while the preview artwork loads. |
| [A00](previews/iphone-audiobooks-off.png) → [A10](previews/iphone-audiobooks-on.png) | [Hidden](native/iphone-audiobooks-hidden.png) | With books hidden the video choices remain. Showing them again preserves Movies and adds a third segment. |
| [A11](previews/iphone-audiobooks.png) | [Mixed library](native/iphone-audiobooks-library.png) | Continue Listening appears above the fold. The app shows remaining time before playback. The list sorts by title. |
| A48 | [Audio only](native/iphone-audiobooks-only.png) | The first source opens directly in Library. No empty Movies or TV Shows segments. |
| [A12](previews/iphone-audiobooks-player.png) → [A14](previews/iphone-audiobooks-mini.png) | [Player](native/iphone-audiobooks-player.png) and [accessory](native/iphone-audiobooks-mini.png) | The native sheet has a smaller cover and separate author and narrator lines. All actions fit at default size. The accessory replaces the current book's row. |
| A18 → A20 | [Chapter list](native/iphone-audiobooks-chapters.png) | A checkmark identifies the selected chapter and the times are start offsets. The timer uses a menu attached to its button. |
| A21 → A22 | [Chapter boundary](native/iphone-audiobooks-boundary.png) | With the timer active, a seek to 147 seconds ended in a pause at exactly 150 seconds. The next chapter starts at 0:00. Play resumed and the timer cleared. |
| [A28](previews/iphone-audiobooks-offline.png) → A12 | [Unreachable](native/iphone-audiobooks-offline.png) | Disconnecting the fixture kept the cached catalogue. Retry after reconnecting resumed at the pending local position and restored the artwork. The warning cleared after the next successful save. |
| [A29](previews/iphone-audiobooks-positions.png) | [Two positions](native/iphone-audiobooks-positions.png) | After HTTP 503 on sync and close, the repeated run offered 1:39 on the phone and 2:25 on the server. Cancelling closed the session without sending a position. |
| A39 | [No chapters or cover](native/iphone-audiobooks-plain.png) | One timeline labelled Whole Audiobook. The chapter button disappears. A neutral symbol takes the place of artwork. |
| A47 → X00 → X03 | [Larger type](native/iphone-audiobooks-large.png) and [compact title](native/iphone-audiobooks-large-mini.png) | Accessibility Large switches to a menu. The featured information stacks. The corrected accessory shows the full sample title without a clipped second line. The player scrolls to reach secondary actions. |
| X05 → X06 → X00 | [Empty library](native/iphone-audiobooks-empty.png) | The message and Refresh button stay together at default and accessibility sizes. The book list returned when the fixture supplied audio again. |
| A50 | [English player](native/iphone-audiobooks-english.png) | English interface over German language settings, Dark appearance and Increase Contrast. The source metadata stays in German. Reversed the languages for the light captures. |

**Storage regression.** The second clean install found a Keychain record after its app container had been removed. The initial confirmation failed with a misleading busy-stream error. A new confirmed connection may now replace an orphaned record only when both the catalogue and positions are absent. Tests cover a retained catalogue, a pending checkpoint alone, a clean reinstall and a delayed write from the old connection.

**Test results.** Both [UI tests](../Tests/PlayerUITests/AudiobookUITests.swift) passed on the disposable iPhone. The English run took 211 seconds, the German run 162 seconds. Each reached the source list, HTTP confirmation, activation, playback, chapter picker, timer, collapse, reopen, stop, hide, cancel removal, confirm removal and the initial screen again. The fixture logged both logouts. The German run includes the final empty and retry layout changes. The repeat of those failure states used the local mixed-profile build. Xcode's optional diagnostics collector could not locate simctl after the test. The tests, result bundles and screenshot exports succeeded. A separate Mac run with both fixture flags enabled passed all 14 selected storage and listening tests, including the reinstall regression and the AVFoundation round trip.

**Limits of this review.** The visual comparison used the exported FigCraft frames and the captured PNG files directly. Checked the gallery script syntax, relative links and all 25 image pairs including the original 1206 × 2622 screenshots. The in-app browser rejected automated opening of the local HTML file, so an interactive browser pass on the comparison remains open. The original FigCraft Present checks are separate. No credentials or private library images are included in these materials.

### iPhone 16 and a live Audiobookshelf server

The iPhone 16 running iOS 26.6.2 used a separately signed KaterMobile debug build over USB. A temporary test drove the app's [listening model](../Sources/MediaPlayer/Listening.swift) and [Audiobookshelf client](../Sources/MediaCore/Audiobookshelf.swift) directly. It muted AVPlayer and held the display awake only for the run. The test removed the connection and restored the idle timer. After uninstalling the test build, the existing Kater installation was still present. The hardware pass measured playback and server state. The visual and touch evidence above comes from the simulator.

| Task | Observed on the live service |
| --- | --- |
| S04 → A48 · Connect and browse | Authentication succeeded. Two pages of 200 and 39 entries yielded 239 distinct multi-file books. The iPhone loaded all 239 and decoded a 640 × 640 cover for the selected book. The account started with no saved positions. |
| A12 → A21 → A22 · Pause at the end of a chapter | One three-file MP3 recording had three chapters. After playback and a pause, the 30-second forward and 15-second back actions moved the position by 15 seconds. The chapter timer paused at the reported boundary of 192.502 seconds and cleared itself. |
| A14 → A12 · Keep listening | Playback continued with the player collapsed. A separate pass from three seconds before the boundary advanced automatically to the second file and reached 194.682 seconds. |
| A11 → A12 · Preserve a rewind | After seeking back to 42 seconds and playing, the phone saved 45.199 seconds. A new login returned the same position. Hiding and showing the collection restored 239 books. Reopening on the phone matched the saved position exactly. |
| Resume on a second client | After another short play and stop, a fresh MediaCore client on the Mac read 46.886 seconds. A muted AVPlayer sought within 1 ms of that timestamp and advanced past 49 seconds. The Mac closed without writing progress. Another login confirmed one saved book at 46.886 seconds. This exercised the provider and player independently of the Mac interface. |

**Open after the live pass.** The live library had no single-file title. See the separate M4B test below. On hardware repeat setup by touch and check audible playback across the file boundary, lock screen and headphone controls, interruptions and background transitions. On a smaller and a larger iPhone check long metadata, VoiceOver order, Reduce Motion, external keyboard access, restored video filters, profile changes and both choices in the position prompt. The simulated connection failure and recovery used the listening model directly. Repeat those steps by touch. An uncoached walkthrough and its first wrong turn are still outstanding. iPad, Mac, Apple TV and CarPlay navigation remain outside this iPhone review.

### Listening with a locked iPhone

**Before implementation.** Start in [A12](native/iphone-audiobooks-player.png) or [A39](native/iphone-audiobooks-plain.png). The existing player follows the chapter. The original system controls published a book title, author, position and intended speed without artwork. A file change depended on a periodic check followed by a new stream request. A single file without server chapters always used one timeline. The existing iPhone captures above establish the visual baseline. A repeat simulator install stopped with Mach error −308 before a lock screen capture.

**Present review.** Open the editable local `design/Audiobookshelf playback.figcraft` at L00, L09 or L12. Walked the 29 linked frames in FigCraft CLI Present. All 170 interactions resolve and each frame has a return route. Two local Apple libraries resolve. No new in-app surface. The phone owns the [system controls](previews/iphone-audiobooks-lock.png) and [artwork fallback](previews/iphone-audiobooks-lock-plain.png). Layout, system language and visible controls can vary by iOS version. This is the iPhone-only listening experiment. No new entry points on iPad, Mac, Apple TV or CarPlay. Headset tests are deferred.

| Task | Observable result and return |
| --- | --- |
| L00 → L01 → L02 → L03 | Resume, then press L to model locking. The first review mixed two example durations. Corrected the examples so 27 seconds in chapter two matches 1 minute 57 seconds in the four-minute recording. The system shows the whole book. |
| L03 → L04 → L15 or L16 | Pause, go back 15 or forward 30 seconds, stay paused and unlock with U. Preserve the same absolute position in the player. Scrub across a file boundary without changing books. |
| L03 → L13 or L14 | At two minutes the next file should already be ready. No sentence should be lost or repeated. T models the chapter timer, which must pause at 2 minutes 30 seconds before the next chapter. Unlock and resume. |
| L12 → L18 → L20 | Choose a chapter in a single recording. Prefer the server list, then embedded chapters. A file with neither stays on the whole-book timeline. L09 → L10 → L17 → L22 also checks missing artwork and pause. |
| L01 or L03 → L08 | F models a failed request. Retry returns through opening. Cancel returns to the collection. An abandoned attempt must never take over the next recording's artwork or remote controls. Closing releases the system controls. |

**Playback checks.** Use `python3 scripts/audiobookshelf-fixture.py --media` for two quiet 440 Hz WAV files and a four-minute AAC M4B with a QuickTime chapter track. This option needs a local FFmpeg executable to generate the original test recording. No new dependency or media file ships with Kater. The default fixture remains silent. Run [AudiobookTests](../Tests/MediaCoreTests/AudiobookTests.swift) with `KATER_AUDIOBOOK_MEDIA=1`. Run the original session test with `KATER_AUDIOBOOK_FIXTURE=1` separately to keep writes and token expiry independent.

- The first M4B test returned zero chapters for an undefined language. The [reader](../Sources/MediaCore/Audiobook.swift) now includes the languages available in the asset when asking AVFoundation for titles. It found all three chapters at 0, 90 and 150 seconds via authenticated ranges. A supplied server chapter won over the embedded track. The timer stopped at 150 and a fresh session reopened at 180. No chapter data was returned by the fixture for this book.
- The first rewind after a stop at the exact end of a file could remove the item before the seek completed. [ListeningQueue](../Sources/MediaCore/ListeningQueue.swift) now replaces an ended item. The repeat verified the timer at a file cut, a rewind, automatic advance at 1.5× without a progress callback at the cut, a jump across files and end of book. One successor is prepared within 30 seconds of the cut. A failed advance retries at the next file offset.
- A separate unmuted Mac run used the same queue and authenticated loopback streams. Two files were queued before the cut. In a system audio capture, every 5 ms window between onset and end of the tone had a 440 Hz amplitude above 45% of peak, including the cut. The median wall-clock offset changed by about 7 ms between the two files. This is a signal check on the Mac. It does not measure phone speaker output, remove encoded silence or establish sample-accurate playback for every codec.
- The iPhone simulator build for testing succeeded with string extraction. The checker reported 1,010 entries, 125 dynamic keys and 772 compiler keys. Existing app labels supply the fallback title. iOS chooses the system presentation. No new interface strings were needed.
- Two Mac test selections covered 15 distinct tests. The media run passed seven audiobook tests and skipped the original round trip. The second run passed the original round trip and the storage regressions, with the media test disabled. Both used the isolated MediaCore package and the local fixture. No catalogue or progress changes were made to the live service in this follow-up.

**Review remains open.** The second simulator install eventually succeeded. The device was still displaying the Apple logo during both screen checks. Two concurrent simulators placed the Mac under severe memory pressure. Shut down the dedicated listening simulator before the app could launch. The physical iPhone was disconnected from Xcode. The last signed-in hardware pass above predates these changes. Neither the new lock screen controls nor locked background playback, phone speaker continuity, interruptions or VoiceOver were observed on the new build. No new native screenshots or uncoached observations are claimed. The linked lock screen images are FigCraft previews.

For the next hardware pass, start L02, lock the phone at 1:57, let the two-minute cut pass, pause on the Lock Screen and verify that the displayed time stays still. Go back 15 seconds, forward 30 and scrub while paused. Resume, return to Kater and check chapter time against the book clock. Repeat with the chapter timer, missing artwork and a single M4B. After Stop, verify that a late cover or remote command cannot restore the old session. Compare German and English with the opposite device language. Keep real server artwork and account information out of captures.
