# Play a catalogue recording in Kater Test

[Listen when ready](https://github.com/SebastianKater-Wegscheider/Kater/issues/255) and [authorised streaming](https://github.com/SebastianKater-Wegscheider/Kater/issues/256) share the same task. Select *Red Ferry* by Mara Vale, hear the selected recording and get back to the same album or search. Playback must never submit a request, add an album, buy music or save a download.

## Before and proposed

At the starting revision `63e12f6`, the [catalogue](PERSONAL-CATALOGUE.md) detail offered [Request and Check Status](native/listen-before.png) for an absent *Red Ferry*. The same iPhone simulator run showed [Play after indexing](native/listen-indexed.png) following a single confirmed submission with a lost acknowledgement. The [album sheet](native/personal-album.png) confirmed a single album. These captures use the existing fictional service.

| Checking the selected song | Confirming a request | Waiting in the same detail | Album and track selection |
| --- | --- | --- | --- |
| ![Playback check with Cancel](previews/ready-check.png) | ![Separate actions for submitting with or without playback](previews/ready-confirm.png) | ![German two-minute explanation and Stop Waiting](previews/ready-wait.png) | ![Play Album above the recording list](previews/ready-album.png) |

The prototype uses original fictional drawings. See the [preview rules](previews/README.md). Use the existing native detail, progress indicator, confirmation sheet and playback accessory. Keep the opaque TV confirmation and its Back action. Keep the keyboard in the search view on Mac and return focus to the selected row on TV. Preserve the centred cover in compact layouts and the side-by-side TV detail. No request surface is added in CarPlay.

## Decisions before implementation

1. Selecting a song result or its album row opens detail and immediately checks playback. Show progress there with Cancel. Returning from the player or reopening a request status must not replay the song. Selecting an album opens its track list. Only Play Album starts the album.
2. Prefer the selected profile’s exact library copy. If missing, try the configured, authorised stream within the same account and quality ceiling. A missing provider, ambiguous version or offline source must never trigger acquisition. Offer Retry where useful. Leave Request reachable only for an eligible result.
3. Keep Send Request, Request & Play and Cancel separate. Explain the scope and the possibility that a held album joins the library. Ordinary Send never authorises playback. Request & Play waits on this detail for at most two minutes. Start only the confirmed matching recording or album. Late indexing is possible. Check status after an uncertain reply without resubmitting.
4. Stop Waiting, Back, a profile or source change, another playback choice or a skip invalidates pending playback. A confirmed request remains on the server. After timeout, offer a fresh check and explicit Play. Preparing the next available recording must preserve album order and repeated playlist entries. Never acquire a missing track to complete a queue.

The direct stream frames P004, P084, P164 and P244 retain the recording’s cover, as do the queue thumbnails in P013 and P253. Compare the existing [mini player](previews/music-accessory-large.png) and [Now Playing](previews/connect-music-player.png) drawings in the [earlier player review](MUSIC-CANDIDATE.md). Reuse available artwork for the same recording and account in the active session. Use the existing symbol if the image is missing.

## Editable walkthrough

Open the local `design/Play When Ready.figcraft`. The table gives English and German frame pairs. The file stays local. The converted Apple libraries were absent from the checkout. The drawings use original geometry and familiar native layouts.

| Platform | Results | Check | Confirm | Wait | Album | Queue | Playlist |
| --- | --- | --- | --- | --- | --- | --- | --- |
| iPhone | P000/040 | P002/042 | P006/046 | P007/047 | P010/050 | P013/053 | P014/054 |
| iPad | P080/120 | P082/122 | P086/126 | P087/127 | P090/130 | P093/133 | P094/134 |
| Mac | P160/200 | P162/202 | P166/206 | P167/207 | P170/210 | P173/213 | P174/214 |
| Apple TV | P240/280 | P242/282 | P246/286 | P247/287 | P250/290 | P253/293 | P254/294 |

In Present, choose the first recording. During a check, select the status to simulate success or the title area to advance to the next source and then unavailable. Select Request and try each confirmation choice. During waiting select the progress label to simulate readiness, the duration to simulate timeout, or Back to leave. The album’s first row models direct selection. Use the separate playlist example to check repeated songs. The prototype compresses the results, playback controls and source transitions. Simulated events on labels are test controls only.

## Verification

The first TV waiting frame sent the simulated ready event to the wrong destination. Moving the two interruption events onto the artwork cleared that overlap. The revised Present walkthrough visited all 320 frames across 144 scripted paths, including both languages on each layout. The separate destination pass brought total coverage to 888 distinct links, 222 per platform, including cancellation and return paths.

### Running app

| Direct playback | Stream unavailable | Waiting after confirmation | Imported and playing |
| --- | --- | --- | --- |
| ![Play is primary above a separate Request action](native/listen-direct.png) | ![Try Again and Request on iPhone](native/listen-unavailable.png) | ![Two-minute limit and Stop Waiting in detail](native/listen-wait.png) | ![The selected recording plays after indexing](native/listen-imported.png) |

The first iPhone render gave Play and Request equal visual weight during streaming. The revised detail keeps Request secondary while streaming is available. If a stream is unavailable, the retry action and the existing request flow remain separate. The native player stays in the accessory so the recording, artist and destination remain in view. The waiting state replaces the action area without hiding the cover. The confirmation fits on a compact phone. The confirmation shows the destination and account, so the capture stays local.

An earlier direct stream showed the cover on the detail page and a note symbol in the accessory. After reusing the matching catalogue artwork, the iPhone retained the studio cover through the result, detail, mini player, [Now Playing at five seconds](native/listen-player.png) and return. The similarly named live recording kept its own artwork. On [iPad in portrait](native/listen-ipad.png), the centred detail from P084 sits below the tabs. The bottom accessory preserves the selection when the expanded player closes. The player reached five seconds on iPad too.

In the German iPhone run, [Warten beenden](native/listen-waiting.png) left [the request active](native/listen-stopped.png). After indexing, [Abspielen](native/listen-readyafterstop.png) appeared without a player. The service saw exactly one request and no successful stream. The English tests use German system language preferences and the German test uses English preferences.

On Apple TV, the [studio and live results](native/listen-tv-results.png) kept distinct artwork. The [playing detail](native/listen-tv.png) retained the left cover and right actions of P244. The remote initially focused the mini player. The native accessory keeps playback controls available at the bottom in place of the simplified progress illustration. The studio cover was visible on the shelf, result, detail and accessory.

The full-screen TV confirmation kept Send Request, Request & Play and Cancel visible. Moving down from Send Request reached Request & Play. After confirmation, focus returned to [Stop Waiting in the recording detail](native/listen-tv-wait.png), in line with P247. The imported recording played without another selection. The first fixture exposed only album covers, leaving the imported single with a note symbol. After the fixture made track artwork available too, the imported recording kept the same cover. Back from direct playback returned focus to the selected search result with the mini player still visible.

| Imported track on Apple TV | Back to the selected result |
| --- | --- |
| ![Cover and mini player after indexing](native/listen-tv-imported.png) | ![Focus on the selected recording](native/listen-tv-back.png) |

Start `python3 scripts/music_fixture.py --personal --port 18950` and use a fresh simulator for each `PersonalCatalogueUITests` task. Run `testListenNow` for direct streaming, `testRequestAndPlay` for a delayed import and `testStopWaiting` for cancellation. The test service uses fictional metadata, illustrations and a calibration signal. The player runs through the actual sign-in, approval, search and stream interfaces. The regular App Store build has no catalogue playback surface.

| Simulator and action | Mini player visible | Pause control observed | Service check |
| --- | --- | --- | --- |
| iPhone, select song | 2.04 s | 3.09 s | Stream without a request |
| iPhone, confirm Request & Play | 12.04 s | 13.13 s | One request and successful streaming |
| iPad, select song | 1.83 s | 2.88 s | Stream without a request |
| Apple TV, select song | 1.26 s | 2.32 s | Stream without a request |
| Apple TV, confirm Request & Play | 13.35 s | 14.54 s | One request and successful streaming |

Each measurement is a single UI upper bound from the start of the tap or remote selection. XCTest waits for event delivery, UI settling and accessibility polling. These numbers do not measure first audio or establish a service guarantee. The service simulates about 12 seconds of indexing delay.

### Coverage and limits

The runs used fresh iPhone 17e, 11-inch iPad Air and Apple TV 4K (1080p) simulators on 27.3. On iPad the initial test stalled when dismissing the keyboard between account fields. Keeping it open allowed sign-in to complete. Two interrupted simulator runs during host sleep were discarded. The direct playback rows and TV confirmation used the revised artwork handling. The repeated iPhone request and cancellation runs used the updated fixture. [German waiting controls](native/listen-wait-contrast.png) remained visible in dark appearance with Increase Contrast and extra-extra-large text. Stop Waiting kept playback idle when the delayed result arrived. The English confirmation path used light appearance. Each used the other device language.

The unsigned Mac Debug build passed. Localisation checks on compiler output passed for iOS, tvOS and macOS. Interactive Mac playback, window resizing, the complete two-minute timeout, album and playlist transitions in this flow, VoiceOver, Reduce Motion and an uncoached walkthrough remain outside these runs. No live service, physical device, route change or audible listening test was involved.
