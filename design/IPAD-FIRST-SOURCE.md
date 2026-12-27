# Choosing a first source on iPad

A viewer starting with an empty profile wants to connect a library or watch a channel. They might want to change the interface language first. Choose a type of source, open the relevant form and either connect or go back without saving. A connected profile must continue to bypass setup.

## Starting point

On an iPad Pro 11-inch simulator running 27.3 at `dcf10b4`, the [previous screen](native/ipad-welcome-before.jpg) left a large gap between the introductory copy and the choices. It gave Jellyfin the only prominent button. The single-profile case offered no Settings entry. This was the same in both languages.

## FigCraft review

The editable local file is `design/iPad First Source.figcraft`. The first study used the iPhone composition. Its small mark and floating row group left the wider canvas mostly unused. The second study gives the artwork a dedicated area and keeps the prompt, source choices and privacy link together. On a wide, short window the artwork sits beside the controls. At narrower widths it moves above them. The name sits over clear sky. The mark keeps its play cutout. The revised narrow study raised the white wordmark to improve contrast.

| Start | Task | Expected return |
| --- | --- | --- |
| [I00 · Portrait](previews/ipad-welcome-00.png) | Open Settings, then Language or Profiles (I21–23). Check Privacy (I24) and Files (I20). | Back from a preference restores Sources. Done returns to the choices. |
| I01 · Media Server | Choose Jellyfin, enter an incomplete address, correct it and try a connection (I03–07). Inspect Emby and Plex (I08–09). Check the empty and populated Audiobookshelf responses (I10–13). | Cancel checking or go back without saving. A successful connection leads into the library. |
| I02 · Live TV | Try the M3U and Xtream forms (I14–17, I28–29), an unavailable lineup and a retry. | Cancel to the form or return to setup. After success, open Live TV from Home (I18–19). |
| [I25 · Landscape](previews/ipad-welcome-25.png), I26 · Narrow, [I27 · German dark](previews/ipad-welcome-27.png) | Compare the first choice, reading order and reachability of the last row. | The layout studies lead into the same illustrative task paths. Check the real size and language changes in Simulator. |

Before implementation, FigCraft Present followed all 81 hotspots across the 30 frames. The review included both menu dismissals, correction, cancellation during a check and recovery after a failed connection. The provider sheets are storyboards for an existing flow. Their sample responses, retry choices and restart links simulate outcomes. The app uses system menus, buttons, sheets and form validation. The grouped labels give each source a primary name, short description and one full-width touch target. The landscape is decorative and has no focus stops. Scrolling must preserve access at large text sizes. Keep Settings available independently of the number of profiles.

The original vector landscape for this review depicts a fictional lake. It uses no external imagery, fonts or third-party marks. The Kater silhouette comes from the project's [mark](../Config/Brand.xcassets/KaterMark.imageset/Kater.svg). The [visual identity guidelines](../docs/BRANDING.md) apply. No Apple UI kit was present in the checkout. The diagrams use editable shapes, labels and the original landscape.

The shared mobile controls need a phone regression check. Mac and Apple TV have separate setup views for keyboard and remote navigation. The compact legacy target has its own root. CarPlay has no source setup.

## Native review

On Xcode 27.3, the iPad Pro 11-inch (M4) simulator ran the German app with English as the launch language. At `4bbee1b`, `testFirstSource` passed in 134 seconds. Both orientations retained the same three choices and the gear. Language was reachable before sign-in. The four media forms and both Live TV forms opened and returned, including after an invalid server address. The address never reached password entry. Files and Privacy both dismissed to the chooser. No pairing or sign-in was attempted. The mobile build with string extraction passed for 875 compiler keys and 136 dynamic keys.

| Study | Native capture | Decision |
| --- | --- | --- |
| [Portrait](previews/ipad-welcome-00.png) | [German portrait](native/ipad-first-portrait.jpg) | The title and three rows fit at the standard size. Keep the system toolbar material. |
| [Landscape](previews/ipad-welcome-25.png) | [German landscape](native/ipad-first-landscape.jpg) | Keep the image and interaction areas separate. The system crops the vector to the available height. |
| I01 and I04 | [Media menu](native/ipad-first-menu.jpg) and [validation](native/ipad-first-error.jpg) | The menu anchors on the selected row. The real form keeps the invalid input editable. |
| [Privacy](previews/ipad-welcome-24.png) | [First comparison](native/ipad-first-privacy-before.jpg) | The subdued opener style affected the presented sheet. Revise before completing this review. |

### Privacy revision

The first native pass exposed [#142](https://github.com/SebastianKater-Wegscheider/Kater/issues/142). In the unscaled simulator PNG, the most prominent dark text pixels in the paragraph and link samples were both `#8A8A8E` against white, about 3.44 to 1. Done used `#8B8B90` on `#F7F7FC`, about 3.18 to 1. These samples describe this rendering only. The adjacent Files sheet kept a dark Done button and distinct blue links.

The revised FigCraft study keeps the system action colour for Privacy. Its sheet shows primary body text and distinct policy and support links. Present opened I24 and returned from each of I00, I25, I26 and I27 before changing the iPad opener. Only the first sheet is covered. No external link was followed. The phone’s inherited styling is tracked independently.

### Contrast of the source choices

The original German iPad capture at the default text size used `#8A8A8E` for all three provider descriptions on white (3.44 to 1) and `#C5C5C7` for the first menu indicator (1.72 to 1). The small type carries meaningful examples such as Plex and Xtream Codes. In the reviewed I00, I25 and I26 these labels and indicators use `#636369` on white. I27 uses `#B0B0B9` on dark grey. Present reopened each of the three choices from all four frames and returned to the chooser before this correction. Retain the prototype’s darker secondary tier on iPad. Use the system primary colour at reduced opacity for light and dark appearances, with full contrast when requested. Preserve the existing phone hierarchy.

### Revised simulator comparison

At `9d88a38`, the English iPad Pro 11-inch simulator check ran with a German language override, dark appearance, the largest accessibility text size and increased contrast. `testEnglishFirstSource` passed in 113.6 seconds with 14 captures. The [portrait](native/ipad-first-large.jpg) and [landscape](native/ipad-first-large-wide.jpg) views wrap the prompt and provider descriptions. The last row extends below the initial viewport, and scrolling exposed Files and Privacy. The native menu wrapped Audiobookshelf over two lines. All six editors remained reachable. The [revised Privacy sheet](native/ipad-first-privacy.jpg) used primary text and separate blue actions.

| Region | Light, standard size | Dark, increased contrast and largest text |
| --- | --- | --- |
| Provider examples | 7.00 to 1 after the change, up from 3.44 | 15.49 to 1 |
| First menu indicator | 7.00 to 1 after the change, up from 1.72 | 15.49 to 1 |
| Privacy sheet | Earlier measurements above. The revised sheet still needs a light appearance comparison. | Paragraph 12.06 to 1, policy link 5.60, Done 16.47 |

These estimates use solid letter and background pixels in the original PNGs. The [updated light view](native/ipad-first-light.jpg) uses `#595959` on white for all three row descriptions. The blue Privacy opener in this view measures about 3.15 to 1. Check that control independently of the sheet. No automatic contrast or spoken accessibility pass is implied.

The separate `testWelcome` connection check captured the revised German first screen but stopped at the English-only validation assertion. It inherited the simulator language. The revised test requests the English interface explicitly while keeping the German launch language. On a fresh simulator at `0a9d3ba`, the corrected check passed in 44.7 seconds. The [English chooser](native/ipad-first-english.jpg) showed all three choices and Privacy. The Jellyfin form rejected an incomplete address without revealing a password field. Back restored setup. After selecting M3U with remembering off, the [playlist-only Home screen](native/ipad-first-playlist.jpg) showed the source online. The first channel was absent on Home and present after tapping Live TV. No stream was played. This exercised I00, I03–04 and I14–19 with a synthetic loopback playlist.

Narrow iPad windows, the shared phone flow, spoken VoiceOver, hardware keyboard, physical devices and an uncoached walkthrough remain open. No viewer wrong turn was observed.
