# Choosing a first connection on Apple TV

The viewer saw “Start watching on the go” and read it as an instruction to begin on a different device. That wording appears in the [earlier first launch](native/tv-welcome-before.png). The [next iteration](native/tv-welcome-43.png) asked what to watch, then offered server names. Neither question identifies the immediate choice.

After restoration finds no accounts or sign-in issues on a new installation, a viewer should be able to pick their own service, understand what they will need and reach that form directly. Back should return to the same choice. A successful connection leads into the normal app. The scope is the first launch of the tvOS app. The empty account screen after removal, iPhone, iPad, Mac and CarPlay have separate entry paths and are unchanged.

## Before implementation

- Reviewed the product principles, the original First Run study from frame 49, the build 20–39 review and the [TV focus study](TV-43.md). Used Apple’s [onboarding](https://developer.apple.com/design/human-interface-guidelines/onboarding) and [tvOS design](https://developer.apple.com/design/human-interface-guidelines/designing-for-tvos) guidance when choosing a single short setup screen and a predictable focus path.
- Start at **00 Jellyfin** in the local editable `design/Apple TV setup.figcraft`. The [library](previews/tv-first-run.png) and [live TV](previews/tv-first-run-live.png) previews use the app mark and original focus drawings. No tvOS kit was available in the local FigCraft libraries. The working file stays local.
- In Present, press Up or Down to move through 00–05. Select the highlighted service with Return. The five connection forms and privacy are in 06–11. The forms and subsequent results are simplified simulations of the existing destinations. The links do not contact providers.
- Choose a field to simulate completing it. Try Continue with no address, cancel pairing in 36 or 37, and press N from 14 for the empty Plex server list. In 18–22, cancel, press F to fail and retry, or press Return for success. Escape represents Back. R on 30–34 resets the study. Open privacy and licensing in 11 and 35 and return.
- The check verified 36 reachable frames, 146 destinations and 95 Present steps. Revised the Plex hint to explain signing in with a code. The actual request for a code belongs to the Plex form.
- Keep the mark, heading and short instruction on the left. On the right, show library and TV choices together. M3U and Xtream each open in one selection without a submenu. Privacy follows the five choices. Reuse the app’s TVRowStyle for the native buttons so the title, hint and chevron all respond to focus, increased contrast and reduced motion. Keep provider names intact and read the connection hint with the name.

## Shorter privacy label

Before changing the button, shortened the secondary action in 00–05 to [Privacy](previews/tv-first-run-privacy.png) (“Datenschutz”). Repeated the Present check, including 05 → 11 → 35 and the return to 05. The privacy notice and licences need to remain reachable without a connection. Reading them is optional. The title of the privacy page and the entry in Settings retain the longer name. [App Review Guideline 5.1.1](https://developer.apple.com/app-store/review/guidelines/#privacy) calls for easy access in the app. The separate [tvOS metadata requirement](https://developer.apple.com/help/app-store-connect/manage-app-information/manage-app-privacy/) concerns the policy text in App Store Connect.

## Acceptance

- Read the screen at TV distance in English and German. No instruction to start elsewhere. Both groups and privacy fit at the standard size. Allow wrapping and scrolling when needed.
- Start on Jellyfin. Reach all five forms with vertical remote movement. Cancel and confirm that focus returns to the selected service. Move up from Privacy to the first option. Opening a form alone must never start a sign-in or save an account.
- Check empty input, failure and retry without real credentials. Verify the privacy and licence return path.

## Native checks

The [German baseline](native/tv-first-run-before.png) is from the working tree immediately before the change, on an empty Apple TV 4K simulator. Its central list put Live TV behind an extra menu. The new view uses a fixed reading order and a single column of focusable items. The system’s privacy glyph remains alongside the label.

- The new `testFirstConnectionChoices` selected Jellyfin, Emby, Plex, M3U and Xtream Codes. It found the expected server field, pairing alternative, code request, playlist field and password field. The system Back action returned focus to each corresponding button. The test continued to Privacy and moved up through the five rows in reverse order.
- `testQuickConnect` checked initial focus on Jellyfin and confirmed that Continue stays unavailable until a server address is entered. `testOfflineCredits` opened privacy, selected the app licence, scrolled the text and returned to the privacy button. Both passed.
- At TV size, the initial hint text appeared larger than the names. The second pass uses headline weight for service names, body text for hints and a narrower introduction to keep the instruction balanced. The fallback layout places a long hint underneath its name.
- The tvOS Debug build for the simulator and companion extension passed with the native AVPlayer configuration. After fixing focus in the connection forms, repeated all four setup tests on a copy of the current sources without the temporary playlist fixture. All four passed. The localization check with `SWIFT_EMIT_LOC_STRINGS=YES` passed for 969 entries, 125 dynamic keys and 687 tvOS compiler keys.
- After the label change, repeated the five form checks and explicitly asserted the German privacy label. The test opened Privacy without an account and confirmed the button regained focus after Back. In English, verified the shorter title visually. The standard welcome smoke test also passed. Its first attachment caught the launch mark, so the comparisons below use captures from the focused UI test and a separate English simulator launch.

| State | FigCraft | Apple TV simulator |
| --- | --- | --- |
| First focus | [00 Jellyfin](previews/tv-first-run.png) | [German app, English system language override](native/tv-first-run.png) and [English app, German override](native/tv-first-run-en.png) |
| TV playlist | [03 Playlist](previews/tv-first-run-live.png) | [M3U selected](native/tv-first-run-live.png) |
| Privacy | [05 Privacy](previews/tv-first-run-privacy.png) | [Privacy selected](native/tv-first-run-privacy.png) |

## Connection form focus follow-up

Native captures showed a separate contrast defect after opening Emby, Plex or a playlist. The remote could activate a white button with a white label. In the editable study, checked 07, 08, 27 and 39 with storage turned off. Restricted the light fill to the focused control and repeated Present before revising the app.

Letting tvOS choose the sheet appearance still produced white text. Reused the focus treatment from the licence links on the native form actions. The selected row now uses black text. Other controls use the system primary colour. The modifier only changes rendering on tvOS. The native controls still handle movement, activation and the storage setting.

In the simulator, Emby Connect came before the address field and the Plex storage switch came before the code request. Matched this order and the code button wording in FigCraft. Successful connections lead to Home. Repeated the Present check with 37 reachable frames, 151 valid links and 97 steps.

| Action | Before | FigCraft | Apple TV simulator |
| --- | --- | --- | --- |
| Emby Connect | [White label](native/tv-first-run-emby-before.png) | [07](previews/tv-first-run-emby.png) | [Focused](native/tv-first-run-emby.png) |
| Remember on this device | [White label](native/tv-first-run-plex-before.png) | [08 on](previews/tv-first-run-plex.png) and [39 off](previews/tv-first-run-plex-off.png) | [On](native/tv-first-run-plex.png) and [off](native/tv-first-run-plex-off.png) |
| Retry playlist | [White label](native/tv-first-run-retry-before.png) | [27](previews/tv-first-run-retry.png) | [Focused after failure](native/tv-first-run-retry.png) |

For `testPlaylistRecovery`, an isolated simulator build prefilled a loopback URL and turned off storage. The first request returned an invalid playlist. Selecting Connect again returned the fictional channel Alpine. The test checked that setup closed and the channel appeared. The temporary server, URL and test injection are absent from the app and its regular tests.

## Handoff after a TV-only connection

The [first successful connection](native/tv-first-run-connected-before.png) exposed a problem on Home. After closing the sidebar, the system Home button covered the first station mark and part of its name. The screen extended the scroll view under the sidebar button even when there was no film artwork. Keep the film background edge to edge and use the native safe area for the first station. With no guide or logo, the initials and full name must remain visible above Watch live. Moving down to the first channel and up again should restore focus without hiding the name.

Updated [33 Home](previews/tv-first-run-connected.png) and 34 in the editable study. The first export clipped the German action. Widened it and added 40–41 to try Down and Up. The revised Present walkthrough checked 39 reachable frames, 159 links and 101 steps before changing the layout.

After the spacing change, repeated the invalid playlist and retry in English. The simulator showed [the full channel name below Home](native/tv-first-run-connected.png). Down moved focus to [the first channel](native/tv-first-run-channel.png), and Up returned it to Watch live. The name stayed clear of the Home button in all three captures. The drill ended before playback. The full-screen film layout retains its original margins.

## Remaining checks

The review remains open for VoiceOver reading order, Reduce Motion, increased contrast, larger type, a physical remote, viewing from a sofa and a first attempt without coaching. This tvOS simulator reported unsupported for the `simctl ui` appearance, contrast and text size commands. Setup uses the existing dark appearance. No personal accounts, live credentials or hardware were used.
