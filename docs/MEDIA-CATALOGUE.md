# Media catalogue design

## Home and details

Kater uses one backdrop renderer on macOS, iOS, iPadOS and tvOS. Apple's [tvOS media catalogue sample](https://developer.apple.com/documentation/swiftui/creating-a-tvos-media-catalog-app-in-swiftui) places a masked standard material over a full-screen image. [Apple TV partners](https://tvpartners.apple.com/support/5259-epic-stage-overview) can deliver separate landscape and portrait artwork. A Jellyfin library can supply only one usable image, so Kater needs to adapt the layout locally.

- Prefer a backdrop, then a still or cover. Keep the hero height independent of the selected image. Fit the full image at the top or trailing edge. Only the soft background may crop.
- Derive both layers from the same decoded image. The mask starts at the edge of the fitted picture and fades into the picture. Keep the title, controls and status outside the material. The [materials guidelines](https://developer.apple.com/design/human-interface-guidelines/materials) distinguish standard materials for content from Liquid Glass for controls.
- Preserve the system-font title, a readable shadow or shade, and a neutral fallback for missing art. With Reduce Transparency, omit the material and its defocused copy. With Increase Contrast, darken the title area.
- Keep highlights clear of badges on iPhone, iPad and Mac. The artwork, title and free space open the same details page. Keep Play or Resume as a separate button. Use horizontal paging and a system page control below the card on iOS. At accessibility sizes the selected card grows with its text and the page control remains available. Keep the desktop arrows by the playback button and the Apple TV focus controls on the stage.
- Check the hero on the isolated Jellyfin fixture with `python3 scripts/check-simulator.py phone --only testHeroNavigation`. Swiping should keep Play at the same height. Tap the art, go back, then tap the title. Both should open the selected item. Only the playback button should start the player.
- On Home, stop automatic rotation while the hero is offscreen. Respect manual selection, VoiceOver, Reduce Motion and the user's rotation setting. The next image can be prefetched when the hero is visible.

## Browse and focus

Keep the existing lazy horizontal shelves, unclipped focus effects, native buttons, focus sections and system search. Preserve the active title when returning from details. The remote must reach the season selector, episodes and the previous selection without requiring a precise horizontal alignment. See [Focus and selection](https://developer.apple.com/design/human-interface-guidelines/focus-and-selection) and [Designing for tvOS](https://developer.apple.com/design/human-interface-guidelines/designing-for-tvos).

## Scroll and layout

- Home and title pages use one standard material. As the top edge moves above the viewport, the gradient covers more of the sharp image. Only the mask observes the scroll distance. A smoothstep curve reaches full strength after 72% of the backdrop height. Reduce Motion keeps the resting gradient. Reduce Transparency removes the material and soft fill from the view.
- On tvOS, use the measured stage height as the vertical scroll target. Swipes use different thresholds in each direction. A remote press can focus a fully visible tile without initiating a scroll, so also track the change between hero and shelf focus on the same page. Leave horizontal navigation, lower shelves, the sidebar and Back to the system. Skip snapping for VoiceOver and Reduce Motion.
- Use the nearest horizontal scroll container to size each rail. Reserve space for a partial next card on iPhone, iPad and Mac. Aim for whole columns on Apple TV. Keep captions outside the image's fixed aspect ratio. The full library uses its existing adaptive grid.

## Rendering and tests

The artwork store prepares a soft fill for cinematic requests in the existing decode task. It downsamples to at most 64 pixels on the long edge and applies two small box filters with extended edges. The resulting bitmap costs at most 16 KiB, counts toward the artwork cache budget and leaves with the original. Ordinary cards skip this work. Resizing and scrolling reuse both images without a second full-size blur or another server request.

Run the layout and cache tests in `CatalogueLayoutTests.swift`. The tvOS `testRemoteLibrary` check must exercise Down and Up on Home, then open a title, focus its season selector and second episode, and return to Details. Check the first row's position as well as focus. For performance comparisons, use the same window, artwork, paging sequence and device. Resident process memory alone cannot establish GPU frame time or texture allocations.

## Horizontal shelf checks

The iPhone, iPad and Mac rails use the full viewport for scrolling, with the heading inset applied to the scroll content. Keep lazy loading. A card drawn outside an inset scroll view can disappear when the stack recycles it. On tvOS, keep the focus effect unclipped.

1. Use a short title first and put a long title with a long episode name several positions later. Drag slowly until just a few points of the first image remain, pause, then reverse direction. The visible strip should shrink and grow continuously at either edge.
2. Scroll the long title into view. Check that the entire caption stays above the next heading and the heading stays put. Repeat for Up Next, posters and cast. A short subtitle should sit directly below its title.
3. Repeat with accessibility text sizes. VoiceOver should read the complete title and detail even when the visible caption uses an ellipsis. Library grids and search results keep their own text sizing.

## Review checklist

Use wide and narrow Mac windows, a portrait phone, a split-view iPad and a TV at viewing distance. On the same build, compare a bright group shot, a dark or saturated image, a dense scene and a portrait-only fallback. Check faces near the top edge, duplicate silhouettes, sudden changes in hero height, text contrast and tap targets. Check the [accessibility settings](https://developer.apple.com/design/human-interface-guidelines/accessibility) individually, including larger text, and follow the [simulator test instructions](SIMULATORS.md) for Home and remote navigation.
