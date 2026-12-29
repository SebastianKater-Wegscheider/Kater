# Reading playback and language settings on Apple TV

[Issue #146](https://github.com/SebastianKater-Wegscheider/Kater/issues/146) covers two explanations in the tvOS Settings forms. A viewer wants to understand what happens at the credits and which text changes with the metadata language. They should be able to read each explanation from the first focused row, move among controls and return to the same Settings action without changing a preference.

## Starting point

On the Apple TV 4K 1080p simulator running tvOS 27.3, the explanations looked much dimmer than the Top Shelf note in Home & Search. The [Settings checks](../docs/SIMULATORS.md) under #50 used a fictional channel list with German in Kater and English on the system, then the reverse. Both languages showed the same contrast difference.

Each sample compares the brightest and darkest pixels in a small text-only region of the original 1920 × 1080 PNG. The ratios use linearized sRGB relative luminance with 0.05 added to each luminance. They describe the captured pixels. The background varies across the screen, and these samples cannot establish accessibility compliance or legibility at viewing distance. The review copies below are 1056 × 594. Use the original PNGs for sampling.

| Explanation | Sample origin and size in pixels | English | German |
| --- | --- | --- | --- |
| Language · metadata | (100, 552), 256 × 26 | 2.88∶1 | 2.88∶1 |
| Playback · credits | (101, 923), 280 × 35 | 2.89∶1 | 2.89∶1 |
| Home & Search · Top Shelf | (100, 350), 240 × 26 | 10.44∶1 | 10.46∶1 |

## Linked walkthrough

Open the editable local file `design/TV Settings Explanations.figcraft` in Present. Start at R00 for English or R09 for German. Select an unfocused row to model movement, select its focused destination to enter it and select the form title to model remote Back. The white row is the only focus highlight. These original drawings use the app catalogue and a simplified dark field in place of the system background. No local tvOS component kit was available.

- At R01–R02 and R10–R11, read the credits explanation. Move from Autoplay to Skip Intro and back. Return to Playback in Settings.
- At R04 and R13, compare the existing Top Shelf explanation. Its reading style is the reference for both destinations.
- At R06–R08 and R15–R17, move from App language to Metadata language and Prefer original titles. Read the paragraph, reverse direction and return to Language in Settings.

| Simulator before the change | FigCraft |
| --- | --- |
| ![English credits note](native/tv-playback-note-before-en.jpg) | ![R01 · Credits explanation](previews/tv-playback-note-en.png) |
| ![German credits note](native/tv-playback-note-before-de.jpg) | ![R10 · Credits explanation](previews/tv-playback-note-de.png) |
| ![English metadata note](native/tv-language-note-before-en.jpg) | ![R06 · Metadata explanation](previews/tv-language-note-en.png) |
| ![German metadata note](native/tv-language-note-before-de.jpg) | ![R15 · Metadata explanation](previews/tv-language-note-de.png) |

## Scope

Use the existing Top Shelf callout style with 90% white for the two explanatory texts. Keep controls, disabled states, section headings and focus order unchanged. Let the native form wrap text. The first prototype left the last English word on a line by itself. The second draft kept the last English sentence together and avoided splitting a German provider identifier.

Other footers in Autoplay, Audio & Subtitles, Player & Streaming, Smart Resume and Row Order still need individual native comparison. This study leaves them unchanged. iPhone, iPad and Mac use different form styles. CarPlay has neither destination. The Settings grouping proposal in #56 and the report in #141 concern different views.

Before implementation, FigCraft Present completed a continuous walk in each language, covering all 46 links and 68 transitions across the 18 frames. Every frame was reachable and had a return path to its language’s starting frame. No preference value changes in this reading task.

## Native comparison

Ran the two Settings journeys on disposable 1080p tvOS 27.3 simulators with the opposite system language. The tests now follow the focused form cell down to Skip Intro and back to Autoplay, then down through Metadata language to Prefer original titles and up again. Back restored the original Settings row. No choice changed. The new captures show the second focus position for Playback and the last for Language.

| Explanation | English | German | English sample | German sample |
| --- | --- | --- | --- | --- |
| Credits | [Playback](native/tv-playback-note-after-en.jpg) | [Wiedergabe](native/tv-playback-note-after-de.jpg) | 13.02∶1 | 13.02∶1 |
| Metadata | [Language](native/tv-language-note-after-en.jpg) | [Sprache](native/tv-language-note-after-de.jpg) | 11.42∶1 | 11.42∶1 |
| Adjacent Top Shelf reference | Home & Search | Startseite und Suche | 10.44∶1 | 10.46∶1 |

Repeated the original sample regions on the entry captures. All four explanations fit, including the end of the German credits paragraph on the second line. Relative to the study, native line breaks differ and the focused row grows slightly. The adjacent community marker explanation and Top Shelf note remain distinct from the white focus highlight. The compiler localisation check covered 806 keys.

These are simulator observations. This runtime did not expose system text size and contrast overrides through the simulator UI command. No physical remote, spoken VoiceOver, seat-distance assessment or uncoached viewer session is represented. The changed text has no interaction or animation.
