# Read a playback report on Apple TV

## What the viewer needs

After a film fails to start, the viewer wants to read the playback method and player, note what went wrong, then close the report and retry. They may also open the report in Settings when nothing is playing. Keep the full title and privacy explanation readable while inspecting a long report. Down and Up should move through it in both directions. Done and Back should return to the controls that opened it.

This review covers Apple TV because remote focus can scroll a focused view behind a fixed navigation title. iPhone, iPad and Mac have separate selection and copy controls. CarPlay has no report viewer.

## Before implementation

On two fresh Apple TV 4K simulators running tvOS 27.3 and the 0.1.0 (44) development build, I opened each report and waited three seconds. From Settings, the short report left the lower edge of Done clipped. After a timeout, the longer report pushed its first line behind the heading. The German title ended with an ellipsis. Moving Down to Done and back Up left the overlap in place.

| Short report in Settings | Longer report after a timeout |
| --- | --- |
| ![Settings report before the change](native/tv-report-before-en.png) | ![Overlapping German heading](native/tv-report-before-de.png) |

## FigCraft review

Open the local editable `design/TV Playback Report.figcraft` in Present. Start at 00 Failure or 05 Settings in English, 20 Failure or 25 Settings in German. The 1920 × 1080 frames use fictional data and original drawings. No local tvOS kit was available.

| Frames | Action | Result |
| --- | --- | --- |
| 00–04, 20–24 | Open the report, move Down to Done and back Up. Try Back and Done separately. | Return to the failure screen and choose Try Again. Back from the film returns to Home. |
| 05–07, 25–27 | Open a report in Settings without active playback. | Read the idle state and return to the report action. |
| 08–10, 28–30 | Simulate additional sources and pending progress. Move down, up and back to the end. | The last status remains readable. Done returns to the original screen. |

Return models Select, Escape models Back and L opens the longer sample. I walked all 31 transitions in each language. The first draft translated one technical line in isolation and left a word on its own in the German privacy note. I kept the [report payload](../Sources/MediaCore/PlaybackReport.swift) verbatim, localized the surrounding controls and explanation together, and adjusted the note width.

| English | German | Longer report |
| --- | --- | --- |
| ![Failure report](previews/tv-report-en.png) | ![Wiedergabebericht](previews/tv-report-de.png) | ![Last status and Done](previews/tv-report-scroll.png) |

Use the available screen width with a native full-screen presentation, as in the [earlier Apple TV review](TV-43.md). Keep the heading and actions outside the scrolling diagnostics. Preserve the existing snapshot, privacy wording and local-only behaviour. The viewer can transcribe a report. Nothing is sent or copied.

## Revisions after comparison

The first native layout passed the focus and geometry checks, yet the Settings or error screen showed through the report in both languages. The revision uses the same opaque dark background as the linked title viewer. A narrower guidance line keeps the final German word with the rest of the sentence.

On a longer sample, remote focus moved correctly through all 14 lines, but a viewer could only see where it was when Done became bright. I revised frames 01, 06, 08, 09 and their German equivalents. A light outline follows the active block or line. The report stays read-only and the native Done button keeps its own focus effect. I repeated the 31 transitions in each language before adding the outline.

The heading, privacy note, guidance and Done use the app language. The monospaced block is the shared English diagnostic text that [Apple TV viewers transcribe](../docs/GUIDE.md#sharing-a-playback-report) and other platforms can copy. Preserve the [field values](../Tests/MediaCoreTests/ReportTests.swift), [player and recovery text](../Tests/MediaCoreTests/PlaybackReliabilityTests.swift) and order when the surrounding language changes.

## Longer diagnostics

For the overflow check I supplied a synthetic snapshot in a local test build. It contained 14 rows including a recovery message, an error for each of the five source types and pending progress. The test only replaced the snapshot input. It used the same report viewer, with German selected in Kater and English set for the system. The first outline implementation did not draw when focus changed, even though XCTest reported the correct row. Binding the row number to SwiftUI focus made the position visible.

| Up to the start | Down to the last status | Down once more |
| --- | --- | --- |
| ![First line in focus](native/tv-report-long-top.png) | ![Pending progress in focus](native/tv-report-long-bottom.png) | ![Done in focus](native/tv-report-long-done.png) |

The simulator reached both ends and kept the heading, privacy note, guidance and Done in place. The outline leaves the text when Done gains focus. Back returned to the report action in Settings. Unlike the overview in frames 08–10 and 28–30, the native view moves by individual rows. The focus outline identifies the active line even when the system scroll indicator is hidden.

## Simulator comparison

| Task | Earlier | Revised |
| --- | --- | --- |
| Read the idle report in Settings | ![Bottom edge clipped](native/tv-report-before-en.png) | ![Idle report in English](native/tv-report-idle-en.png) |
| Check the failed film | ![Heading over the diagnostics](native/tv-report-before-de.png) | ![Full German heading and payload](native/tv-report-failure-de.png) |

With the system language set opposite the app language, [the Settings test](../docs/SIMULATORS.md#measure-startup-and-try-the-controls) opened the idle report in English and [German](native/tv-report-idle-de.png). It checked the full title, spacing, focus and screen bounds. Select on Done in English and Back in German both returned to the report action.

I also opened a stalled Direct Play film using a generated MKV and a local test server. After three seconds the title and privacy note were clear above the report. Down moved to [Fertig](native/tv-report-done-de.png) and Up moved back to the report. Back [returned to the error](native/tv-report-return-de.png). Try Again resumed at two seconds with a visible picture and caption. Playback advanced 2.88 seconds and only the successful attempt reported a start and stop.

A private XCTest accessibility audit of the German failure report had no findings for contrast, element detection, hit regions, descriptions, Dynamic Type, clipped text or traits. The native audit cannot verify spoken VoiceOver order. The simulator reported appearance, contrast and content-size overrides as unsupported. Keep those, reduced motion, hardware and viewer review open.
