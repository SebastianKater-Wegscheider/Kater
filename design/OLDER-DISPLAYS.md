# Mac and Apple TV on earlier systems

[Issue 91](https://github.com/SebastianKater-Wegscheider/Kater/issues/91) · [Automatic mobile interface selection](OLDER-SYSTEMS.md) · [Build guide](../docs/OLDER-MOBILE.md)

The viewer opens the same library, chooses a title or a live programme, starts it, pauses and goes back without changing any settings. Existing Mac and Apple TV views retain their navigation, focus, shortcuts and accessibility labels. The Mac listening screen and Apple TV guide in the baseline already offer familiar routes. Preserve those instead of introducing a compact desktop or TV interface.

## Before implementation

The development Mac build and the existing Apple TV fixture established the starting point. Type checking against macOS 15 and tvOS 18 identified two visual incompatibilities. Native glass button styles and the glass capsule for opening a stream require 26. The substitute controls use native bordered buttons, prominent styling for the main action and a capsule backed by regular material. Primary action order, existing accessibility labels, keyboard shortcuts and remote focus targets stay in place. The system continues to own the focus animation. A separate collection compatibility change must retain the chapter and programme identities.

The local editable `design/Older Displays.figcraft` contains 94 English and German frames. Start with **Mac EN home** or **TV DE home** in Present. The screens illustrate control roles. They use fictional art and names. The shortcuts to other destinations stand in for the existing sidebar and remote navigation. Select the loading capsule to simulate a successful reply, or choose Cancel.

| Start | Review task |
| --- | --- |
| empty or failedSetup | Connect a fictional playlist. Cancel and return to setup. Retry a failed connection. |
| home | Open Blue Line, choose a version, cancel opening, resume, pause, advance and cancel autoplay. Back returns to the selected title. |
| failed | Retry opening the same title or go back. On TV, inspect details and dismiss to the original failure. |
| live or offline | Enter the guide, start North TV and return. Cancel or retry a stalled connection. |
| missing or library | Open the last audiobook, move to the next chapter and return. Missing data offers a path back to the library. |

[Mac title controls](previews/older-display-mac.png) · [TV viewing and listening](previews/older-display-tv.png) · [TV opening and cancel](previews/older-display-loading.png)

Present traversed all 572 links before implementation. Retry, Back and Cancel each led to the expected destination. The artwork and return paths cover the control substitutions. A linked walkthrough cannot verify native remote focus, keyboard behaviour or a device upgrade.

## Verification

The original source build failed its earlier-system type checks at the glass controls and in three lists using enumerated rows. Both app targets and Top Shelf passed after substitution. The list adapter uses the original elements and offsets lazily so displaying a large channel guide does not copy the full list.

Unsigned Kater Test builds succeeded for Mac, TV and both mobile device families. The earlier-system binary check inspected the ARM64 applications, Top Shelf and the embedded player and SMB frameworks. The ordinary distribution and hybrid project descriptions remained identical after generation. The mobile compatibility build was also checked with the audio actions included. The iOS 15 launcher rejected the Shortcuts catalogue at first. Moving it to the modern framework alongside its App Intents metadata preserved both languages. The native launcher, compact runtime and player and SMB frameworks target 15, with the modern runtime at 26.

The host runs macOS 27 and the installed TV simulator runs tvOS 27.3. These checks cover builds, linked paths and binary compatibility. Real older-system keyboard, screen reader, remote, playback and library-upgrade observations remain outstanding. The [mobile review](OLDER-SYSTEMS.md) records the separate simulated compact interface and saved-library handoff.
