# Keep focus inside the current Apple TV guide

[Issue #124](https://github.com/SebastianKater-Wegscheider/Kater/issues/124) concerns the tvOS remote and the full-screen [Apple TV guide](TV-43.md#guide-revision-after-the-first-native-walk). The viewer wants to check another channel group and go back without starting a stream or losing their place. iPhone, iPad and Mac use different guide navigation. CarPlay has no guide grid.

## Starting point

On a fresh Apple TV 4K simulator running tvOS 27.3, the English guide focused Field 1 HD in the fictional League group. Back restored the channel. After switching to News, the guide still displayed seven stations but none was highlighted. The action hint disappeared. One Back press left Kater for the simulator Home Screen. No playback was requested.

| Simulator before the change | Proposed focus in FigCraft G04 |
| --- | --- |
| ![News guide with no focused row](native/tv-guide-group-before.png) | ![Stage 1 HD focused with no listings](previews/tv-guide-group-en.png) |

## Walkthrough before implementation

Open the editable local file `design/TV Guide Group Focus.figcraft` in Present. Start at G00 in English or G15 in German. The original 1920 × 1080 frames use fictional stations. No local tvOS component kit was available. The bright row represents system remote focus. The study uses shortened lists and text labels for the native search icons.

| English | German | Task and expected return |
| --- | --- | --- |
| G00–G05 | G15–G20 | Open Guide, return, choose News and open Guide again. Stage 1 HD has no listings but is still selectable. Back returns to that channel. Switch to League and repeat in reverse. |
| G06–G08 | G21–G23 | Open empty Favourites and Guide. Keep a focusable control available, show the empty state and return without tuning. |
| G09–G14 | G24–G29 | Move down to Field 2 HD and select it. Cancel during opening, then try a simulated failure and retry. Back from playback returns to the same guide row. Back again returns to the channel. |

Select the group to model focus, then select the highlighted group to switch. Select the guide heading to model remote Back. On the second League row, select once to move focus and again to start playback. In the opening frame, choose the close control for cancellation or the blank video area to simulate a failure. The video area in the watching frame models Back. These links model outcomes. No stream plays in FigCraft.

Keep the active station when it belongs to the displayed group. Otherwise use a valid station in that group. A missing schedule must leave the station reachable. Moving focus must never start playback. Keep the existing native controls, focus styling and user preferences. The second prototype draft removed a duplicate empty-state heading and restored the quality badges on the channel list.

![German guide without programme data](previews/tv-guide-group-de.png)

Present completed both language routes and 96 transitions across 30 frames. All 82 linked targets reached the expected frames. This was an automated prototype walkthrough. No first-time viewer has tried it.

## Overlapping groups to check

In a fresh simulator, mark Field One as the only favourite. Tune Alpine, dismiss playback, then open Favourites and visit the guide for Field One without playing it. Return to All channels and open Guide again. Both stations are now available. Compare the highlighted station with a second run in which the viewer changes channels during playback.

The player remembers a tuned channel after dismissal so that changing stations during playback can restore the final station. When both IDs are present, that channel retains priority over a more recent guide visit. The expected preference in this overlap case still needs a viewer check. The disjoint-group regression alone cannot settle it.

## First native revision

The first build after the design walk fixed all eight station openings and Back returns in the two directions and both languages. In empty Favourites, Find was visible, focused and selectable. Search took focus and closing it returned to Find. Back displayed the correct empty group but did not refocus its Guide button in either language. This failed `testRemoteGuideGroups` after 143.257 seconds. The browser remains disabled while the guide is open, so the revision routes the empty return through the existing cancellable station focus delay. It only requests button focus after a Guide visit.
