# Opening Kater

Open Kater and pick up the last episode. Restore the library while the cat takes shape. Hand off when the brief entrance and restoration are both complete. If there are multiple profiles, choose one first. A new viewer can connect a source or back out of setup. An unavailable source must leave the others usable. Returning from a title, setup or the background should keep the existing selection and playback position. There is no Back destination for launch.

## Acceptance

- Replace the initial spinner on iPhone, iPad, Mac and Apple TV with the cat from the [brand artwork](../docs/BRANDING.md). Start on pure black. Bring in the face, lift the ears separately, then open the play cutout. Only the right ear moves if loading continues. Remain recognisable on a short launch and repeat quietly on a slow one.
- Centre the mark in the whole available window, including on a resized Mac or iPad. No separate sidebar before the library is ready. Allow extra size for TV viewing distance.
- Show a still mark with Reduce Motion. Expose one localised loading status to VoiceOver. The mark is neither a button nor a focus target for the remote or keyboard.
- No extra hold after the entrance, percentage, sound or dismissal gesture. Opening a title directly must still work. Keep cancellation and recovery in the destination that owns the operation. Do not replay the animation when switching tabs or resuming playback.
- CarPlay keeps its system list template and independent loading state. The Top Shelf extension and the player’s cancellable opening indicator are outside the app launch window.

## FigCraft review before implementation

> Apple template elements must stay inside eligible Apple UI mock-ups. See the [preview restrictions](previews/README.md).

The baseline snapshot in the isolated review copy has a plain progress indicator in the Mac detail column and one in the navigation branch on the other platforms. Both wait for library restoration. The separate player indicator has its own cancel action.

Open the local `design/Kater Launch.figcraft` in FigCraft 0.20.0. Choose **Present** on **00 Black** on the iPhone, iPad, Mac or TV page. The phone status bar, iPad navigation material and Mac window controls use the linked Apple kits. TV uses original focus illustrations. The destinations are simplified examples of the existing screens.

- Walk 00 Black → 01 Face → 02 Left ear → 03 Right ear → 12 Play → 13 Complete → 04 Home. Open North Passage in 05, then go back. Home should retain the same episode at 18:42. Escape from Home simulates a fresh launch for review only.
- **11 Slow** holds the resting pose before 14 Listen and 15 Rebound return to 11. Use H for an early handoff or start at **10 Still** to try Reduce Motion. From Still, W opens setup in 06. Connect Jellyfin in 07 and cancel to 06, then try connecting. P opens the profile chooser in 08. O opens 09 with an unavailable server. Retry leads to Home. These shortcuts simulate restoration outcomes.
- The first prototype began with the complete mark on graphite. The viewer saw the cat appear all at once. The revised storyboard begins on black and introduces the elements individually. It also keeps the face on one fixed grid when the ear extends.
- Headless FigCraft Present opened 144 steps across the four pages. Both kit paths resolved. The graph check found 64 reachable frames, 288 links and a path back to a start on each page. The preview comparison included every entrance pose and the return to rest.
- Give the entrance 680 ms even when local data is ready sooner. Hide the phone status bar during the sequence. Let the ears lift in sequence and the play cutout settle gently at full size. If still restoring, rest for 1.31 s before a 500 ms flick. Fade out over 180 ms on handoff. No animation clock or restoration delay should survive the handoff. Skip the entrance and flick with Reduce Motion.
- Keep the system launch screen black on iOS. Only the running app animates. The Mac retains native window controls. Opening another window after restoration should skip the sequence.

[SwiftUI motion preview](previews/kater-launch.gif) · [FigCraft sequence](previews/launch-sequence.png) · [iPhone](previews/iphone-launch.png) · [iPad](previews/ipad-launch.png) · [Mac](previews/mac-launch.png) · [Apple TV](previews/tv-launch.png)

## Native comparison

The app draws the icon’s original curves in a SwiftUI shape so each ear can unfold independently. The animated play symbol is an opening in the shape. It has no separate hit area. The launch view stays outside the profile-specific navigation tree. Restoration can run during the entrance and switching profiles does not reset the animation.

The [animation preview](previews/kater-launch.gif) uses SwiftUI-rendered frames with extra time at the beginning and end for replay. A local render check sampled 126 frames and 182 positions on the waiting loop. It checked the black start, the filled face before the aperture opens, the open centre at rest and the timing of the flick. Actual app launches fade into the destination instead of looping back to black.

For comparison, isolated Debug copies pause library restoration to capture the old spinner and the assembled mark. The Mac uses the app’s SwiftUI root in an offscreen hosting window. It omits system window chrome. The [compact sequence](native/mac-launch-entry.png) shows the rising ears followed by the play aperture. The [wide Mac](native/mac-launch.png) captures the early face. Compare the [original](native/mac-launch-before.png), [settled mark](native/mac-launch-compact.png) and [German setup](native/mac-launch-ready.png).

## Checks and open review

- The isolated arm64 AVPlayer Debug builds passed for KaterMobile, KaterTV and KaterMac. The iOS app bundle contains the black LaunchBackground setting. The German bundle contains “Kater lädt …” for “Kater is loading…”. With `SWIFT_EMIT_LOC_STRINGS=YES`, the catalogue check on the matching source snapshot passed for 954 entries, 125 dynamic keys and 769 compiler keys. Comparing these same intermediates to a later working tree reported four superseded guide and favourite strings. The launch key was present in both.
- A separate Mac hosting test signalled readiness immediately after the first frame. The first frame was black. The mark appeared before the destination, which stayed visible after the fade. Heavy system load affected capture intervals, so this check establishes the sequence only. It does not measure frame rate. The actual Mac app root was checked at 1120 × 760 and 680 × 470 with a delayed restore, light and dark environments and German UI in an English process.
- The initial feedback concerned the abrupt appearance of the whole mark. No uncoached viewer walkthrough or hardware observations are claimed. Keep the review open for VoiceOver traversal, system Reduce Motion, contrast and large type, keyboard and remote focus in both directions, physical TV distance, profile and deep-link launches, and return after a source failure.
- Simulator checks remain open on iPhone, iPad and Apple TV. The original phone capture caught the white system launch surface. The iPad stalled during simulator data migration. Subsequent phone installs stalled even after reboot and were stopped. This left no reliable on-device comparison of the revised entrance or completed simulator regression run. The platform previews above are FigCraft exports. Check the first black frame, the handoff and status bar restoration in the actual simulators before sign-off.

## Opening a saved library

[Issue 253](https://github.com/SebastianKater-Wegscheider/Kater/issues/253) keeps the existing entrance, native loading status, recovery controls and destinations. On launch, choose the authorised profile and open the saved shelf before the server replies. Resume a title, return to Home, go offline, then retry. Preserve progress, remove revoked access and keep the previous profile out of the next one.

Use the [compact P16 and P43 paths](IPOD-TOUCH.md), the [personal Home study](PERSONAL-HOME.md) and the [music connection walkthrough](CONNECT-MUSIC.md). The local Present check opened 14 Home steps in English and German and 72 music steps across phone, tablet, Mac and TV. These include the library, offline recovery, profile switch and return to the mixed shelf. The loading illustration and the existing [offline preview](previews/connect-music-offline.png) describe the states. Kater keeps usable saved rows visible during a transient outage and clears them for rejected access. No new controls or interface strings.

### Measuring the handoff

The [launch probe](../scripts/check-startup.swift) uses an empty profile followed by a fresh app model with 12,000 fictional films in encrypted storage. The [loopback fixture](../scripts/check-startup.py) holds its first response until the saved shelf opens. Three activation signals must share the same 24-item change check. An unchanged resume page should leave the index in place. Interrupt the connection, verify the existing continue row and reconnect with a changed position.

```sh
scripts/compile-check.sh release Sources/MediaPlayer/Library.swift Sources/MediaPlayer/Playback.swift scripts/check-startup.swift -o .local/CheckStartup
python3 scripts/check-startup.py
python3 scripts/check-startup.py --simulator touch --runs 1
python3 scripts/check-startup.py --simulator mobile --runs 1
```

The Mac command measures an optimised app model. The simulator commands use Debug app hosts on separate disposable iPhones. The compact target builds for iOS 15 and runs on the selected installed simulator runtime. The reported intervals cover local restore, a main-actor heartbeat sampled every 5 ms, and 24 reads of Continue Watching. They exclude app process startup, the launch animation and screen rendering. They cannot establish hardware launch times on an iPod touch, iPhone, iPad or Apple TV.

One iOS 27.3 Simulator run per target with Xcode 27.3 produced the following results in milliseconds. Both passed the held response, duplicate activation, outage and resume checks. These are observations under shared host load. The tests use no timing threshold.

| Debug host | Empty | Saved | Longest heartbeat gap | 24 resume reads |
| --- | ---: | ---: | ---: | ---: |
| KaterTouch, compact interface | 8.71 | 142.54 | 6.48 | 0.73 |
| KaterMobile, current interface | 4.92 | 131.45 | 6.27 | 0.60 |

For comparison, two optimised macOS builds of the model used the same generated shelves with an unreachable loopback endpoint. Each cell below is the median of three alternating runs in milliseconds. The baseline uses [the earlier source tree](https://github.com/SebastianKater-Wegscheider/Kater/commit/63e12f6). Search now builds its folded text and cast index on the first relevant query. That cost is outside these launch measurements.

| Films | Model | Saved | Longest heartbeat gap | 24 resume reads |
| ---: | --- | ---: | ---: | ---: |
| 12,000 | Baseline | 122.57 | 92.48 | 26.56 |
| 12,000 | Updated | 59.14 | 6.30 | 0.19 |
| 30,000 | Baseline | 285.69 | 218.61 | 63.09 |
| 30,000 | Updated | 145.07 | 6.34 | 0.19 |

The app retains the same navigation, typography, spacing, language, focus order and launch animation. Compiler localisation checks covered 513 compact and 1,123 current mobile keys. These checks cover model behaviour in app hosts. They do not measure screen-reader order, focus travel or display performance.
