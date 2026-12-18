# Library and Live TV · design review of builds 20–39

> Keep Apple template content inside eligible Apple UI mock-ups. Do not extract it. See the [preview restrictions](previews/README.md) before sharing.

See the [current title walkthrough](FEATURE-JOURNEYS.md#title-detail-revision) for the later move of versions, watchlist and downloads into More beside Play. Frames 64–87 preserve this earlier comparison.

The two earlier local FigCraft files cover 63 frames. [Alpha](README.md) includes a sample search, the guide and continuation across devices. First Run covers setup and recovery. Neither file walks through saving a copy, choosing an edit, clearing a search filter or navigating the large channel list. There may be other design work outside this checkout.

This review compared the local prototypes, Git history, release notes, code and simulator captures. Some changes landed together, especially through builds 29 and 35. The review did not run twenty separate binaries. The observations below come from inspecting the product, without a user study.

## What changed

| Task | Problem in build 39 | Design decision and check |
| --- | --- | --- |
| Watch offline | Starting a download depended on inspecting file versions. Transfer controls and removal competed for attention. | Start from the movie or suggested episode on a saved Jellyfin connection. Explain the foreground and embedded-track limits before transfer. Group transfers and verified copies in Library. Confirm removal separately. Check that the server original stays untouched. |
| Pick a cut | Technical details and matching actions occupied the title page. An edit with a different duration could make a saved position misleading. | Show the synopsis first. Open a native sheet grouped by source. Compare name, format, duration, audio and playback path. Associate the download with the original file. Ask before carrying progress to a different edit and hide that option beyond its duration. Keep title matching separate. |
| Use German on an English device | The app setting, system language and strings assembled outside SwiftUI could disagree. A number of menu values, failures and accessibility actions lacked translations. | Resolve app copy in the chosen locale. Keep account labels, channel names and provider descriptions intact. Check menus, alerts, plurals, relative times and notifications in both language combinations. |
| Find a title or a programme | A content category could exclude the selected provider. An empty result gave no direct way to clear both filters. | Keep compatible selections. Let the newest selection take precedence if they conflict. Clear both filters without deleting the query or changing the saved default. Keep the Live TV group search separate. |
| Browse IPTV | Repeated headings and uneven metadata made adjacent channels hard to compare. The group column could leave too little room for programme columns. | Use the width remaining after navigation. Show end time and progress on compact rows, now and next on wide rows. At accessibility sizes allow text to wrap and put the end time on its own line. Keep playback and favourite actions distinct. |

## FigCraft walkthrough

Open the local `design/Library and Live TV.figcraft` in FigCraft and choose **Present** on one of the seven starting frames. The 24 editable frames use fictional media and fixed times. A graph check found 95 valid navigation links, a route to every frame and a path back to a start from every frame. The two linked Apple libraries resolve locally. Keep the working file and libraries local as described in [Design sources and limits](README.md#design-sources-and-limits).

| Start | Try this | Watch for |
| --- | --- | --- |
| 64 · Titel | Choose **Original laden**, confirm, pause, resume and play offline. Reopen the title, choose **Quellen & Versionen** and select **Langfassung**. | Can the viewer say which file will download and which position will play? |
| 83 · Downloads | Pause **Nordwind** while **Die Überfahrt** remains playable. Open **…** on the saved copy and cancel removal. | Can the viewer distinguish an unfinished transfer from a playable copy? |
| 74 · Suche | With **Arena** entered, select **Alle** to simulate the movie filter. Reset it and try **Alle Quellen** to restrict the source. | Does the query survive? Is the active restriction clear? |
| 73 · Sender | Find **Arena** in the channel search and start it. Inspect the programme details and return. | Can the viewer tell the result apart from a match in the general search? |
| 77 · Mac | Choose **Suche**, inspect the narrowed list and close it. | Do the station and schedule columns stay aligned? |
| 79 · iPad | Select **Sport** in the group column. | Does the selected group remain visible beside the channels? |
| 81 · Apple TV | Compare the focused station with the favourites group. | Can the viewer tell focus from selection at TV distance? |

The prototype simulates selected actions. The real app uses system menus, confirmation dialogs and remote focus. In the app, hold a channel for details or use the Mac information button. Resume advances simulated time in the storyboard. Only the server can confirm whether a particular original is downloadable.

<p>
  <a href="previews/iphone-title.png"><img src="previews/iphone-title.png" width="31%" alt="Title with one primary playback action"></a>
  <a href="previews/iphone-versions.png"><img src="previews/iphone-versions.png" width="31%" alt="Three versions from two sources"></a>
  <a href="previews/iphone-download.png"><img src="previews/iphone-download.png" width="31%" alt="Transfer with byte count and pause control"></a>
</p>
<p>
  <a href="previews/iphone-downloads.png"><img src="previews/iphone-downloads.png" width="31%" alt="Transfer and verified copy grouped separately"></a>
  <a href="previews/iphone-filter.png"><img src="previews/iphone-filter.png" width="31%" alt="Empty search with active filter and reset"></a>
  <a href="previews/iphone-channels.png"><img src="previews/iphone-channels.png" width="31%" alt="Compact channel rows with and without a schedule"></a>
</p>

Compare the wider [Mac](previews/mac-channels.png), [iPad](previews/ipad-channels.png) and [Apple TV](previews/tv-channels.png) studies.

## Checks and limits

- Local arm64 Debug builds succeeded for the iOS simulator, tvOS simulator and Mac using the AVPlayer configuration. Swift tests with storage fixtures passed 169 tests and skipped 11 that require additional fixtures. The separate [guide check](../scripts/check-guide.py) stepped through favourites, changed groups and navigated between the first and last of 10,000 channels. A failed guide refresh preserved the saved listings.
- Before this pass the catalogue had 401 entries. The baseline extraction yielded 730 distinct keys across three targets and 407 were absent. This includes format strings and names. A missing key does not always mean a visible English phrase. The updated catalogue has 924 entries. All 745 distinct keys extracted from the revised targets and 107 selected runtime keys had German entries. The two sets overlap. The [localisation check](../scripts/check-localizations.py) verifies German values, recognised format arguments, selected runtime keys and optional Xcode extraction output. It does not judge wording or guarantee coverage of every string composed at runtime.
- German app copy was inspected with English device settings in a 60,000-channel fixture on iPhone, iPad and Apple TV simulators. The phone also used dark appearance, increased contrast and an accessibility text size. The iPad portrait layout kept the compact rows. Apple TV had space for both schedule columns. The English channel and programme names in this fixture are provider data.
- A local Mac harness rendered SwiftUI views with a loopback fixture, including two cuts of one episode. It downloaded an original, verified and opened the saved file and removed the local copy. Offscreen rendering cannot validate system glass, gestures or remote input. The tests use fictional content.
- Still to verify on hardware are VoiceOver traversal, remote focus after returning from playback, actual TV viewing distance and interrupted downloads from a real provider. Check these before treating the study as release sign-off.

To repeat the text checks, build all app targets with `SWIFT_EMIT_LOC_STRINGS=YES`, then pass the directory containing their Xcode intermediates. Omitting the path checks the catalogue and dynamic keys alone.

```sh
python3 scripts/check-localizations.py "$DERIVED_DATA/Build/Intermediates.noindex/KaterTestFlight.build"
PLAYER_STORAGE_FIXTURES=1 scripts/test.sh -j 2 --disable-automatic-resolution --no-parallel
```

For the next feature, record its primary action, empty and unavailable states, recovery, and a route back before implementation. Compare a native capture with the design at compact and wide widths, then try German and English, larger text, keyboard and remote where applicable. Log the first wrong turn and what changed. The [build 39 reproduction notes](../docs/BUILD-39.md#reproduction) describe the separate simulator interaction tests.
