# Mac commands and the playback report

[Issue #132](https://github.com/SebastianKater-Wegscheider/Kater/issues/132) concerns the Mac menu bar. The other platforms and CarPlay do not use this command group.

## Task and starting point

With no playback active, choose the app language, browse Go and Playback, open Help → Playback Report, read the instructions and return with Done or Escape. Change the app language and repeat without restarting. Keep macOS menu titles in the system language, preserve the command shortcuts and keep the diagnostic payload unchanged. Opening the sheet must not copy or send anything.

Before implementation, an isolated background host in a disposable offline macOS VM used the current player scene and an empty profile. With an English system and German app, Go, Playback, the report action and sheet stayed English. The reverse happened with a German system. Changing back and forth reproduced this in both directions. Escape closed all six sheets.

## FigCraft review before implementation

In the local editable `design/Mac Report Language.figcraft`, start at R00 (English app, German system) or R06 (German app, English system). Open Go, Playback and Help, open the report and dismiss it. Reopen, inspect the simulated copy acknowledgement and dismiss again. The Present walkthrough followed all 38 links across 12 frames. It uses original study elements. The local Apple kit files referenced by earlier studies were unavailable in this checkout.

Keep the existing native commands, separators, keyboard equivalents, disabling rules and sheet size. Use the interface language at both presentation boundaries. The mock report uses invented values. No diagnostic capture belongs in the repository. This read-only task has no loading, network, destructive confirmation or navigation away from the original window.

## Native comparison

| Task | FigCraft | Running Mac scene in an offline VM |
| --- | --- | --- |
| Check the Playback menu with English system menus | [R08, commands](previews/mac-report-command.jpg) | The heading and all 11 Playback commands were German. The four Go commands and Help action followed the same language. Help itself stayed English. |
| Read the German report | [R10, report](previews/mac-report-de.jpg) | [Heading and instructions](native/mac-report-de-heading.jpg) and [actions](native/mac-report-de-actions.jpg). The native label includes a document symbol. The instructions fit on one line. |
| Copy in English with German system menus | [R05, copied](previews/mac-report-copy.jpg) | [Heading and instructions](native/mac-report-en-heading.jpg) and [copy acknowledgement](native/mac-report-en-copy.jpg). The system menu remained Hilfe. |

The native crops omit the entire diagnostic area. The isolated test host used a temporary app identifier, empty support directory and synthetic idle playback. It opened each menu before checking the labels. AppKit can retain the previous labels in the closed submenu until it opens. The working scene, report and command declarations were compiled from the reviewed sources. A test-only window opener allowed the host to start without a saved window.

On each system language, switch to the other app language, back to the system language and back again in one process. All six passes matched the running window title and expected commands. The shortcut list stayed identical. Opening the sheet left the guest clipboard alone. Return copied the same idle text across language changes. Escape closed the sheet. Reopening and activating Done also returned to the same window. The accessibility tree exposed the title, review instruction, Done and Copy Report in that order. This checks element order, not spoken VoiceOver output.

Checked 680 × 470 and 1100 × 690 windows, light and dark appearance and a high-contrast dark appearance request. AppKit reported Dark Aqua for the last sheet, so the system-wide contrast override remains unverified. No new animation or mobile text layout was introduced. The unsigned Mac build, compiler localisation check (869 keys), Swift suites and repository checks passed. No hardware session, real media or account was used.
