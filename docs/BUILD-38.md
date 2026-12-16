# Build 38 · Live TV navigation

Kater 0.1.0, 16 December 2026. Private, unsigned development build.

## Channel browser

The first screen on Live TV is a list of channels. The featured card stays on Home. On compact screens the group button opens a searchable picker. Larger layouts show a group column beside the list. Mac windows support resizing the group column. Apple TV has separate focus regions for groups and channels. **Guide** and **Channels** share the same selection.

The list gives priority to the channel name, current programme, progress and end time. Wider windows add the next programme. The channel context menu opens details and offers reminders on supported platforms. Tuning is an explicit action. Browsing does not start a preview stream.

A profile can pin provider groups, keep a list of recent successful tunes and return to a saved group and station. Navigation uses stable IDs scoped to the connection. A separate authenticated file stores these choices without rewriting the guide. Temporary sources stay out of the saved ID lists. The platform may evict cached data on Apple TV.

The index treats matching runs of three or more supported decoration characters around a title as a section heading. This rule can misclassify unusually named streams. **Original playlist** restores the raw rows. The source and its URLs remain unchanged.

## Local checks

- The macOS development build and the iOS and tvOS simulator test builds compiled.
- The [Mac navigation check](../scripts/check-guide.swift) opened the real browser in a window, stepped from station 1 to 10,000 and back, returned to the selected station and switched between favourites and a provider group. A failed guide refresh retained the previous schedule with the refreshed station URL.
- Four targeted tests passed for live search, duplicate provider labels, scope isolation, reversible dividers and encrypted preferences.
- Local archive inspection passed for unsigned iOS and tvOS arm64 builds and a universal macOS build. The hybrid candidate includes the local mpv and FFmpeg build. No Apple validation or upload took place.

See [build 39](BUILD-39.md) for provider folders, quality variants, ranked search and additional tests. [Field checks](FIELD-TEST.md) remain open for physical devices.
