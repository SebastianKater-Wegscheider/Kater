# Large offsets in Live TV · build 42

## Task and design review

The viewer reached [the old limit](native/mac-live-limit.png) on a direct channel. The sound was still early. In build 41 [the remote](native/tv-live-timing.png) changed the offset in 50 ms steps. Moving from two seconds to ten at that rate would take 160 presses.

Open More → Audio timing on Arena. Reach ten seconds from two in eight presses, fine tune by 50 ms in either direction and press Back. Reopen, check the saved value, reset it and leave playback. The other channel must be unchanged. The picture should stay visible without opening another provider connection. A large change may take time to settle. Check both ends of the range and the transition through zero.

The editable local prototype `design/Live Audio Steps.figcraft` uses the Apple libraries from the preceding study. Start at 00 on TV, iPhone, iPad or Mac and open 01 → 02. Use +1 s through 17 (two seconds) to 25 (ten seconds). Try 46 and 47 for fine adjustments around ten seconds. Back or Done from 25 leads to 48. Reopen via 49, try Reset and repeat with −1 s. The ends are 30 and 45. Frames 07–12 retain diagnostics, missing data, HLS and offline recovery. Fine steps are sampled at zero and ten seconds. FigCraft Present opened all 200 frames. The graph check found 884 links, a route to each screen and a return path on all four pages.

[TV focus](previews/tv-live-seconds.png) · [iPhone portrait](previews/iphone-live-seconds.png)

The first review kept Earlier and Later in place. Put the new one-second buttons either side of Reset so the panel can stay the same height. On TV, press Down from Later for +1 s. Use a two-decimal seconds readout from one second to keep each fine step visible. Keep 50 ms precision and bound manual offsets at ±15 s to leave room around the reported ten seconds. Never apply that estimate to other channels. Keep native button focus, Back and Escape, provide spoken step labels and allow a narrower layout on compact screens. Keep controls below the picture in iPhone portrait. Mac and iPad share the overlay. CarPlay has no timing controls. File playback and AVPlayer routes keep their existing behaviour.

## Native review

| Check | FigCraft | Running app |
| --- | --- | --- |
| Ten seconds with +1 s focused | [TV-25](previews/tv-live-seconds.png) | [tvOS simulator](native/tv-live-seconds.png) |
| The readout fits between the fine controls | [iPhone-25](previews/iphone-live-seconds.png) | [German Mac panel](native/mac-live-seconds.png) |

The Apple TV simulator used English controls with German language arguments. XCTest moved down from Later, pressed +1 s ten times, read 10,000 ms, went up for 10,050 ms, moved left and down to reach 9,050 ms, reset and pressed Back twice. Focus returned to Watch live. The active button stays legible at the original panel height. The Mac panel showed 10,00 s in German and 10.00 s in English. Its narrow layout also kept the three actions visible.

During a muted local transport test on Mac, resetting ten seconds held the picture long enough to trigger the eight-second stall check. The new check allows the time needed to settle a manual change. The allowance expires and has a cap. Explicit network and decoder failures still take the normal recovery path. With the change, +10 s, reset, −10 s and +10 s ran on one connection. The request log showed one connection per tune, including the return to a saved ten-second offset. The second channel kept its own value. HLS stayed on AVPlayer. These checks cover playback progress, local clock readings and preferences. Perceived sync on a provider’s 4K feed needs a viewer at the TV.

## Device and coverage notes

The signed tvOS build installed over build 41 on a physical Apple TV 4K. The device reported build 42 and a running process from the new bundle. The viewer’s provider stream was left for the viewer to select and judge. Hardware focus, VoiceOver, increased contrast, reduced motion and Mac keyboard navigation remain open.

The core test run reported 185 tests with nine fixture skips. The two optional mpv tests were skipped in that run. The separate Mac transport exercise above used the running player. The language check covered 947 entries, 768 compiler keys and 123 dynamic keys with overlap.

The universal mobile target compiled. The phone simulator reached its Home Screen, but the test runner did not reach the interaction test. The runs were stopped under heavy host load. iPhone portrait, rotation and iPad interaction still need native checks, including Dynamic Type. The viewer’s first reported obstacle was the old two-second limit. No uncoached walkthrough of the revised controls has taken place.
