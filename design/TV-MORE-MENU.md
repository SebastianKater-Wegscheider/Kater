# Find More in the Apple TV player

A viewer wants to find playback settings by name, open the menu to check the available actions and leave without changing a setting. This review covers the existing Apple TV player for episodes and Live TV. The replacement layout in [#52](https://github.com/SebastianKater-Wegscheider/Kater/pull/52) has a different button for episodes. iPhone, iPad, Mac and CarPlay use separate input and focus paths.

## Initial check

On the unmodified app at `d74522c`, Kater displayed the ellipsis on both a German episode and an English live channel. XCTest found the button by its identifier. The native inner control held focus. Both its label and the button label were empty. The finding repeated the missing description reported in the [track focus investigation](https://github.com/SebastianKater-Wegscheider/Kater/issues/108). The baseline Xcode run captured these states before the controls faded. It did not establish spoken output.

| German episode | English channel |
| --- | --- |
| ![North Lake, More in focus](native/tv-more-before-de.jpg) | ![Field One, More in focus](native/tv-more-before-en.jpg) |

## FigCraft review before implementation

Start the local editable `design/TV More Menu.figcraft` in Present. Each language has a North Lake flow starting on Episodes and a Live TV flow starting on Channels. In frame 0 go right to the ellipsis in frame 1. Its name must be **More** or **Mehr**, without another spoken stop on the icon. Select opens the existing native menu. Move between the first two items in frames 2 and 3. Back from either row should return to More. Left returns to the previous control. The paused time or selected station must stay unchanged.

| DE North Lake 1 | EN Live TV 1 |
| --- | --- |
| ![Mehr with the episode paused](previews/tv-more-de.png) | ![More during a live programme](previews/tv-more-en.png) |

These original studies use fictional content. The local Apple kits target other platforms. FigCraft 0.18.1 Present passed 72 transitions across 16 frames using hotspots and keyboard equivalents. The study names the launcher and models the first two rows and return path. tvOS owns the menu contents, placement, focus effect and scrolling. Keep the existing visual layout, give the native menu an explicit localized name and verify the actual accessibility hierarchy separately. No new loading, network, destructive or error states are involved.

## Simulator comparison

| tvOS 27.3 | Select | Back |
| --- | --- | --- |
| German episode, English system language | ![Menu over the paused episode](native/tv-more-menu-de.jpg) | ![Mehr with 18:57 unchanged](native/tv-more-return-de.jpg) |
| English live channel, German system language | ![Options on Field One](native/tv-more-menu-en.jpg) | ![More with the same channel paused](native/tv-more-return-en.jpg) |

The native menu kept its ellipsis and its single focus position. Its button now reports **Mehr** and **More** respectively. The inner view still holds remote focus and has no separate label. Select opened the correct options, Down and Up moved within the menu and Back returned to its launcher. The episode remained paused at 18:57. Field One kept the same frame and channel. The native audit no longer reported a missing description. The trait and clipping checks were clear. The episode progress indicator raised a separate hit region warning.

The captures use the standard simulator settings and generated content. Spoken VoiceOver order, a physical remote, alternate accessibility settings and viewing distance remain open. No viewer observation is inferred from the automated tests.
