# Opening mobile Settings before connecting

A viewer tapping Profiles & Settings wants to change a profile, playback preference or language. They should see those actions immediately and still be able to start a connection. Choosing a specific provider or managing connected sources is a different task and must retain the existing editor.

On a fresh iPhone 17 Pro simulator with a previous connection flag, [the original sheet](native/settings-sources-before.jpg) opened as Sources. Six provider rows preceded Profiles. Services & Privacy and the playback report required scrolling even at the default text size. This happened with no sources to manage.

The German [iPad simulator capture](native/settings-pad-before.jpg) shows why the order matters even on a large screen. The default sheet fits six providers but only one preference, Profiles. Reaching Playback, Language, Home & Search or Services & Privacy takes a scroll.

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

On an iPhone 17 Pro simulator with iOS 27.3 at `797a598`, `testGermanPreferences` passed in 107.7 seconds. Kater used German with an English launch language. Reviewed 11 captures. The [revised sheet](native/settings-preferences.jpg) shows all five routine destinations without scrolling, plus a separate playback report, collapsed Sources and the version. Compare [the baseline](native/settings-sources-before.jpg) and [S01](previews/settings-phone.png). The grouped system form fits both the long German labels and the native disclosure.

| Entry | Result |
| --- | --- |
| Returning profile | Playback subsections, Services & Privacy, Trakt and Language returned through their navigation bars. Expanding Sources opened the existing Jellyfin form with a password field. Back kept [Sources expanded](native/settings-return.jpg). Collapsing it exposed the version again. Done, Files and Done restored the entry action. |
| First launch | The gear opened Settings. The initial address step accepted a fictional complete address locally. Back from credentials returned to that address. Back again kept [the provider choices expanded](native/settings-first-setup.jpg). Done returned to the gear. No pairing or sign-in was submitted. |

The mobile build passed string extraction with 879 compiler keys and 136 dynamic keys. The English app, iPad and narrow windows, larger text, increased contrast, a connected source, keyboard, spoken VoiceOver, hardware and an uncoached walkthrough remain open.
