# Opening a first connection on Apple TV

## Task and baseline

From Welcome, choose one of six sources with the remote. Identify the selected source, reach its final control, reverse direction, then go back to that same row. On an invalid entry, read the explanation, correct the entry or leave without saving. The action in focus must be wholly visible. No welcome text should compete with the form. A longer form may scroll.

On a fresh 1080p tvOS 27.3 simulator, Back **was** reachable in both languages for all six sources. Moving up from it reached another control and Menu returned to the original row. Five narrow sheets left the welcome text behind them and cut into the focused row at the lower edge. The opaque Audiobookshelf form was the useful reference. This affects the tvOS welcome route only. Source management, playback, iPhone, iPad, Mac and CarPlay use separate presentations.

## Review before implementation

After reviewing the product principles, walkthrough index and builds 20–39, I walked the editable local `Apple TV First Forms.figcraft` in FigCraft Present. The study has 74 frames. All 310 links reached the intended frame, including changing the selected source, finding the final action, the Jellyfin credentials step, waiting, errors, retry, cancellation and return. The study uses original controls and fictional data. A converted Apple library was unavailable.

| Start at Welcome | German | English |
| --- | --- | --- |
| Jellyfin | 00 | 37 |
| Emby | 07 | 44 |
| Plex | 13 | 50 |
| Audiobookshelf | 19 | 56 |
| M3U | 25 | 62 |
| Xtream Codes | 31 | 68 |

Use the same opaque presentation as Audiobookshelf. Keep a centred native form, its heading, existing actions and native focus movement. Keep the welcome selection underneath for dismissal. Preserve the existing confirmation and credential handling. Do not start a provider pairing or use a personal server during verification.

## Simulator comparison

| Before | Present | Native after |
| --- | --- | --- |
| ![Welcome shows through the bottom of the German sheet](native/first-forms-before.jpg) | ![Xtream Back](previews/first-forms-xtream.jpg) | ![Focused Back inside the screen](native/first-forms-xtream.jpg) |
| Emby, Back | ![Emby last control](previews/first-forms-emby.jpg) | ![Last row after scrolling](native/first-forms-emby.jpg) |
| Incomplete Jellyfin address | ![Error and recovery](previews/first-forms-invalid.jpg) | ![Invalid address and focused Continue](native/first-forms-invalid.jpg) |

The first full-screen pass removed the background text, but the default title was dim. A white title with the heading trait now stays above the native form. The longer forms still scroll. On Jellyfin the native error stays next to the affected field, above Continue. The system controls the focus highlight and scrolling.

On fresh Apple TV 4K simulators at 1080p with tvOS 27.3, `testFirstConnectionFocus` covered all six sources in English on German and German on English. It checked the heading above the initial focus, moved down to the last row, then up to the first field. Menu in German and Select on Back in English restored [the same choice](native/first-forms-back.jpg). Both languages also exercised two attempts with an incomplete address, a visible error and dismissal without a connection. `testFirstConnectionChoices` passed again, including Privacy and reverse focus. The simulator build passed string extraction and the catalogue check.

These are simulated remote interactions and accessibility element observations. No physical remote, viewing distance, spoken VoiceOver, live provider authentication or independent viewer observations are claimed. Appearance and content-size overrides are unavailable on this simulator.
