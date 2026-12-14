# Media catalogue design

## Home and details

Kater uses one backdrop renderer on macOS, iOS, iPadOS and tvOS. Apple's [tvOS media catalogue sample](https://developer.apple.com/documentation/swiftui/creating-a-tvos-media-catalog-app-in-swiftui) places a masked standard material over a full-screen image. [Apple TV partners](https://tvpartners.apple.com/support/5259-epic-stage-overview) can deliver separate landscape and portrait artwork. A Jellyfin library can supply only one usable image, so Kater needs to adapt the layout locally.

- Prefer a backdrop, then a still or cover. Keep the hero height independent of the selected image. Fit the full image at the top or trailing edge. Only the soft background may crop.
- Reuse the same decoded image for both layers. The mask starts at the edge of the fitted picture and fades into the picture. Keep the title, controls and status outside the material. The [materials guidelines](https://developer.apple.com/design/human-interface-guidelines/materials) distinguish standard materials for content from Liquid Glass for controls.
- Preserve the system-font title, a readable shadow or shade, and a neutral fallback for missing art. With Reduce Transparency, omit the material and its defocused copy. With Increase Contrast, darken the title area.
- Keep the pager with the playback controls on wide layouts. In compact iOS layouts, put it next to the status above the title to leave the top of a group shot clear. Reserve room for a two-line title so that Play and the pager stay in place as labels change.
- On Home, stop automatic rotation while the hero is offscreen. Respect manual selection, VoiceOver, Reduce Motion and the user's rotation setting. The next image can be prefetched when the hero is visible.

## Browse and focus

Keep the existing lazy horizontal shelves, unclipped focus effects, native buttons, focus sections and system search. Preserve the active title when returning from details. The remote must reach the season selector, episodes and the previous selection without requiring a precise horizontal alignment. See [Focus and selection](https://developer.apple.com/design/human-interface-guidelines/focus-and-selection) and [Designing for tvOS](https://developer.apple.com/design/human-interface-guidelines/designing-for-tvos).

## Next experiments

1. **Adapt shelf spacing to the container.** Try `containerRelativeFrame` for the currently fixed-width TV tiles. Compare the number of visible titles, the alignment of the first and last cards, and focused caption clearance with a long localized title. Keep this independent of artwork dimensions.
2. **Test a scroll transition on Apple TV.** Apple's sample adjusts material opacity as the first row takes focus. Keep one stable backdrop and compare this with the current scrolling header. Try snapping only if a single press reliably reaches the expected row and Back restores focus. Respect Reduce Motion.
3. **Check the cost of the blur on hardware.** Profile rapid paging, poster-only titles and the transition to playback on the oldest supported devices. Check frame time, transient texture memory and duplicate image requests before adding any more background effects.

## Review checklist

Use wide and narrow Mac windows, a portrait phone, a split-view iPad and a TV at viewing distance. On the same build, compare a bright group shot, a dark or saturated image, a dense scene and a portrait-only fallback. Check faces near the top edge, duplicate silhouettes, sudden changes in hero height, text contrast and tap targets. Check the [accessibility settings](https://developer.apple.com/design/human-interface-guidelines/accessibility) individually, including larger text, and follow the [simulator test instructions](SIMULATORS.md) for Home and remote navigation.
