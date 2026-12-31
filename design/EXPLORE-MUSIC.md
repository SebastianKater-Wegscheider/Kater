# Explore music with an empty library

**FigCraft study for [#188](https://github.com/SebastianKater-Wegscheider/Kater/issues/188).** A new listener wants to find a studio album before adding any music. The [connected-library design](FIND-AND-SAVE.md) assumes at least one result. In the [native candidate](https://github.com/SebastianKater-Wegscheider/Kater/blob/58c5f7b45e1f699a2980b01fc5f70d36ad50fcfb/Sources/MediaPlayer/MusicBrowse.swift#L220), a successful response with no albums leads to Refresh. That action can find a later import. It cannot discover an unfamiliar artist.

| Library | Catalogue | Album |
| --- | --- | --- |
| ![Discover with no local albums](previews/explore-first.png) | ![Popular albums and a round artist portrait](previews/explore-phone.png) | ![An album available to save for later](previews/explore-album.png) |

Keep the familiar Discover destination, system search field and a two-option segmented control. Library is the default. Offer Catalogue only for an eligible service. Leave a full line between sections and put album and artist names underneath the artwork. Start with popular albums so a listener with no history can browse immediately. Choose a cover for details. Keep Play for a verified library copy. Save for Later stays on this device. These fictional frames do not offer acquisition, preview playback or service writes.

## Walk the study

Use the local editable **Explore Music.figcraft**. The first number in each pair is English and the second is German. The controls and drawings are original approximations. The [preview restrictions](previews/README.md) apply.

| Layout | Start | Catalogue | Empty response | Offline |
| --- | --- | --- | --- | --- |
| [iPhone](previews/explore-phone-de.png) | D000 / D022 | D008 / D030 | D020 / D042 | D021 / D043 |
| [iPad](previews/explore-pad.png) | D044 / D066 | D052 / D074 | D064 / D086 | D065 / D087 |
| [Mac](previews/explore-mac.png) | D088 / D110 | D096 / D118 | D108 / D130 | D109 / D131 |
| [Apple TV](previews/explore-tv.png) | D132 / D154 | D140 / D162 | D152 / D174 | D153 / D175 |

1. In Discover, refresh the empty library. Select Explore Catalogue. Read the [separate sign-in explanation](previews/explore-consent-de.png) and cancel. Check that Library still opens without another sign-in.
2. Repeat and simulate refusal. Try again. The study substitutes a decision for browser approval on phone, tablet and Mac and a [fictional short code](previews/explore-tv-approval.png) on TV. Choose the loading label to advance. No credential is created. The [device walkthrough](CONNECT-CATALOGUE.md) covers separate approval, expiry and local disconnection. Server-side revocation is managed by the service.
3. Choose *Harbour Lights* or the portrait of Mara Vale. Select the search field to simulate searching for that artist. Save the studio album, return to its originating list and reopen the same album. Confirm it remains saved. Use Library to return. Other albums and unrelated tabs illustrate context.
4. Start from the empty response or unavailable service. Retry returns to loading and Library preserves the existing sign-in. These starts deliberately keep an unavailable catalogue separate from an empty personal library.

## Evidence and limits

FigCraft Present visited all 176 frames in 32 scripted routes. The routes and supplemental checks exercised all 432 links in English and German. The study uses fictional data. A first pass gave the artist a generic square tile. The revised shelf uses a round portrait to distinguish it from releases. The original TV layout ran beyond the bottom edge. The revised artwork and section gaps leave the artist row visible. The prototype simulates selection and Back. Native focus, VoiceOver order, Dynamic Type, keyboard traversal, resizing, reduced motion and a first uncoached task remain open. No new CarPlay surface is proposed.

The [service review](https://github.com/SebastianKater-Wegscheider/Kater/issues/187#issuecomment-8229613766) separates playback credentials, optional catalogue access and requests. Verify provider permissions, scope, session expiry, data flows and behaviour on a fresh profile before live integration under [#202](https://github.com/SebastianKater-Wegscheider/Kater/issues/202). No catalogue connection ships with this study.
