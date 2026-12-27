# Opening mobile Settings before connecting

A viewer tapping Profiles & Settings wants to change a profile, playback preference or language. They should see those actions immediately and still be able to start a connection. Choosing a specific provider or managing connected sources is a different task and must retain the existing editor.

On a fresh iPhone 17 Pro simulator with a previous connection flag, [the original sheet](native/settings-sources-before.jpg) opened as Sources. Six provider rows preceded Profiles. Services & Privacy and the playback report required scrolling even at the default text size. This happened with no sources to manage.

## FigCraft review

The editable study is `design/Settings Entry.figcraft`. It covers a standard English phone and a German iPad in dark appearance. It uses editable shapes and text. No Apple UI kit was present in the checkout. The starting frames stand in for either mobile entry point before a connection. They lead to the same Settings sheet.

| Starting frames | Task | Return |
| --- | --- | --- |
| S00, S20 | Open [Settings on iPhone](previews/settings-phone.png) or [Settings on iPad](previews/settings-pad.png). Choose Profiles, Playback, Language, Home & Search or Services & Privacy. | Back returns to the preferences. Done closes Settings. |
| S01, S21 | Open the playback report and dismiss it without copying. | Done restores Settings. Keep the report apart from routine changes. |
| [S02](previews/settings-providers.png), S22 | Expand Sources, check the six choices and close it again. Choose a server, correct an incomplete address, cancel pairing or retry a connection. | Back from the first provider step restores the expanded list. The separate first-run address step retains its own Back behaviour. |
| S16, S36 | Check a playlist, cancel or simulate a successful connection. | Cancellation keeps the editor. Success restores the library and its connected navigation. |

FigCraft Present followed 98 links across 40 frames before implementation. The first wide study left the build number outside the sheet when Sources expanded. The revised sheet allows room for it. In the app, use the standard scrolling Form and DisclosureGroup so all rows can grow with text size. The version and conditional iCloud entry remain available. Provider forms are task sketches. Simulated responses and retry links illustrate outcomes only.

The disclosure keeps provider choices visible on request without introducing another destination. Keep the established Sources order for a connected viewer, a direct provider action and recovery from an existing connection problem. The Mac, Apple TV and legacy interfaces have their own entry points. CarPlay has no settings editor.

## Native comparison

Open pending tests on the revised app, including direct provider access and cancellation, source management after connecting, both languages, narrow and wide layouts, text size, contrast, keyboard and accessibility. No unaided viewer, spoken VoiceOver or physical-device observations are available.
