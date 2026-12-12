# The first design review

**Find out whether the next thing to watch is where people expect it.** Start on the phone, pause an episode, then pick up the remote. Finally, try watching a match when the library goes offline.

Open the local `design/Alpha.figcraft` in FigCraft 0.18.1. Select the page and starting frame below, then choose **Present** (⌥⌘Return). Each device has its own starting point. Switching devices is part of the exercise. The file uses fictional media, fixed times and simulated states.

| Starting frame | Task to give the viewer | What to watch for |
| --- | --- | --- |
| 01 · Home on iPhone | Resume the episode, keep the German soundtrack, enable English captions and pause. | Does the viewer spot the subtitle control? Is the caption legible when the controls appear? |
| 11 · Continue watching on Apple TV | Resume at 18:42. Return to Home, find out what follows the match and tune in. | Is the focused action obvious? Does the viewer understand the difference between the shortcut and the guide? |
| 16 · Live TV with Jellyfin offline on Mac | Watch the match. Return to the guide, reconnect Jellyfin and watch again. | Can the viewer use the working source immediately? Does the channel stay selected after recovery? |
| 19 · iPad guide | Find the next programme and play the current one. | Does the sidebar leave enough room for both the live event and the guide? |
| 22 · Parked in CarPlay | Walk through losing video, continuing audio, regaining video and using an audio-only car. | Does the sequence make sense without user intervention? The buttons advance a storyboard and sit outside the simulated display. |

## Facilitator notes

Try the tasks once before offering these hints.

- **iPhone** · Resume → CC Subtitles → English → pause. Reopen CC English to check the selected track. The episode uses landscape. The Search example has a prefilled query. The language sheet demonstrates Off and English.
- **Apple TV** · Resume → click the picture to simulate Back → Live TV → Field One. The Field One shortcut on Home goes straight to the match. Each route returns to its own starting view.
- **Mac and iPad** · Select Watch live or the guide row. Close returns to the guide. On Mac, Retry Jellyfin simulates a successful reconnect. Press R on the restored guide to repeat the offline test.
- **CarPlay** · Advance through the four conditions. In the actual app the vehicle controls video availability. Only the audio controls should need user input while driving.

These are selected paths. A keyboard shortcut, remote focus, live source, elapsed time or language choice in this file is a design intention. Verify each on hardware during the [alpha milestones](../ALPHA.md).

## Decisions for this review

| Decision | Starting proposal | Evidence that would change it |
| --- | --- | --- |
| Home | Put the last episode first and give live favourites a direct play action. | A regular live viewer has to search for the current channel or repeatedly scrolls past the episode. |
| Navigation | Use Home, Library, Live TV and a separate search affordance on iPhone. Use a sidebar on larger screens. | Viewers pick a provider before choosing a title or mistake Library for Home. |
| Language | Put original audio and subtitles in one sheet. Preserve the audio selection when subtitles change. | Viewers change the dub by mistake or cannot find the track they selected on the next device. |
| Errors | Show the failed source and a local retry action. Leave working sources alone. | A viewer assumes the entire player is offline. |

Record the device, frame, first wrong turn, expected outcome and proposed revision. The next design pass covers zero sources, one source, TV sign-in, missing guide data and a busy provider. Keep the existing walkthrough available for comparison.

## Design sources and limits

The linked local libraries come from Apple’s official [iOS and iPadOS 27 UI kit](https://www.figma.com/community/file/1651309003795292092/ios-and-ipados-27) and [macOS 27 UI kit](https://www.figma.com/community/file/1651309434229735362/macos-27), both updated 28 October 2026. The original Figma copies are in Downloads. The converted libraries are in `design/.local/`.

- iPhone uses the kit’s status bar, four-slot search-role tab bar, Home indicator and regular Liquid Glass material. The imported tab background was resized to the original bounds. Custom tab icons replace missing symbol glyphs. iPad uses the large glass material for the sidebar.
- Mac uses the kit’s standard window controls and large and medium Liquid Glass materials. The illustration, guide rows and programme content are original. FigCraft renders the imported glass layers. The designs use Helvetica Neue as a local fallback. Recheck type, materials and accessibility with native system controls.
- TV focus frames and the CarPlay storyboard are original studies. Apple’s [design resources](https://developer.apple.com/design/resources/) list the tvOS UI kit in Sketch. Check the TV design on a real television and use Apple’s [CarPlay guidance](https://developer.apple.com/videos/play/wwdc2026/212/) for display states.

The private working file retains editable Apple library instances. Keep the kits and working file local. Only the mock-up previews belong in Git. Apple Design Resources remain subject to the licence in each kit. Use these previews for reviewing the Apple app and leave the template content in the mock-ups.

## Preview gallery

| iPhone · Home | iPhone · Language selection |
| --- | --- |
| ![Resume the episode or tune to a favourite](previews/iphone-home.png) | ![Choose English subtitles while keeping original audio](previews/iphone-tracks.png) |

![Apple TV with Resume in focus](previews/tv-home.png)

[Mac with one source offline](previews/mac-live.png) · [iPad guide](previews/ipad-guide.png) · [CarPlay audio transition](previews/carplay-audio.png)
