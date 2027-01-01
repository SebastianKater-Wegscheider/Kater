# Play a catalogue recording in Kater Test

[Listen when ready](https://github.com/SebastianKater-Wegscheider/Kater/issues/255) and [authorised streaming](https://github.com/SebastianKater-Wegscheider/Kater/issues/256) share the same task. Select *Red Ferry* by Mara Vale, hear the selected recording and get back to the same album or search. Playback must never submit a request, add an album, buy music or save a download.

## Before and proposed

At the starting revision `63e12f6`, the existing [catalogue](PERSONAL-CATALOGUE.md) detail offered Play for [an indexed recording](native/catalogue-resolved.png). The earlier fictional phone capture of an absent *Red Ferry* showed Request and Check Status. The [album sheet](native/personal-album.png) confirmed a single submission. The [player](native/personal-playing.png) followed a fresh library lookup.

| Checking the selected song | Confirming a request | Waiting in the same detail | Album and track selection |
| --- | --- | --- | --- |
| ![Playback check with Cancel](previews/ready-check.png) | ![Separate actions for submitting with or without playback](previews/ready-confirm.png) | ![German two-minute explanation and Stop Waiting](previews/ready-wait.png) | ![Play Album above the recording list](previews/ready-album.png) |

These are original fictional drawings. See the [preview rules](previews/README.md). Use the existing native detail, progress indicator, confirmation sheet and playback accessory. Keep the opaque TV confirmation and its Back action. Keep the keyboard in the search view on Mac and return focus to the selected row on TV. Preserve the centred cover in compact layouts and the side-by-side TV detail. No request surface is added in CarPlay.

## Decisions before implementation

1. Selecting a song result or its album row opens detail and immediately checks playback. Show progress there with Cancel. Returning from the player or reopening a request status must not replay the song. Selecting an album opens its track list. Only Play Album starts the album.
2. Prefer the selected profile’s exact library copy. If missing, try the configured, authorised stream within the same account and quality ceiling. A missing provider, ambiguous version or offline source must never trigger acquisition. Offer Retry where useful. Leave Request reachable only for an eligible result.
3. Keep Send Request, Request & Play and Cancel separate. Explain the scope and the possibility that a held album joins the library. Ordinary Send never authorises playback. Request & Play waits on this detail for at most two minutes. Start only the confirmed matching recording or album. Late indexing is possible. Check status after an uncertain reply without resubmitting.
4. Stop Waiting, Back, a profile or source change, another playback choice or a skip invalidates pending playback. A confirmed request remains on the server. After timeout, offer a fresh check and explicit Play. Preparing the next available recording must preserve album order and repeated playlist entries. Never acquire a missing track to complete a queue.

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

Native comparison and timing with synthetic services are pending. Present cannot measure stream startup, quality, provider traffic, keyboard or remote focus, spoken feedback or physical playback. No third-party account or real media was used.
