# Choosing a first source on iPad

A viewer starting with an empty profile wants to connect a library or watch a channel. They might want to change the interface language first. Choose a type of source, open the relevant form and either connect or go back without saving. A connected profile must continue to bypass setup.

## Starting point

On an iPad Pro 11-inch simulator running 27.3 at `dcf10b4`, the [previous screen](native/ipad-welcome-before.jpg) left a large gap between the introductory copy and the choices. It gave Jellyfin the only prominent button. The single-profile case offered no Settings entry. This was the same in both languages.

## FigCraft review

The editable local file is `design/iPad First Source.figcraft`. The previous draft at `ab82dfa` placed the logo near the top of an illustrated panel. The monochrome revision uses the existing [Kater mark](../Config/Brand.xcassets/KaterMark.imageset/Kater.svg) alone in white on black. Centre the mark in the entire panel, independently of the toolbar, the reading area and the text size. Preserve its transparent play cutout and expose one accessible name, Kater. Keep the chooser's symbols and buttons neutral. Only the chooser changes. Provider forms and documents retain their own system controls.

| Start | Task | Expected return |
| --- | --- | --- |
| [I00 · Portrait](previews/ipad-welcome-00.png) | Open Settings, then Language or Profiles (I21–23). Check Privacy (I24) and Files (I20). | Back from a preference restores Sources. Done returns to the choices. |
| I01 · Media Server | Choose Jellyfin, enter an incomplete address, correct it and try a connection (I03–07). Inspect Emby and Plex (I08–09). Check the empty and populated Audiobookshelf responses (I10–13). | Cancel checking or go back without saving. A successful connection leads into the library. |
| I02 · Live TV | Try the M3U and Xtream forms (I14–17, I28–29), an unavailable lineup and a retry. | Cancel to the form or return to setup. After success, open Live TV from Home (I18–19). |
| [I25 · Landscape](previews/ipad-welcome-25.png), [I26 · Narrow](previews/ipad-welcome-26.png), [I27 · German dark](previews/ipad-welcome-27.png) | Compare the first choice, reading order and reachability of the last row. | The layout studies lead into the same illustrative task paths. Check the real size and language changes in Simulator. |

Portrait puts the panel above the task. Limit its height to 38% of the window in a full-size portrait view so the choices sit closer to the mark. A wide window reserves 48% on the leading side for the mark. Keep that panel still while large text scrolls in the choices column. Portrait scrolls as a unit. The controls use native menus, regular buttons and one touch target per source row.

The study uses editable shapes, labels and the original mark. There are no placed images. The [visual identity guidelines](../docs/BRANDING.md) apply. No Apple UI kit was present in the checkout.

The iPhone and iPad share the source buttons and provider forms. Mac and Apple TV have separate setup views for keyboard and remote navigation. The compact legacy target has its own root. CarPlay has no source setup.

The Present walkthrough covered all 81 hotspots on the 30 revised frames before implementation. The review covered both menu dismissals, correction, cancellation during a check and recovery after a failed connection. The simulated connection results are storyboards. In the exported I00, I25, I26 and I27 frames, the visible mark was within one pixel of the panel centre on both axes.

## Native review

The first monochrome build passed the German setup case in 95.615 seconds. Reviewing its capture showed that tinting the presenter made links in the Privacy sheet black. Before revising the button, Present reopened I24 from I00, I25, I26 and I27 and checked Done each time. Keep the monochrome tint on the button alone. The sheet should use system link colours.

On the revised build at `ecc89b1`, the English app with a German launch language passed the same route at the largest accessibility text size with increased contrast and dark appearance in 99.091 seconds. The document kept its blue links. In [portrait](native/ipad-first-large.jpg) and [landscape](native/ipad-first-large-wide.jpg) the task uses more than one screen. Scrolling exposed Files and Privacy. The mark remained centred after rotation. The title and descriptions wrapped without ellipses.

| FigCraft | iPad Pro 11-inch simulator | Result |
| --- | --- | --- |
| [I00](previews/ipad-welcome-00.png) | [German portrait](native/ipad-first-portrait.jpg) | The three rows, Settings and Privacy fit at the standard size. |
| [I25](previews/ipad-welcome-25.png) | [German landscape](native/ipad-first-landscape.jpg) | The mark sits in the middle of the leading panel. The actions remain together on the trailing side. |
| I01, I04 | [Media Server](native/ipad-first-menu.jpg) and [invalid address](native/ipad-first-error.jpg) | The menu stays attached to the row. The viewer can correct the address or go back without saving. |

The tests check the accessible name and frame of the image in both orientations. In the 2× captures, the visible silhouette was within one point of the centre on both axes. The visible vertical midpoint was 0.65 points above centre in portrait and 0.75 points above centre in landscape. The Kater mark keeps its original vector geometry. The compiled asset catalogue includes the template mark and no decorative scene.

With the tint scoped to the opener, the German iPad Pro 11-inch (M4) check passed in 95.215 seconds on iPadOS 27.3 with English as the launch language. The [Privacy sheet](native/ipad-first-privacy.jpg) again shows blue links and primary text. All six provider forms opened and returned. Language, address validation, rotation, Files and Privacy passed. The simulator build used Xcode 27.3 with localization extraction. The catalogue check covered 1,175 entries, 136 dynamic keys and 875 compiler keys.

On the same revision, the [English chooser](native/ipad-first-english.jpg) led to [Home with a temporary playlist](native/ipad-first-playlist.jpg). In 34.870 seconds the iPad test rejected an invalid Jellyfin address, went back, connected a synthetic loopback M3U playlist with remembering off and confirmed the first station on the Live TV tab. No stream was played. On iPhone 17 Pro, the English regression of the existing phone layout and shared controls passed in 91.034 seconds.

The narrow window is a design study. Resizable iPad windows, spoken VoiceOver, hardware keyboard and uncoached use remain open. No personal libraries or physical devices were used.
