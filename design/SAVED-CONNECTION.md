# Editing a saved Live TV connection

A viewer wants to correct Summit, an existing Xtream Codes connection. They open Sources from Live TV, choose Summit and tap **Edit Connection**. They expect a form prefilled with the selected address, name and username. The password stays blank. They can save changes or back out. **Add Connection** starts a separate blank form with **Connect**, independent of any earlier selection.

## Starting point

On the iPhone 17 Pro simulator, Edit Connection reopened the picker after a fictional Xtream guide finished loading. Add Connection then displayed the original address and username above Save Changes. The test stopped before saving anything. A second run reproduced [the routing error](https://github.com/SebastianKater-Wegscheider/Kater/issues/97) on main at `51f7343`, independently of the [Xtream loading preview](https://github.com/SebastianKater-Wegscheider/Kater/pull/77). Both observations were scripted. Captures showing a connection address stay local.

## Design review before any interface change

Open the editable local `design/Saved connection.figcraft`. Start at **00 Live TV** on iPhone, iPad, Mac or TV. The review used original schematic controls and fictional accounts. The local Apple kit copies were unavailable. Some settings unrelated to this task are illustrated without links. The [iPhone editor](saved-connection/edit.png) shows the retained identity and distinct save action.

- **00 → 01 → 02 → 03 → 04** follows Sources, Xtream Codes, Summit and Edit Connection. Use a single native form for the chosen connection. The password stays blank. The optional guide address stays concealed. The name and storage choice belong to Summit.
- **04 → 02 → 09** leaves editing without a write and opens a [separate blank form](saved-connection/add.png). On Apple TV the existing Done action exits the sheet. Reopen Sources to add a connection. Confirm the remote returns to an available action.
- **04 → 05 → 06 → 14** simulates password entry, saving and returning to Live TV. The status text advances the simulated request. Cancel goes back to the populated form. The title simulates an unavailable service at 07. The area below Cancel simulates an empty response at 08. Retry returns to 06. Neither failure should replace a saved connection.
- **09 → 10 → 11 → 13** enters a second connection and shows both providers’ fictional stations. Cancel returns to 10 and a simulated failure at 12 offers another attempt. The last station in either result resets the fixture for the next walkthrough.

FigCraft Present passed 30 transitions each on iPhone, iPad and Mac and 34 on TV. All 60 frames were reached. The TV outline is a focus study. The prototype cannot verify real remote or keyboard input.

This review uses the existing controls, copy, service requests and Back behaviour. No new deletion or destructive action is proposed. CarPlay has no provider editor. The first wrong turn in the automated task is the return to Connections after tapping Edit Connection. There was no uncoached participant.

## Native comparison

The [synthetic lineup check](../docs/SIMULATORS.md#settings-and-synthetic-live-tv) uses an M3U playlist to exercise the same route without needing an account or a network. The original code failed at **04**. The accessibility hierarchy still listed the saved connection and Add Connection instead of the form. Excluding an active edit from the picker condition restored the direct path. The app keeps its existing SwiftUI controls and translations.

| Frame | iPhone 17 Pro, English | iPad Pro 11-inch, German |
| --- | --- | --- |
| [04 Edit Connection](saved-connection/edit.png) | The playlist address is concealed. Save Changes is enabled and Remember on this device is off for the temporary playlist. | Änderungen sichern is enabled for the selected playlist. The session-only choice is preserved. |
| [09 New connection](saved-connection/add.png) | Back returns to the picker. Add Connection opens a fresh form with Connect disabled and the default storage choice. | Zurück returns to the picker. Verbindung hinzufügen opens an empty sheet over the guide. The German name, playlist, XMLTV and storage labels fit and Verbinden is disabled. |

Both runs used Xcode simulators on 27.3 with opposite system launch languages. M3U uses a secure playlist address in place of the prototype's separate server and credentials. Both runs left the fixture intact after returning from the new form. The runner captures both forms locally.

On the iPhone SE (3rd generation) simulator, the first attempt at the largest accessibility text size found M3U outside the initial viewport. Repeating the task with the form scrolled passed in dark appearance with increased contrast. The design keeps the native scrolling form.

On the Apple TV 4K (3rd generation) simulator at 1080p, the remote moved from Settings to the saved M3U playlist, then Edit Connection and Save Changes. Done returned focus to M3U. Reopening the picker and choosing Add Connection produced a disabled Connect button. Done returned focus to the same source again. The test follows focus on the containing Form row. Both runs used English on 27.3.

The mobile and TV test builds used `SWIFT_EMIT_LOC_STRINGS=YES`. The localization check covered 911 compiler keys and 136 dynamic keys.

## Open checks

The [separate settings retention issue](https://github.com/SebastianKater-Wegscheider/Kater/issues/107) concerns what happens after saving. A local Swift check confirmed that a password edit for the same provider could discard group pins and station timing. The picker correction alone does not resolve that issue.

Recheck failure, retry, saving and adding a second Xtream connection. Mac interaction, spoken order, keyboard focus, reduced motion, hardware and uncoached participant checks remain open.

## TV return on the integrated branch

Before changing presentation I repeated all 34 transitions and 15 TV frames in the editable study. Start with **TV 00**. Follow the saved account to **04** and return with Done. From **02** open **09**. Even without filling the fields, Done must be reachable and must return to the same source. The TV study gives the form the full height of the screen and keeps Done below the primary action.

The 27.3 TV simulator opened the existing form and restored focus after editing. On the second visit it opened the blank M3U form correctly, but Down stopped at Remember on this device. The sheet exposed Done to accessibility below the disabled Connect button and the explanatory paragraph. Even with time for each focus change, six presses left the remote on the switch. Use the existing full-screen presentation for direct TV playlist and Xtream forms so the available return action stays in the focus path. Preserve the active edit, input fields and disabled Connect state. Keep the general provider picker and other saved services on their existing paths.

The full-height form restored the path to Done for both English M3U and German Xtream Codes. However, the system title was much dimmer than the heading in TV 09. The [first source comparison](TV-FIRST-FORMS.md) records the same discrepancy and the white heading with the header trait. Reuse that existing title and form width for direct Live TV presentation.

The [short sheet](native/saved-form-focus.png) and the [first full-height pass](native/saved-form-dim.png) show the two problems. In the repeated [English M3U](native/saved-form-m3u.png) and [German Xtream](native/saved-form-xtream.png) runs the heading cleared the focused control. Down reached Done on the blank form and Select returned to the original source. The German run used a preloaded fictional Xtream account. The regular regression test uses M3U.

On iPhone and iPad the separate Xtream fixture covered failure, retry, saving and adding a second account. Reopening the original account preserved its identity and settings. The retention fix merged in [#109](https://github.com/SebastianKater-Wegscheider/Kater/pull/109). In a disconnected Mac VM the playlist picker returned to the same saved connection after both Edit and Add in German and English. These checks supersede the corresponding open items above. Keyboard and spoken order, reduced motion, hardware and uncoached use remain unobserved.
