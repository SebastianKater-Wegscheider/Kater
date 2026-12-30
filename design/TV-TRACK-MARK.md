# Seeing the selected track on Apple TV

**Review open · #104 and the track labels in #42** · The Apple TV viewer wants to check the current audio and subtitle choices before deciding whether to change them. The same row draws both checkmarks. Touch and desktop selection styles stay unchanged. CarPlay has no video track sheet.

## Starting point and task

Open Audio & Subtitles on a paused fictional episode with two audio tracks and a subtitle. In the [starting capture](native/tv-track-mark-before.png), the white focus highlight nearly hides the white checkmark beside the first audio row. The selected subtitle remains easy to see. The simulator still reports the selected accessibility trait on both buttons.

The [German sheet in the existing player](native/tv-tracks-title-before.jpg) also truncates “Ton und Untertitel” and shows “Off” instead of “Aus”. The reviewed #42 sheet uses the shorter “Tracks” or “Spuren” title and localises the Off action. Apply these same choices to the tvOS sheet independently of any changes to the underlying player.

When focus moves, the mark should use the same foreground as its row title. Up and Down should leave the selected rows unchanged. After choosing another track, reopen the sheet to confirm its mark. Back should dismiss the sheet without changing the saved choices or starting playback.

## FigCraft review before implementation

The existing local `design/TV Resume after Tracks.figcraft` covers the exact native sheet for this task. Start in Present at EN 07 Pause or DE 07 Pause. Enter pauses, Up moves to Audio & Subtitles and Enter opens the sheet. At 02, move down to 03 to see focus change while the first check stays put. Choose the second audio track and reopen at 10. Select a subtitle at 13, reopen at 26 and use Down to focus the selected subtitle. Choose Off at 28. Escape dismisses the sheet. In [DE 18](previews/tv-track-mark.png) both the first audio track and the subtitle are selected. The focused mark is dark and the unfocused mark is light.

The bilingual Present review in FigCraft 0.18.1 covered 344 transitions across 64 frames with pointer and keys. These original drawings use the #52 transport behind the sheet. The sheet uses the same native rows in the existing player and that proposal. The title, Off label and checkmark are the only changes to the tvOS sheet.

## Simulator comparison

| Before in Simulator | FigCraft · DE 18 | After in Simulator |
| --- | --- | --- |
| ![Faint mark on the selected audio row](native/tv-track-mark-before.png) | ![Dark mark on the focused row](previews/tv-track-mark.png) | ![Dark mark on the selected audio row and white mark on the subtitle](native/tv-track-mark.png) |
| ![Clipped German title and untranslated Off](native/tv-tracks-title-before.jpg) | The shorter title leaves room for both languages. | ![Spuren and a focused Aus with a dark mark](native/tv-track-mark-off.png) |

On the existing player with AVPlayer, the checkmark now inherits its row’s foreground. The selected mark becomes dark against the white focus highlight and stays light elsewhere. The [English sheet](native/tv-track-mark-en.png) wraps a long track name across two lines while leaving room for its mark. Provider track titles retain their own language. The German heading and “Aus” fit without truncation. The first row comparison uses the proposed transport in the starting capture and the existing player in the result. The second row compares the existing player before and after.

The 1920 × 1080 captures give a direct contrast comparison. Sample the 30 × 30 square starting at pixel (1222, 400) in each audio screenshot. The adjacent background at x = 1211–1218 has median sRGB values of (252, 252, 252). The strongest contrast in the original square was 1.02 to 1. In the revised square, at least 45 pixels were black, with a relative luminance contrast of 20.47 to 1. The selected “Aus” mark at (1222, 607) gave the same result. These samples describe the rendered screenshots only.

A local XCUITest on a new tvOS 27.3 Apple TV 4K simulator paused a generated episode, opened the sheet, changed subtitles, reopened it, turned subtitles off and reopened it again before pressing Back. Both languages passed with the opposite system language. The test read the title and Off label and checked the selected traits on every visit. Six native accessibility audits covered the focused audio, subtitle and Off choices in both languages. Xcode reported no issues with contrast, descriptions, clipped text or traits. The audit itself returned focus to the first audio row, so the test found and checked the intended focused cell again before selecting anything.

Xcode built the tvOS 27.3 simulator target with compiler string extraction enabled. The catalogue check covered 1174 entries, 136 dynamic keys and 803 compiler keys. A separate run with the #52 transport confirmed that switching audio, choosing a subtitle, turning it off and pressing Back preserved the selected traits on reopening the sheet. The physical remote, spoken VoiceOver, system text sizes, increased contrast, reduced motion, viewing distance and an uncoached walkthrough remain open. No distribution build was used.
