# Previously saved subtitles · build 40

## Task and design review

Start a film after upgrading. Pick the matching saved track, keep its timing or return to the original. Remove the track and legacy sign-in independently. No search setup, background lookup or provider logout should run. An empty profile should have no extra step.

Before implementation, reviewed [the earlier journey](FEATURE-JOURNEYS.md) P5 → U0 and captured the two existing entry points at `a17827b`. Both led to an application key field, even when there was no saved track. The [provider decision](../docs/LICENSE-REVIEW-40.md#services-and-content) rules out that setup.

In the private editable **Saved Subtitles.figcraft**, start at T0 on iPhone, iPad, Mac or TV. All 56 frames opened in Present. Checked reachability and 272 navigation links, including Back. The review separated the cancel paths for inactive, active and mismatched versions to keep the current selection.

- T0 → U1 or U2 → U1. Open from Playback Info or the track selector. Keep the download’s own language and release label. U3 checks the file against the selected source. Cancel or retry a mismatch at U7. U4 restores the original with a single action. Native Back returns to the invoking screen.
- U5, UB and UC confirm removal. Cancel keeps the track. U8 represents no saved track, with only the usual subtitle controls. Keep the playback position throughout.
- U6 → UD explains local storage. U6 → U9 → UA clears old access only after confirmation. The saved track stays available. This is local deletion only.
- Use native navigation, progress, confirmation and error text. Test narrow widths and split views, keyboard focus on Mac and remote focus on TV. No CarPlay subtitle screen exists.

## Verification

On 18 December 2026 a disposable Mac harness rendered the native saved subtitle form with an isolated vault, an invented release and a local file. Compared active, inactive and changed-file states against U4, U1 and U7 in German (light) and English (dark). The first error invited a manual web search and still showed “File match”. The repeat below asks the viewer to check the file version and suppresses the obsolete match label. The release name remains in its original language.

| U4 · active | U7 · version check failed |
| --- | --- |
| [![Original track and timing actions](native/mac-subtitle-active.png)](native/mac-subtitle-active.png) | [![German version mismatch](native/mac-subtitle-error.png)](native/mac-subtitle-error.png) |

The [upgrade test](../Tests/MediaCoreTests/OpenSubtitleTests.swift) exercised an old automatic profile through the actual playback initializer, local access removal, timing, original track, file replacement, retry and deletion. It passed with storage fixtures enabled. The provider test double prepared historical data. No live service was used.

The Mac captures show the form in isolation. They do not prove full player navigation or accessibility. The iPhone simulator build of the harness succeeded. Its launch was stopped during simulator migration due to host load. Repeat on iPhone, iPad and Apple TV, including remote Back, keyboard, VoiceOver, larger text, increased contrast, reduced motion and mismatched system and app languages. Verify both entry points and local cleanup on hardware before closing the review.
