# Listening on the go

[CarPlay audio #207](https://github.com/SebastianKater-Wegscheider/Kater/issues/207) · [Shortcuts #208](https://github.com/SebastianKater-Wegscheider/Kater/issues/208) · [CarPlay build boundaries](../docs/CARPLAY.md)

Start an album or playlist without replacing a book by mistake. Resume a book in the car and return to the same recording on iPhone. The phone owns the player, queue, chapter and system controls. Connecting the car must stay silent. A protected or unresolved profile shows no library information.

## Starting point and design review

The iPhone simulator baseline showed a mixed Home with a current book and a connected music library. The existing dashboard code showed live channels and continued video only. The existing shortcut could return a playing video title when explicitly allowed. There was no album, playlist or book command.

The editable local `design/Listening on the Go.figcraft` has 116 frames. Present traversed all 216 linked controls in English and German before implementation. Use the Dashboard and DashboardWide pages for the car task and iPhone and iPad for Shortcuts. The artwork and template sketches are fictional. The system owns list layout, focus, spoken prompts, navigation and Now Playing. The diagrams use explicit links to simulate returning from a service and unlocking a profile while parked.

| Start | Action and result |
| --- | --- |
| Dashboard · loading → main | Open the list without starting a stream. Choose the current book, pause and resume. Back returns to the list. Choose a song, advance and return. |
| Dashboard · limited | Keep a short selection when the car reduces capacity. Live commentary must remain reachable without video. |
| Dashboard · offline or retry | Keep a downloaded recording available. Retry a failed selection without creating a second player. Back keeps the prior list. |
| Dashboard · locked or empty | Never expose titles from another profile. Show the finite empty state and recover when setup is complete. |
| iPhone or iPad · actions → album → choose | Ask for a title, distinguish two recordings and start the chosen edition. Cancel preserves the queue. Try a playlist with the same name and a book separately. |
| iPhone or iPad · missing, offline, changed or locked | Keep the prior queue when an item cannot be identified, the profile changes or a connection disappears. Retry from the action list. |

[Compact dashboard](previews/carplay-listening.png) · [Book controls](previews/carplay-book.png) · [Edition choice](previews/shortcut-edition.png)

### Downloaded music

The original offline task offered a saved book and a retry. The local `design/Listening Offline.figcraft` extends the same review with [a downloaded playlist on the dashboard](previews/carplay-offline.png) and [the offline shortcut](previews/shortcut-offline.png). Present traversed 232 links across 124 English and German frames before implementation.

Start at Dashboard · offline or iPhone · local. Choose Night Drive, check the song and go back. A complete copy should still play when the server is unreachable. A partial set, an expired copy or a removed source must never replace a listening session. A dashboard selection always rechecks the exact stored revision. A voice search only consults local copies after a transport failure, never an access denial.

The iPhone simulator check saved a fictional playlist of silent recordings. With the fixture unavailable, the dashboard handler and playlist intent used the same local files in order, including a repeated song. An explicit access denial preserved the active queue. A retained dashboard row did nothing after removing its download, even with the service back online.

## Platform choices

Use native [CarPlay Now Playing](https://developer.apple.com/documentation/carplay/cpnowplayingtemplate) with the same system commands as iPhone. Keep authentication, catalogue discovery, requests, keyboard entry and administration off the dashboard. Retain the current development-only scene and the distribution exclusion. Vehicle support, entitlement approval, locked-phone launch, audible output, steering-wheel controls and real route changes remain unverified.

Use [AudioPlaybackIntent](https://developer.apple.com/documentation/appintents/audioplaybackintent) on the current iPhone and iPad app for three explicit actions. [INPlayMediaIntent](https://developer.apple.com/documentation/intents/inplaymediaintent) can donate individual titles to suggestions. Keep this integration to generic actions and avoid donating private library contents. [Guideline 2.5.11](https://developer.apple.com/app-store/review/guidelines/#software-requirements) informs the scope. A command only resolves the requested media type from the active profile. It cannot broaden into a catalogue request. Voice invocation on hardware has not been verified.

The compact iOS 15 development app lacks the modern music coordinator. Mac retains its existing current-title action because the mobile player lifetime belongs to the iOS app session. Apple TV keeps remote playback and has no new voice interface. Only the iPhone hosts the dashboard.

## Simulator checks

Run `python3 scripts/check-mobile-audio.py` from the checkout with Xcode selected. Use `--type` for an installed iPad simulator device type and `--runtime` for a different installed iOS runtime. The check creates and deletes its own simulator. Two loopback fixtures serve fictional media, including silent audio. Scripted actions use the installed app, native list handlers and intent execution methods.

On iPhone 17e and iPad Pro 11-inch simulators, selecting a playlist started one queue, preserved repeated tracks, updated Now Playing and resumed after reconnecting. The album and playlist with the same name played different tracks. A live edition remained distinct. Two albums with identical names exposed two different choices. Unavailable media and a removed account preserved or cleared playback as expected. A downloaded book resumed at the saved position while its source was offline. Seeking crossed a chapter boundary, then pause and resume preserved position. A protected profile exposed no titles.

The build generated the three Shortcuts actions and localized invocation phrases in English and German. The check exercises code invoked by system controls. It does not simulate speech recognition, a vehicle display, dashboard focus or calls interrupting a real route. The existing [live commentary simulator task](../docs/SIMULATORS.md#background-playback-and-carplay) remains independent. No signed CarPlay or Siri support claim follows from these checks.
