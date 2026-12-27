# Cancel while a film opens on Apple TV

## Starting point

The viewer chooses Resume on Home, then changes their mind before the picture appears. Back should leave them on that title inside Kater. Select on Cancel should do the same. Neither action should move their saved position or report playback that never started.

On three fresh Apple TV 4K simulators running tvOS 27.3, the 0.1.0 (44) development build left Kater for the system Home Screen when Back followed Resume by about 0.4, 1.3 or 3.6 seconds. On the third run XCTest found two Cancel buttons. Neither held focus. This review covers the tvOS remote. iPhone, iPad and Mac use different input paths. CarPlay has no film player.

## FigCraft review before implementation

Start the editable local `design/TV Direct Play.figcraft` in Present at 00 Home or 10 Home. The drawings and fictional title are original. No tvOS kit was available. The system owns the actual focus effect and spinner.

| Frames | Action | Expected result |
| --- | --- | --- |
| 00, 08 and 10, 18 | Select Resume, then Back during [the opening delay](previews/tv-opening-delay.png) | Return to the same title before an indicator appears. |
| 01, 11 | Wait for the indicator. Try Back and Select separately. | Both cancel. Only Cancel should have focus. |
| 02–05, 12–15 | Wait for a timeout. Move between Back and Try Again, inspect the report and return. | Leave or retry from the same position. Cancel the retry as well. |
| 06–07, 16–17 | Let playback start, then go Back. | The picture and caption appear. Home shows the new position. |

Return models Select and Escape models Back. Space advances the delay. F and P simulate failure and playback. The report opens from its labelled button. I walked 27 transitions in each language, including both directions between Back and Try Again. The first English progress label wrapped. I widened the status area before repeating the walkthrough.

| Earlier simulator | English prototype | German prototype |
| --- | --- | --- |
| ![Opening without a focused button](native/tv-opening-before.png) | ![Cancel in focus](previews/tv-opening.png) | ![Abbrechen in focus](previews/tv-opening-de.png) |

Keep the existing 350 ms delay so quick starts can skip the indicator. Give the waiting layer focus immediately so Back works while the library is disabled. Offer no invisible Select action. If loading continues, transfer focus to a single native Cancel button. Let the translated label determine its width. The player underneath should offer its own Cancel only when visible.

## Simulator comparison

The first experiment showed Cancel immediately. Back and Select worked, but the English label wrapped and a quick start could flash the indicator. Restoring the delay and making the waiting layer focusable still let Back leave the app at 0.22 seconds. The revised version explicitly requests focus on that layer, then on the button. The glass button uses its intrinsic width. Both translations fit on one line. The native spinner replaces the three dots in the prototype.

| Task | English app with German language setting | German app with English language setting |
| --- | --- | --- |
| Back during the delay | [Resume regains focus](native/tv-opening-return-en.png) | [Fortsetzen regains focus](native/tv-opening-return-de.png) |
| Back or Select once the indicator appears | [Cancel](native/tv-opening-en.png) | [Abbrechen](native/tv-opening-de.png) |
| Wait for a timeout, inspect the report and return | [Try Again](native/tv-opening-retry-en.png) | [Erneut versuchen](native/tv-opening-retry-de.png) |

Two fresh simulators ran the complete task with the same generated movie. Each of three cancellations kept Kater in the foreground with Resume focused. XCTest found one localized Cancel button with focus while loading. After the timeout, retry resumed at two seconds. The picture, selected caption and advancing position were verified. Only the successful attempt reported a start and stop. See the [repeatable tests](../docs/SIMULATORS.md#cancel-and-retry-a-stalled-mkv-on-apple-tv).

This leaves the original network and hardware report in [#95](https://github.com/SebastianKater-Wegscheider/Kater/issues/95) open. The simulator reported appearance, increased contrast and content-size overrides as unsupported. Spoken VoiceOver order, reduced motion, hardware and viewer review remain unverified. Keep these checks open.

## Back during the focus change

Later simulator runs exposed a narrow gap in the first revision. A Back press about 210 ms after Resume left the film opening. In a separate run, Back after 415 ms took the viewer out of Kater just as Cancel appeared. The first eight presses in the latter run had returned correctly.

I reopened the same FigCraft file and repeated all 27 transitions in both languages. Frames 08 and 18 and the corresponding visible states 01 and 11 all have the same Back destination. Keep the 350 ms delay and make sure a target remains available across it. Hide the indicator from view and accessibility during the delay and ignore Select until Cancel is visible.

I tried mounting the button immediately and hiding it until the delay elapsed. The transparent button lost Back. Masking the button instead passed 14 timing checks, but a separate run showed Cancel highlighted while XCTest reported no focused element. I returned to the native button that appears after the delay and kept the waiting layer mounted while focus moves to Cancel.

The next version handled Back and Select but allowed Up to move the highlight away from Cancel. Frames 01 and 11 have only one action. Keep the waiting layer out of directional navigation once the native button has focus.

## Repeat checks

On several fresh simulators the recording showed a Control Center hint over Home disappearing at the first Back press. The film continued to open. The recording does not establish whether the system consumed that press. The revised tests let Home settle for five seconds before the first Select. They still send Back immediately after Select. A second check holds Back for a quarter of a second so it spans the transition.

On the revised build the German and English tests each completed four cancellations in a fresh tvOS 27.3 simulator. The immediate press followed Select by about 320 ms in German and 280 ms in English. A short hold, Back after Up and Select after Up all returned to the same Resume action. The button and return captures matched the earlier comparisons above. In both tests the final attempt timed out, then Try Again resumed at 2.00 seconds. Playback advanced 3.04 seconds in German and 3.17 seconds in English with a picture and caption. Only the successful retry reported playback.

During the last stalled opening in each test, a private XCTest audit found no issues with contrast, element detection, hit regions, descriptions, Dynamic Type, clipped text or traits. Cancel kept focus after Up, Down, Left and Right. The accessibility snapshot listed the localized Cancel action once before the opening message. It also included navigation labels from the disabled library. Verify spoken order and whether those labels can be reached with VoiceOver separately.
