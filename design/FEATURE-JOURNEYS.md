# Feature walkthroughs for builds 20–39

> Keep Apple template content inside eligible Apple UI mock-ups. Do not extract it. See the [preview restrictions](previews/README.md) before sharing.

This follow-up to the [first audit](REVIEW-20-39.md) uses the [delivery inventory](../docs/ROADMAP-DELIVERY.md), the [roadmap](../ROADMAP.md), Git history and the working copy of build 39 at the start of the review. Builds 27–29 and 30–35 include grouped commits. The comparisons use the starting app with the first audit's edits. The historical review relied on the inventory and Git history.

## Before editing the product

The local `design/Feature Journeys.figcraft` supplements the existing walkthroughs. Select iPhone, iPad, Mac or TV, then the frame with the matching suffix. Use Present, follow the named actions and return with Back or Escape. There are fourteen starts on iPhone, twelve each on iPad and TV and eleven on Mac. The CLI opens each frame in Present mode, with destination and return-path checks against the saved document. The screens are storyboard states with fictional content. Some intermediate menus, input and elapsed time are condensed. Sidebars on large screens also let the reviewer jump between tasks.

The baseline uses the actual SwiftUI views with isolated test data, including a long title, profiles, two providers and a queue. Inspect the active account, read a form with values filled in, cancel a destructive action and go back. The initial check found provider links competing with preferences, an English default profile in German, a stale PIN form after switching, the destructive queue action ahead of the titles, anonymous port and redirect values, a hidden reroll action, and a long flat playback form.

## Tasks and acceptance criteria

These tasks apply to phone, tablet, desktop and TV unless a platform limit is noted. CarPlay has its own audio and parked-display tasks in [Alpha](README.md). These changes do not add a vehicle screen.

| Builds and feature | Start and task | Observable result and return |
| --- | --- | --- |
| 20–29 · fitted art, typography, paging, edge-to-edge shelves, focus, language and metadata | H0 → H2, S0 → S9. Open the full hero, inspect a long title, change the app language independently of metadata. | Show the full image and primary action. Keep artwork readable, return to the same selection and preserve provider names. Check wide layouts and TV focus. |
| 21–31 · player overlay, scrubbing, track controls, seek cancellation, speed, skip, autoplay, spoilers, sleep and queue | P1 → PA, P0 → P2/P3/P6, H1, Q0 → Q2/Q5, Q3–Q4. Pause and seek, select audio and captions, reorder and clear the queue. | Pause and the scrub position survive interaction. Declining a clear leaves order intact. Closing the queue returns to the player. Keep queue order separate from autoplay. |
| 32 · B1–B6, C1–C2, D1, P9 · accounts, storage, renewal, Emby, profiles | S0 → S1–S8, C1/C4–C7. Identify the active profile, unlock another, retry and cancel. | Keep working sources reachable. Never leave another profile's PIN visible. Warn before discarding progress. Preserve the active profile and pending positions on cancellation. |
| 33 · C3 · Plex | S4 → C2–C3. Pair, choose a server and locked profile, back out. | Code stays legible, cancellation clears the sign-in and no other account changes. |
| 32–39 · D2–D5, L6–L9, G3 · unified search, versions, conversion, offline | HB → HC/HD, H2 → HM → V0–V4 and D0–D4, plus [frames 64–87](REVIEW-20-39.md). | Preserve the query on reset. Require a deliberate cut/position choice. Only offer the original beside the correct version. Resume or remove a local transfer without touching the server. Downloads exclude TV. |
| 32–37 · E1–E7, F6, H2, H5, P13 · files, folders, WebDAV, SMB, NFS, identification, ratings, links, Shortcuts | F0 → F1–FB, L0 → L1, T0. Browse or type a host, check identity and port, cancel discovery, identify a movie, inspect a handoff and cancel removal. | Keep values labelled after entry. Recover from an unavailable host without retyping the form. Keep external searches and handoffs explicit. Preserve original media. Local folders, external handoffs and Shortcuts are platform-dependent. |
| 32 · P11–P16 · discovery, watch history, collections, extras, suggestions and alerts | H0 → H2–H9 and HA–HJ. Try a short runtime, reset, choose again, play or close. Edit an ordered or smart collection. | Show a single primary play action, an explanation for no results and a way back. Keep titles when deleting a collection. Follow a show near its episodes where notifications are supported. |
| 32–37 · F5, P1–P2, P4–P7, P19 · audio delay, subtitle alignment, forced tracks, series speed, community markers and Mac controls | P0 → P2–P9, P1 → PD, P5 → PE, U2 → U8/U9 and U6 → UA/UB. Change one preference and return. | Preserve device and series defaults independently. Reject uncertain alignment. Explain conversion and optional network requests. P9 is Mac-only. |
| 34 · F4, P3 · OpenSubtitles | P5 → U0 → U1–U4/U7, T0 → U5. Review the cost of a preview, switch back to the original and cancel removal. | Never spend an additional download to apply the preview. Keep automatic downloads opt-in. |
| 35 · F3 · Trakt | T0 → T1–T6. Inspect code, sharing choices, ratings and an uncertain transfer. | Sign-in must keep sharing off by default. Allow review or cancellation without silently resending an event or changing server history. |
| 32–39 · P17–P18 · gesture controls, lock, jog wheel and chapters | P1 → PC → PA/PF. Try the controls for this device and return to the title. | Use the phone and tablet edges to seek, hold to accelerate and release to restore speed. Restore locked controls. On TV check chapter focus, click wheel, captions and the previous channel. On Mac repeat with the keyboard. |
| 37 · diagnostics, reconnect and large-file recovery | P1 → PB and P5 → P7. Inspect route and recovery, cancel a retry and review the report. | Show the requested playback method. Preserve position. Never include a private address in the diagnostic export. |
| 32, 38–39 · L1–L5, L8–L9 · last channel, replay, reminders, multiview, groups and quality | I0 → I1–I9. Search, pin, switch streams, try a second channel and return. | Group selection and focus must survive closing the guide. Make an empty search recoverable. A denied second stream must leave the first playing. Reminders exclude TV. |

Storage migration, ordering and performance tests, streaming internals, archive checks, licensing and cloud research have no independent screen. Their relevant user-facing states appear above. Planned integrations do not count as shipped controls.

## Recovery after removing the last source

On the German iPad simulator, a returning viewer with no remaining server could only see providers. The app’s toolbar action had no navigation bar in this state. The first-run and Mac sidebar already have independent routes. For iPhone, iPad and TV, open E0 in Present and choose Profiles & Settings → Profiles (E1 → E2). Return to E1, finish and open E3. Closing Files or Network Folders must return to E0. Neither task should require starting a connection or disclosing a password. Keep the provider list primary and use explicit secondary actions below it. Check the original first-run experience separately.

## Title detail revision

<p>
  <a href="previews/iphone-movie-detail.png"><img src="previews/iphone-movie-detail.png" width="31%" alt="Movie description below Play and More"></a>
  <a href="previews/iphone-show-detail.png"><img src="previews/iphone-show-detail.png" width="31%" alt="Episode list follows the description"></a>
  <a href="previews/iphone-episode-menu.png"><img src="previews/iphone-episode-menu.png" width="31%" alt="Episode number in the menu beside Play"></a>
</p>

In the earlier [title study](REVIEW-20-39.md) transfer and source controls split the description from the episode list. Start at H2 (film) and HE (series). Read the description and scroll straight into episodes or cast. Open the ellipsis beside Play (HM or HN). Check the watchlist, download confirmation, the actual episode number and versions. Try the alternative cut, cancel, and check that the season and scroll position survive. The watchlist belongs to the title. Playback, versions and downloads target a specific film or episode. On TV omit downloads. The compact transport control is reserved for playback. Network and file actions stay out of the reading order. Home’s separate save shortcut is unaffected.

## Portrait playback on iPhone

<p>
  <a href="previews/iphone-portrait-live.png"><img src="previews/iphone-portrait-live.png" width="31%" alt="Channel controls below the live picture"></a>
  <a href="previews/iphone-portrait-film.png"><img src="previews/iphone-portrait-film.png" width="31%" alt="Film timeline, transport and volume outside the video"></a>
</p>

The previous iPhone capture placed the pause control and volume rail across the picture. Open PL → PM/PN/PQ (live, pause, step and volume), PP (lock) and PO → PR (movie, scrub). Keep one uninterrupted video rectangle with no control, shade or title inside it. Captions are part of the viewing content. Use the black areas for the station, programme, player actions and sound level. Keep the controls present beyond five seconds. Test a narrow phone, large text, loss of a schedule, lock, a second channel and rotation. Landscape and iPad retain their overlay behaviour. The system volume and external playback routes stay under iOS control.

The nine portrait studies PL through PT use monochrome sample artwork. The live match uses the pitch and the film uses the folded pattern. A comparison of the exported frames verified that every pixel above and below the video remained unchanged. All 484 frames opened in Present and the 4,114 prototype connections remained valid. These changes apply to the design examples only.

### iPhone hardware follow-up

The first device UI test exposed English accessibility names for the channel list, channel changes and the volume slider with German selected in Kater. The player now passes localized keys to the SwiftUI labels and applies the app language to the adjustable UIKit volume slider itself. The FigCraft interaction stayed the same. The repeat check opened all 484 frames in Present and verified 3,653 clickable targets and returns in the walkthrough.

Five XCUITest cases passed across two runs on an iPhone 16 over USB on 18 December 2026. A separate signed test host used the app’s actual player, title views and menus. The test account, playlist document and Jellyfin responses were isolated from the viewer’s accounts. The phone fetched the HLS video directly from both broadcasters.

- **Live TV** · In PL → PN → PM → PL, the phone decoded [BR Fernsehen Süd](https://www.ardmediathek.de/br/live/Y3JpZDovL2JyLmRlL0xpdmVzdHJlYW0tQlItU8O8ZA), switched to [NDR Niedersachsen](https://www.ardmediathek.de/video/ndr-fernsehen-niedersachsen-livestream/ndr-niedersachsen/Y3JpZDovL25kci5kZS9MaXZlc3RyZWFtLU5EUi1OaWVkZXJzYWNoc2Vu), paused, resumed, returned to BR and closed. All three tunings produced successive 1280 × 720 video buffers. The AVPlayer access log reported zero stalls during this short check. Playback stayed muted and system volume was unchanged.
- **Placement and language** · Seven seconds after each tune, the 393 × 852 pt display placed the station at y = 180–201, the picture at 269–490, transport at 587–669 and volume at 684–712. The controls remained accessible and clear of the picture. The accessibility tree reported “Sender”, “Vorheriger Sender”, “Nächster Sender” and “Lautstärke” with German selected and English as the process language. The [portrait capture](native/iphone-portrait.png) uses a fictional station. The video layer is black in this window capture.
- **Title menus** · Tested [the film in German](native/iphone-film-menu-de.jpg) and the episode in [German](native/iphone-episode-menu-de.jpg) and [English](native/iphone-episode-menu-en.jpg) with the opposite process language. Each case opened More, verified the three actions, checked the exact download target, dismissed the confirmation, inspected two versions, closed the sheet, added and removed the item on the isolated watchlist and confirmed the same scroll position. This iOS version displays the confirmation as an anchored popover. Tapping outside is the native cancellation action. No download started.
- **Alternative cut** · For episode two, opened the [position choice](native/iphone-position-de.jpg) for the longer cut, verified the choice at 5:20, cancelled and returned to the original episode and progress.

## Decisions after comparing the app

- The [source list](previews/iphone-sources.png) separates libraries and TV. A saved name or connection count identifies the provider without exposing a host as the default secondary label. Services and privacy have their own destination. The TV settings screen also gives profiles and services a direct route. A checkmark identifies the active [profile](previews/ipad-profiles.png). Unlocking and editing have separate cancellation paths.
- [Playback](previews/tv-playback.png) keeps frequent episode settings at the top. Track preferences and subtitle appearance belong together. Transcoding and the live buffer are in Player & Streaming. The same timing control adapts to narrow widths, in 50 ms audio steps and 100 ms subtitle steps. The walkthrough now shows one step in each direction and the return to zero. The actual controls allow repeated changes. Removal of subtitle access requires confirmation from either entry point.
- The [phone queue](previews/iphone-queue.png) and [Mac queue](previews/mac-queue.png) play a title from its row. Reordering and removal use the row menu. Clearing requires confirmation. The [suggestion](previews/iphone-surprise.png) puts Play above the filters. Another pick is offered only for more than one candidate. A library with no available titles calls for a connection check, while a filter mismatch offers a reset.
- Existing folders precede setup. Search appears only when there are files to search. Persistently labelled [SMB](previews/iphone-smb.png), NFS, WebDAV and Trakt fields keep the port, server, path and redirect understandable after typing. Optional TMDB token removal asks for confirmation.
- The channel browser gives the Guide control room to avoid breaking the German word. Group and title matching searches gained recovery actions. Dates, running times, multiview audio labels and spoken scrub positions use the app language. The diagnostic payload retains its stable field names. Provider data, account names, technical identifiers and movie titles are independent of the interface language.
- The paused transfer reads only the length of the last recorded block for display. It ignores a missing, truncated or out-of-range checkpoint. The writer still verifies the saved data before resuming. The delete confirmation names the title and explains that the original stays on the server.
- System menus, navigation stacks, confirmation dialogs and form controls handle actual interactions. Custom layouts keep the channel grid readable at TV distance, preserve the geometry of the programme timeline, and reflow timing buttons without changing their order. The Mac play control has an explicit light backdrop over dark artwork. Compact navigation titles and shorter picker labels fixed clipped German text in the comparison.

## Native comparisons

These captures use isolated fictional media on iPhone. The right column shows the SwiftUI implementation. Follow the links to inspect each screen at full size. The prototype can use different media and a different language from the app.

| Task | FigCraft preview | Native capture |
| --- | --- | --- |
| Play or save the current episode | [Episode menu](previews/iphone-episode-menu.png) | [More in English](native/iphone-episode-menu-en.jpg) · [More in German](native/iphone-episode-menu-de.jpg) |
| Inspect the available cuts | [Versions sheet](previews/iphone-versions.png) | [Sources & Versions](native/iphone-versions-en.jpg) · [Position choice](native/iphone-position-de.jpg) |
| Resume a paused transfer | [Downloads](previews/iphone-downloads.png) | [Transfers and local copies](native/iphone-downloads.png) |
| Change channels in portrait | [Live player](previews/iphone-portrait-live.png) | [Controls around the video layer](native/iphone-portrait.png) |

## Evidence and limits

The [native comparisons](#native-comparisons) pair selected prototypes with the running views. The [task list](#tasks-and-acceptance-criteria) describes the routes through the private interactive walkthrough. That walkthrough simulates actions with fictional data. The editable file is the source. Its final link check covered 484 reachable frames across four pages, 49 starts and 4,114 interactions including return keys. Each frame was opened with FigCraft Present. The graph check verifies a route back to a start. It cannot verify human behaviour, gestures or remote focus.

The first pass covered the core journeys before code changes. Revisions added explicit cases for access removal, timing, library search, platform controls, alerts and missing titles. The comparisons use real SwiftUI views with isolated test data. Directly rendered subviews do not reproduce the entire surrounding navigation bar, keyboard, video layer or focus chain. Screens styled in English can contain German media names and vice versa.

| Check | Evidence |
| --- | --- |
| iPhone 16 over USB | The test host displayed the production SwiftUI views with isolated, fictional data at 393 × 852 points. German light, English dark and a German accessibility text size covered selected views. Checked paused, active and completed transfer rows together. A local MP4 started, paused, sought to 12 seconds and resumed. The updated film and episode views were captured in German, English and large type. |
| Portrait video | The test host played a muted local MP4 through both the file and channel paths. The active AVPlayerLayer reported a 393 × 221 pt video rectangle between y = 269 and y = 490. It was ready for display before and after the normal five-second fade. Window captures omit the decoded frames and show black in this area. Playback progressed to 7.31 seconds. The forward channel action selected a second fixture and its layer was ready. This checks layout and local playback. The separate hardware follow-up above covers two live broadcasts. |
| iPhone simulator | An isolated episode view showed the current episode, More beside Resume, and the season immediately below. The XCTest runner failed to identify the process at launch, before the first tap. The subsequent hardware tests completed the menu and return paths. |
| iPad and TV | The 834 × 1210 iPad simulator and 1920 × 1080 tvOS simulator rendered the views with the same test data. The remote UI test entered the 60,000-channel list, moved down and up, and verified the original focus without starting playback. The standalone TV search capture was blank. A second test opened the full Search tab from the sidebar and verified the search UI. TV focus also reached Profiles & Settings and returned. The German iPad test with English system language opened the three playback sections, Profiles, Trakt and Files, then returned to the screen with no connections. |
| Mac | AppKit hosted the SwiftUI views in offscreen windows with an isolated store. Reviewed German and English, light and dark windows and multiple widths. This method does not test keyboard traversal or system materials in an active window. |
| Builds and language | All four targets compiled in the first review. The iPhone Release and iOS simulator test targets were rebuilt after the iOS label fix. The iPhone and Mac included the hybrid player. The simulator builds used AVPlayer. The catalogue check covered 959 entries, 124 dynamic keys and 780 unique compiler keys across the four builds. It found no missing German entries or mismatched format arguments. It cannot verify wording or the language of system controls. |
| Regression tests | The storage-enabled Swift run passed 169 of 180 cases. Eleven cases needed additional fixtures and were skipped. The isolated Plex run passed three cases. The 10,000-station guide test preserved the cached schedule and favourite after a failed refresh, then retried and returned to the original row. The MP4 viewing test passed queue precedence, credits and recap behaviour, countdown, check-in, sleep, speed and timing after reopening. |
| Local walkthrough | The WebKit check followed all 3,653 clickable targets and returned to their starting views across the four platforms. Escape bindings are counted separately in the FigCraft total. The gallery contains 268 native captures, including 163 pairs with an earlier implementation. The download pairs show an intermediate revision where the German playback button wrapped. The final row uses the shorter Play label in the offline section and keeps the full action for accessibility. The other platforms’ captures predate the final phone refinements. WebKit loaded the images and exercised the comparison and zoom controls. See the [earlier design review](REVIEW-20-39.md#figcraft-walkthrough) for downloads, versions, filters and live TV. |

### Local iPhone installation

On 18 December 2026 the signed Release configuration replaced the isolated test host in place on the USB-connected iPhone 16. The last in-place update included the route to settings and files without a server, the title menu, portrait playback and localized player accessibility names. The temporary XCTest runner was removed. The source copy matched the working tree. The signature passed verification and the fixture video was absent. The process was still running after launch and the installed app reported 0.1.0 (39). This is a local revision of build 39 with no TestFlight upload. Only the foreground test host temporarily kept the display awake. It made no change to iOS Auto-Lock.

### Remaining acceptance work

For the revised player, repeat rotation, PiP, tall media, scrubbing, lock and multiview with a real source. The updated simulator checks for German live controls and portrait scrubbing compiled. They still need a run against the local server fixtures. No participant was observed without coaching. A first wrong turn cannot be recorded yet. Physical Siri Remote, CarPlay, full VoiceOver traversal, reduced motion, hardware keyboard focus, split-view resizing and account-specific behaviour with production providers remain open. No real third-party pairing, permission grant, notification, transfer or destructive operation was performed with a viewer account. Existing server, share and licensing gates in the delivery inventory still apply. The test data do not establish that every provider and every gesture works on hardware.
