# Enter an existing Xtream password

The viewer has a username and password from an existing provider. In Live TV setup they choose Xtream Codes, fill in their details and connect. They may also correct a saved connection from Sources. The password and optional guide address should stay concealed. Both flows should preserve the viewer's choice of whether to remember the connection.

## Starting point

On an iPhone 17 Pro simulator with iOS 27.3, a system prompt offered to generate a new strong password upon entering the Password field. A scripted run had to dismiss it before entering the fictional provider's password. In another run the prompt remained after the first tap. This matches the earlier [setup observation](https://github.com/SebastianKater-Wegscheider/Kater/issues/73#issuecomment-8001759516). It was the first wrong turn in the scripted task. There was no uncoached participant.

## FigCraft review

Use the local editable `design/Saved connection.figcraft`. The prototype uses original schematic forms and fictional providers. Local Apple library copies were unavailable. The SVG previews follow the original FigCraft rectangle and text coordinates. They use generic sans-serif text with no embedded fonts, images or external resources.

Start at **00 Live TV** on iPhone or iPad. Follow Sources and Xtream Codes to **02 Connections**.

- Use **09 New connection → 10 Coast ready** to simulate typing an existing password. The [filled form](xtream-sign-in/filled.svg) shows one masked password followed by an optional guide address. Connect leads to **11 Checking Coast**. Cancel goes back to the filled form. A failed request at **12 Coast unavailable** allows retry. A successful response reaches **13 Two connections**.
- Choose Summit and Edit Connection. **04 Edit Connection → 05 Summit ready** simulates entering a password while retaining the selected account. Save Changes leads to **06 Checking Summit** with cancellation, offline and empty response paths. Success reaches **14 Summit saved**. Back from the form returns to Connections.

Present passed 30 transitions across 15 frames on each platform. The forms model the result of typing. They cannot reproduce a system password manager. Select the existing username, password and URL input types for the iOS Xtream form. Keep the two secure fields, current layout, labels, keyboard navigation and storage choice. There is no new authentication or destructive action. The same password field is used during first setup, which omits the optional name.

This addresses an iOS input suggestion on iPhone and iPad. Mac and TV use different input systems. The iOS 15 iPod target has a separate form with one secure field. CarPlay has no provider editor.

## Revision after comparing the first build

The simulator still exposed the system's Generate Strong Password action after entering Username with explicit username, password and guide content types. Reuse **09 → 10** with the native URL keyboard for the server and optional guide fields. Both expect addresses, and neither should count as a second password. Keep the Password field's existing-account semantics and verify typing with the keyboard open.

The second simulator run used URL keyboards. The system action still appeared. After entering only the password, both secure fields were populated and Kater reported an invalid address. A separate input step will keep the optional guide out of the sign-in form while credentials are being entered.

## Revised FigCraft walkthrough

Open the editable local `design/Xtream input.figcraft`. The two flows start at **00 Start** on iPhone and iPad. Each passed 85 transitions across all 34 frames in Present. The design uses native navigation. The “URL keyboard” annotation indicates the expected system keyboard.

- **00 → 01 → 02 → 03** enters an existing password. [03 Entered details](xtream-sign-in/start.svg) has a single secure field. Connect can use the provider's default guide. Cancel during loading returns to the same details.
- **03 → 04 → 05 → 06** opens the [optional guide](xtream-sign-in/guide.svg). Enter the address in a secure URL field. Back returns to the [sign-in form](xtream-sign-in/confirmed.svg) with a checkmark and an accessible confirmation. The URL stays concealed. Clearing the field restores the provider default. **02 → 22 → 23 → 24 → 06** checks the reverse order, entering a guide before typing the password.
- **06 → 07** connects. Cancel, offline and empty responses preserve the entered details. A missing guide still leaves the lineup available. In Present, the status completes the request, the title simulates an outage and the two areas below Cancel simulate an empty response and an unavailable guide.
- **10 → 11 → 12 → 13 → 14** opens the saved Summit connection. **15 → 16 → 17** removes its optional address without saving yet. Check a replacement with an address as well. Save Changes, cancellation and retry retain the chosen account. Back leaves editing without a write.

Only the iOS Xtream Codes guide field moves. The native Back action returns to the form. It makes no provider request. A checkmark confirms a supplied address without revealing any part of it or promising successful validation.

## Clearing a pasted address

The form treated a space left in the guide field as a supplied address. A local account check showed that spaces, a tab with a newline and a nonbreaking space each caused an invalid address error on save. Trimming these inputs produced the same provider default as an empty field. A padded valid address still worked and malformed text still failed.

The iPhone and iPad recheck in Present passed 26 transitions across 22 frames each. Use the existing empty state when only whitespace remains. **02 → 22 → 02** and **03 → 04 → 03** leave the guide unset before and after password entry. **14 → 15 → 16 → 17 → 18 → 19 → 21** removes a saved guide and saves the connection. In each case the sign-in form should show no checkmark, announce no confirmation and use the provider guide on submission. Keep the text editable while entering it.

## Native comparison

On iPhone 17 Pro with iOS 27.3, the app used English with a German system launch language. The scripted check entered a fictional username and password without a Generate Strong Password action. It then opened the optional guide and entered a secure address. The simulator offered to save the sign-in when the guide opened. The test declined this system-owned offer. Kater does not control password manager prompts.

| Task | FigCraft | iPhone simulator |
| --- | --- | --- |
| Sign in | [03 Entered details](xtream-sign-in/start.svg) | One secure field was available. Entering the existing password left the optional guide unset. |
| Supply a guide | [04 Optional guide](xtream-sign-in/guide.svg) | A native Back chevron returned from the guide form. The local HTTP fixture also showed the existing transport warning below the entry. |
| Return to the form | [06 Guide supplied](xtream-sign-in/confirmed.svg) | A blue checkmark and the accessibility value “Guide address entered” confirmed entry. The address was concealed. The Remember toggle was still on. |

The test turned Remember off and submitted the form. A disposable provider returned a network error. Retry reached a pending guide request. Cancel returned to the populated form. Another retry reached the two-station lineup using the original password. The provider required that password on every attempt. Captures showing a provider address stay local.

On an iPad Pro 11-inch simulator with iPadOS 27.3, the German form used an English system launch language. Following **02 → 22 → 23 → 24 → 06** in dark appearance, the test entered the optional address first. Back from **Programm** confirmed “Programm-Adresse eingegeben”. The subsequent sign-in form had a single secure field. Entering the password left the guide set and Verbinden enabled. The XMLTV and storage labels fit in the sheet.

Separate [iPhone](https://github.com/SebastianKater-Wegscheider/Kater/pull/110#issuecomment-8131882670) and [iPad](https://github.com/SebastianKater-Wegscheider/Kater/pull/110#issuecomment-8132353547) integration checks combined the guide change with the proposed fixes in #109 and #110. The selected account opened with an empty password, confirmed guide and Remember off. The secure guide opened and returned to the edit form. After a rejected save, correcting the password updated the selected account. Adding a second provider preserved the first.

The system can offer to save an existing password when opening the guide. It uses a sheet on iPhone and an alert on iPad. A late sheet interrupted the iPhone setup-only test. The first iPad password-first integration run stopped at the alert. The revised test waits for the guide to arrive before looking for the system's defer option. The iPad integration rerun declined the offer, completed sign-in, exercised cancellation and retry, and passed the full edit sequence. The checks never approve saving the fictional sign-in.

The revised iPhone setup check passed. After entering a single space, Back returned to a form without a checkmark or accessibility confirmation. The test entered an existing password, deferred the German system sheet and supplied a fictional guide address. The checkmark and English confirmation appeared, the username stayed in place and Connect was enabled. This check stopped before submission. The local account check above covered how blank inputs are handled on save.

The iOS build used `SWIFT_EMIT_LOC_STRINGS=YES`. Localization validation covered 880 compiler keys and 136 dynamic keys.

The local review copies are in `.local/xtream-sign-in/`. Compare `phone-guide.png` and `phone-confirmed.png` with frames 04 and 06. Compare `phone-blank.png`, `phone-default.png` and `phone-valid.png` with frames 22, 02 and 06. In `pad-confirmed.png` the German labels fit the wider dark sheet. In `phone-edit.png` the existing username and guide remain, with an empty password and Remember off. The final pickers in `phone-both.png` and `pad-both.png` show both fictional accounts.

## Checks still open

The iPad run preceded the whitespace correction. Compact widths with larger text, increased contrast, reduced motion, spoken order, keyboard focus, personal password managers, hardware and uncoached viewer observations remain open.
