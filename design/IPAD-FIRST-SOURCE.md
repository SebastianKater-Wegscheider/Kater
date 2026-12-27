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

Open pending simulator comparison. Spoken VoiceOver, a physical keyboard, hardware and an unaided viewer walkthrough are separate checks. No viewer wrong turn has been observed in this review.
