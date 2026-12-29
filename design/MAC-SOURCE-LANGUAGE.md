# Keep the selected language in the Mac source sheet

[Issue #87](https://github.com/SebastianKater-Wegscheider/Kater/issues/87) covers the Mac sheet opened from Live TV. The viewer wants to connect a fictional Xtream account without having to switch languages between the welcome screen and the form.

## Walkthrough before implementation

Start at DE 1 or EN 1 in the local editable file `design/Mac source language.figcraft`. The two six-frame flows use text and simple shapes. No Apple kit assets or account data are embedded.

In FigCraft Present, followed 1 → 2 → 3 → 4 → 3 → 5 → 3 → 4 → 6 → 3 → 1 → 2 → 1 for both languages. From Live TV choose Xtream Codes, connect and cancel. Check that the form keeps its entries. Select the fictional server field to model an unavailable server. Correct the field, retry and select the loading message to simulate completion. Return from Home to Sources and back to the welcome screen. Also return directly from the menu. These simulated outcomes are prototype links only. The native app uses the provider response.

![Two parallel source flows in German and English](previews/mac-source-language.png)

## Native comparison

On the original Mac welcome screen the German Live TV menu opened an English form on a system set to English. The server label, connection warning, storage switch, Back and Connect all switched language. This also affected the separate loading work in #77. Preserve the existing form, focus order, keyboard behaviour, cancellation and credential handling. Pass the selected interface locale to the Mac sheet. User-entered text, media language and provider names must stay independent. The existing controls and navigation on iPhone, iPad and Apple TV are unchanged. CarPlay has no account form.

## Native checks

The original sheet inherited the system language in both directions. In an isolated Mac debug build with the fix, the root and sheet agreed for German with an English system language and for English with a German system language. The native form exposed the expected connection action and Back in each language, matching frame 3. The server and account values stayed independent of the app language.

An additional Mac run combined this change with the pending progress work in #77. With German selected, the form showed two channels during guide loading. Cancel returned to the form with the fictional account intact (4 → 3). A simulated unavailable source showed a German recovery message. Retry reached Home and the provider appeared online (5 → 3 → 4 → 6). Manage Sources opened in German and Escape returned to Home. Tab reached the password field from the username field. The English form exposed Connect, Back and the storage switch. These observations come from native accessibility elements and a local fixture. No live provider or personal account was used.

The Mac debug build with string extraction passed the catalogue check. The Swift suites passed with fixture-dependent skips.

## Native comparison in a disposable Mac VM

Started the actual welcome view with an empty restored library. Selected the Live TV menu and Xtream Codes, returned with Back and reopened it. A private debug harness prefilled the fictional fields. The two runs used the opposite system language and the same local fixture. No permanent credentials were saved. The images crop out the address and account fields.

| Present task | German on English | English on German |
| --- | --- | --- |
| 3 · Read the warning, storage switch and action | ![Verbinden](native/mac-source-de-xtream.jpg) | ![Connect](native/mac-source-en-xtream.jpg) |
| 3 → 1 · Back to setup | ![Zurück](native/mac-source-de-back.jpg) | ![Back](native/mac-source-en-back.jpg) |
| 4 → 3 · Cancel a pending request | ![Abbrechen](native/mac-source-de-loading.jpg) | ![Cancel](native/mac-source-en-loading.jpg) |
| 5 → 3 · Unavailable, then retry | ![German recovery](native/mac-source-de-error.jpg) | ![English recovery](native/mac-source-en-error.jpg) |

Tab and Shift-Tab each traversed seven distinct responders. The test read the action names through the window’s own accessibility tree. Cancel kept the username and the form. A temporary service failure displayed the localized explanation. After restoring the fixture, Connect reached Home and the expected Xtream account. This isolates the original loading UI from the separate progress change in #77.

Spoken VoiceOver, a broader appearance and text-size matrix, reduced motion and an independent viewer walkthrough remain unobserved. These are VM observations.
