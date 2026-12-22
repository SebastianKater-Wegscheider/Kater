# Set up Kater on another device

**Design proposal · [#16](https://github.com/SebastianKater-Wegscheider/Kater/issues/16) · [Roadmap F1 and F2](../ROADMAP.md#f-sync-and-services)**

> Apple template elements must stay inside UI mock-ups for eligible Apple platforms. Do not extract, reuse or redistribute individual elements. Keep this notice with the previews. See [design sources and limits](README.md#design-sources-and-limits).

Robin has a film library called Nord and twelve favourite channels on Panorama. On a new Apple TV, the goal is to watch an episode while the TV provider still needs a login. On a Mac already in use, the goal is to bring over three additional channels without losing nine existing favourites or replacing a deliberate audio choice.

**Show the benefit before asking someone to turn on sync.** Show what will arrive, what will stay local and which sources need attention. Only ask about differences that change the outcome. A working source should be playable as soon as its sign-in succeeds. Ordinary setup and playback remain available with sync off.

<p>
  <a href="previews/icloud-phone-start.png"><img src="previews/icloud-phone-start.png" width="31%" alt="Manual sources followed by optional setup from iCloud"></a>
  <a href="previews/icloud-phone-review.png"><img src="previews/icloud-phone-review.png" width="31%" alt="Preview for Robin with two sources, twelve channels and eight saved titles"></a>
  <a href="previews/icloud-phone-ready.png"><img src="previews/icloud-phone-ready.png" width="31%" alt="Watch now from Nord or sign in to Panorama"></a>
</p>

## Entry and return

| Platform | Starting point today | Proposed behaviour |
| --- | --- | --- |
| iPhone | [First source](native/iphone-first-source.png) and the [settings form](../Sources/MediaPlayer/SourcesView.swift) | Keep the three manual choices. Add **Set Up from iCloud** at the end. In Sources put **iCloud** beneath Profiles. Push the review in the same navigation stack. Back preserves the calling row and discards an unconfirmed draft. |
| iPad | [Earlier setup](native/ipad-listening-setup.png) and [shared setup](../Sources/MediaPlayer/Navigation.swift) | Show the selected section beside a readable detail column. Compact widths follow the phone route. Keep the draft and selection through resizing. |
| Mac | [Manage Sources](../Sources/MediaPlayer/Navigation.swift) opens the shared form. An isolated SwiftUI capture of the original form at `3a08f07` showed Profiles followed by Playback. | Insert iCloud after Profiles and expose the same selection in the wide settings sidebar. Tab through choices, Space toggles, Return activates the default, Escape cancels. Restore the initiating row and window. |
| Apple TV | [Earlier welcome](native/tv-first-run.png), [settings](native/tv-settings-43.png) and [current source choices](../Sources/MediaPlayer/TVWelcome.swift) | Offer one optional setup row, keep provider sign-in on the TV and use a two-column review. Put focus on the next safe action. Back returns one level. Never focus Delete by default or reveal protected history. |

CarPlay has no setup or account management task. A background change must not interrupt listening. The wide studies show only the navigation context needed for this task. Existing provider pickers, playback and unrelated settings are represented at their boundaries.

## Walk the proposal

Open the private `design/iCloud Sync.figcraft` (German) or `design/iCloud Sync EN.figcraft` (English). In FigCraft Present choose the iPhone, iPad, Mac or TV page. The same numbers work on all four. Click a control or press Return for the illustrated primary action. Escape follows the proposed Back path. On waiting frames Return simulates a successful external response. The letters below inject other outcomes. No account, password or service is required.

| Frame | Try this in Present | Expected outcome |
| --- | --- | --- |
| **16** · First device | Open iCloud → 17 → 18. Press Return for 67. Change any of the three categories. Deselect all, then select one and confirm. | With nothing selected there is no upload action. A summary names only the chosen categories. Cancelling leaves sync off. |
| **00** · New device | Choose iCloud → 02 → Return → 04. Inspect 06 and return. Confirm → 05 → Nord → 07 → Return → 08. Choose Watch Now → 48 → 79 and go back. Reconnect Panorama via 09. | Preview leaves local and iCloud data unchanged. Nord can play without Panorama. Home 10 opens Field One in one action and Back returns to the channel. Try Panorama first through 46 and 78. |
| **02** · Exceptions | Use E for no data, O for offline, P for several profiles or L for a protected profile. On 104 use F to deny approval. On 07 use F for an expired code and request a replacement. | Manual setup and retry stay visible. A protected profile reveals no title before authorisation. An expired code changes on retry. |
| **26** · Existing library | From 18 use C or start at 26. Inspect the combined counts. In 27 choose either language, then change it again or cancel before applying. | Nine local stars plus three new ones make twelve. Two new titles join six existing ones. Only the conflicting preference requires a choice. |
| **20** · Daily use | Inspect sources in 41, use M for an ambiguous account or open 76 directly. Try the wrong account. Open Manage Selection → 53, toggle file progress and save. Try 42 with F for missing access. | Ambiguous identities need review. Show counts without restricted titles. Saving a category choice keeps local copies. |
| **20** · Interrupted sync | Use O for offline, Q for full storage, A for a changed Apple Account. From 21 keep watching through 54 and 83. Retry via 23. On 34 use A for a different account. | Show two pending changes separately from the last successful time. Retain the queue for its original profile. No upload under a new account. No forced screen change or seek. |
| **35** · Same file | Compare SMB with the longer WebDAV cut (40) and unavailable NFS folder (43). In 36 choose 06:10 or 18:42, or decide later. Play the chosen edition and return. | Preserve an intentional rewind. Only a confirmed choice travels to the other device. Preserve both times when deferred and keep different edits separate. |
| **20** · Stop and delete | Open 22. Cancel a local stop in 29. Inspect 30 separately. Cancel once, then simulate deletion in 31. Use F for an unknown result, check 58, then F or Return. | Local stop affects one device. Removing Robin’s iCloud copy ends sync for the linked profile everywhere. Keep local copies. Show success only after acknowledgement. |

[First device on Mac](previews/icloud-mac-select.png) · [Existing choices on iPad](previews/icloud-ipad-compare.png) · [Offline on iPhone](previews/icloud-phone-pending.png) · [Separate deletion confirmation](previews/icloud-phone-delete.png)

![Apple TV comparison of the two saved positions for the theatrical cut](previews/icloud-tv-position.png)

## Implementation boundaries

| Implementation issue | What crosses devices | What stays local or requires another choice |
| --- | --- | --- |
| [Profile and account #17](https://github.com/SebastianKater-Wegscheider/Kater/issues/17) | Explicitly enabled categories for one linked profile. Track successful, pending and removed records separately. | No automatic association by profile name. Suspend on account change. An offline peer must recognise removal before it can upload again. The illustrated protected-profile approval requires a verified mechanism. If unavailable, keep the profile locked. |
| [Source setup #18](https://github.com/SebastianKater-Wegscheider/Kater/issues/18) | Reviewed, minimal connection references for remembered sources only. | Reauthenticate on the device. Never upload passwords, PINs, session data, protected links, local bookmarks, files or downloads. Review the [configuration snapshot](../Sources/MediaCore/ConfigurationSnapshot.swift) field by field before transport. It can contain a Jellyfin address and user identifier. |
| [Preferences #19](https://github.com/SebastianKater-Wegscheider/Kater/issues/19) | Home order, search scope, preferred audio and captions, autoplay. | Preserve device layout, app language, player, routes, accessibility and explicit title overrides. |
| [Live TV #20](https://github.com/SebastianKater-Wegscheider/Kater/issues/20) | Stars, group names, pins, order and visibility on matched providers. | Keep guide data and recent tuning local. A delayed refresh cannot restore a removed star. |
| [Library #21](https://github.com/SebastianKater-Wegscheider/Kater/issues/21) | Saved titles, collections and confirmed matches. | Preserve manual separation, editions and missing items. Never infer identity from a title alone. |
| [File progress #22](https://github.com/SebastianKater-Wegscheider/Kater/issues/22) | Separately enabled progress on a confirmed matching file. | Authorise locations locally. Server media and Audiobookshelf retain their own progress rules. Download reconciliation remains a separate [offline task](https://github.com/SebastianKater-Wegscheider/Kater/issues/11). |

Use native grouped forms, navigation, toggles, progress indicators, confirmation dialogs and the system focus engine. The blue cloud, symbol tiles, drawings, time bars and focus fills stand in for system symbols, artwork and native controls. There is no custom input gesture. Announce a row’s label, value, state and action together. For instance, read the edition, position and originating device before offering a resume action. At large sizes let hints wrap, stack columns and allow scrolling. Keep contrast and status text independent of colour, avoid automatic motion and announce completion once without moving focus.

| English | Deutsch |
| --- | --- |
| Set Up from iCloud | Aus iCloud einrichten |
| Turn On Sync | Sync aktivieren |
| Watch Now | Jetzt schauen |
| Changes Pending | Änderungen warten |
| Decide Later | Später entscheiden |
| Stop on This Device | Auf diesem Gerät stoppen |
| Delete from iCloud | Aus iCloud löschen |

## Evidence and open review

The two editable studies use the local iOS and iPadOS 27 and macOS 27 libraries and an original TV focus study. Each language contains 130 frames per platform. FigCraft CLI 0.20.0 opened the endpoints of every link in Present. Each document has 520 reachable frames and 2,934 interactions, including keyboard events. The graph check also required a route back to a starting point. The examples use fictional data and fixed snapshots. Returning to a different scenario can reset the example data.

An early walkthrough trapped the settings-only path in manual setup. Return at frame 81 now simulates provider completion and returns to Sources. The revised position comparison shows both times equally, with a secondary deferral action. A pending removal has its own recovery path. File progress starts off. The baseline Mac capture and the linked earlier app views describe the existing entry points only.

**Implementation review remains open.** The original design PR contained mock-ups only. See the development walkthrough below for the implementation and its limits. Before enabling sync, run the linked issues on signed devices with separate test profiles and Apple Accounts. Compare the native screens with these frames, test real sign-in, offline replay, deletion and account changes, and record the first wrong turn in an uncoached trial. Check compact and wide layouts, both appearances, large text, high contrast, VoiceOver order, reduced motion, keyboard and remote focus in both directions. Verify the app language opposite the device language in both directions, extract strings and check the English and German catalogue. Hardware results below are limited to development signing and the stated data checks. No uncoached trial has taken place.

## Development walkthrough for #17–22

Before editing SwiftUI, replayed both local documents in Present. All 5,868 endpoint opens per language succeeded. Rechecked 15 paths per platform and language, including returns, toggles, cancellation and deletion focus. The entry points above and the isolated Mac Sources form are the baseline. Use 16 → 17 → 18 → 67 for consent, 20 → 22 → 29–33 and 58 for management, 00 → 02 → 04 → 05 → 08 for first use, 26–28 for conflicts, 10 and 21 for Live TV, 42 for missing items and 35–40 for file progress.

The first check reads only. A second device requires explicit pairing. Keep protected profiles closed at 104 until an independent authorisation mechanism is verified. Use the existing provider sign-in screens, native navigation and grouped controls. Keep the experiment in a separate development build while the signed two-device gate is open. CarPlay retains playback only.

### Data and recovery review

Generate the separate project with `xcodegen generate --spec icloud-development.yml`. Only those development app targets enable the real CloudKit adapter. The test apps share a provisioned development container. The extension, standard builds and release configuration have no new entitlements. No production schema has been deployed. Do not enable a distribution build while signed verification is outstanding.

The first check fetches the private directory for this Apple Account. Each link reserves an opaque cloud profile ID for one local profile. The local vault seals the reservation, selected categories, folder bindings, last success, acknowledged values and pending removal intent. The current library supplies unsent edits across restarts. A foreground check runs every 30 seconds while linked and idle. Sync Now retries explicitly. A sign-out or account change suspends the association. When the service is unavailable, the app keeps pending changes. No background delivery, push subscription or guaranteed latency is assumed.

| Review | Data crossing devices | Failure behaviour |
| --- | --- | --- |
| #17 | Profile name, opaque IDs, category records, originating device family, time and revision. | Each save checks the owner, local profile, reviewed revision and CloudKit change tag. Missing linked profiles cannot be recreated on reconnect. An interrupted first creation can retry its original ID only at the same revision. Removal drops the profile from the directory in one write. |
| #18 | Provider type and a profile-specific fingerprint of the importer's account and guide identity. | Unauthenticated, temporary and revoked connections cannot match. A remembered sign-in must resolve locally. Duplicate identities require a choice. Exact-link matching can require another setup after a playlist URL or guide changes. |
| #19 | Five explicit settings from the preference allowlist. | Local and incoming choices remain separate until resolved. A reset is a deletion. Device settings and title overrides stay outside the allowlist. |
| #20 | Station keys, group references, pins, visibility, labels and per-provider order. | Missing groups and stations defer their updates. Per-item deletions survive a provider refresh. Guide contents and tuning history stay local. |
| #21 | Account-scoped title references, correction IDs, ordered group membership, group names and filter criteria. | A saved-title override survives a provider refresh without calling a server mutation. Inaccessible items remain unresolved. A changed server item ID requires review. |
| #22 | A random folder reference and profile-specific tokens derived from the existing FileIndex content fingerprint. | Only a manually bound local location can resolve progress. Linked streams and offline copies are excluded. Both positions remain available until a conflict is resolved. Completion uses the player's existing zero-position convention. |

The initial transport uses a single private record and a conservative 900,000-byte payload limit. Oversized updates stop with a local explanation. Profile removal frees that profile's data. Individual deletion records are retained to recognise stale peers. Large libraries, request throttling, cross-device privacy after a PIN change and tvOS cache eviction need signed-device evaluation. There is no remote PIN approval. Never use a protected profile in this trial.

### Reproduce the review

1. Run `scripts/test.sh --filter CloudSyncTests`. The cases use two logical installations, separate profiles and temporary files. They cover isolation, repeated delivery, stale revisions, source fingerprints, a language conflict and reset, Live TV removal, a rescan with a missing edition, and file progress at 18:42 and 06:10. The file test runs on Mac.
2. On disposable simulators run `CloudUITests/testReviewAndCancel` with the MobileUITests or TVUITests target. The test uses an in-memory service, a fictional profile and opposing app and system languages. Verify that cancelling returns to the profile choice without a link.
3. For the signed test, use two devices and two fictional profiles. Confirm read-only preview, cancel, then link one profile. Repeat the FigCraft paths above in both directions. Interrupt sign-in, disconnect a source, exhaust storage, switch accounts, remove the cloud copy with the other device offline and reconnect it. Verify the untouched second profile and local playback after each interruption. Record the first uncoached wrong turn.

### Native comparison and outstanding checks

**Contrast review for #17 and #19.** Replayed both local FigCraft files in Present, including the review at 67 and the return to 18. On the iPhone 17e simulator with Dark Mode, Increase Contrast and Accessibility Large text, both actions were reachable. The white label on the lighter blue Turn On Sync button measured only 1.89 to 1 after converting the capture to sRGB. Keep the system button, focus behaviour and placement. Use a dark label on the lightened blue fill and check the same treatment on Check iCloud and Watch Now.

In the language choice at 26 → 27, compare both audio settings before choosing, changing the choice or cancelling. On the iPad simulator, the first-use sheet stayed dark on a light system. The blue local choice measured 4.22 to 1 against its row and the accessibility audit flagged it. Use primary text for both choices on iOS and iPadOS, retaining the native accent on the selection symbols and the existing return path. Check the scrolled form with large text.

| FigCraft task | Native check | Observation |
| --- | --- | --- |
| 16–18 · Sources | [Mac settings](native/icloud-mac-sources.png) | The original form went from Profiles straight to Playback. The new form inserts the iCloud row between them. |
| 67 and 26 · Review | [Mac proposal](previews/icloud-mac-select.png) · [Mac form](native/icloud-mac-selection.png) · [iPad simulator](native/icloud-ipad-selection.png) | The first compact run put confirmation below the visible list. Confirmation and cancellation now stay at the bottom of the sheet, or alongside the list on TV. The native form scrolls to the specific settings and uses the existing modal context on iPad. |
| 21, 29–33 and 58 · Recovery | [Mac pending removal](native/icloud-mac-pending.png) | The isolated Mac run verified zero preview writes, consent, full storage with a pending edit, recovery, offline removal and retry, preservation of local settings, stop, explicit relinking and suspension on account change. |

The initial Mac UI checks used a separate SwiftUI host linked against the app, isolated defaults, a test vault and an in-memory service. Inactive windows dim the native tint. The [iPhone 17e](native/icloud-phone-selection.png) and iPad mini simulators ran the actual first-use, check, review and cancel route in German with an English system. Both passed after anchoring the actions. On [Apple TV](native/icloud-tv-selection.png), the original sheet clipped the two columns. A full-screen presentation now fits the summary, choices and both language values. The remote selected the default profile and returned to the profile choice with Back. The app ran in English with a German system. These initial UI checks used fictional data and no live services. The first compact failure was observed in automation. The follow-up below covers specific keyboard and remote paths. The complete matrix remains open.

To repeat the two-client integration check on Mac, use the commands below. The probe creates two separate test vaults and an in-memory service. It verifies a preview without writes, a pending offline edit, an explicit conflict decision, duplicate delivery and removal before a disconnected peer can upload. This is simulated evidence only.

```sh
scripts/compile-check.sh debug Sources/MediaPlayer/Library.swift Sources/MediaPlayer/Playback.swift scripts/check-icloud.swift -o .local/CheckCloud
.local/CheckCloud
```

### Follow-up on development hardware

The development container is now associated with the main app, the separate Mac app and the existing phone test app. Development signing probes on macOS, iOS and tvOS and a signed build of Kater Test on iPhone verified the container ID, development environment and embedded profiles. The TV app group remains present. Top Shelf has no iCloud entitlement. Renewal of the managed App Store profiles is still unverified. No production schema or release was deployed.

The signed Mac probe used the app's cloud session, a fresh vault and a randomly named private development record. A quota error left the audio preference pending without recording a successful sync. Reopening the vault and retrying kept the edit and the previous cloud state intact. The two-device run stopped before the first write could complete. Cleanup verified the isolated test record was absent. Successful transfer, isolation of a second profile on hardware, live account changes and the native quota alert still need verification.

In an independent two-process check, a second library obtained a preference before connecting to the loopback Jellyfin server. Temporary sign-in did not match. Remembered sign-in resolved four fictional titles once, with no server address, username, credential or local connection ID in the simulated payload. After a process restart, two attempts delivered the pending edit once. A pending removal survived reopening and a successful retry preserved the local preference. The twelve focused Swift tests passed, including Quick Connect, expired-session recovery and playback. The iPad simulator also requested and cancelled a Quick Connect code.

The isolated Mac review accepted Escape without a write and Return with one write. On the TV simulator the remote moved from confirmation to cancellation and back. Menu returned to the profile picker. The iPhone 17e test with Accessibility Large text originally stopped at the German profile section. Only the heading was visible. The test now scrolls to the first profile when the row has not loaded. The iPad audit no longer flagged the upload count after switching it to primary text. The primary button measured 5.67 to 1 in the dark iPad sheet with XXXL text. Contrast and clipping reports for the toolbar, a language choice and partially visible rows still require review. Keep VoiceOver, Reduce Motion, physical playback, the full language matrix and an uncoached walkthrough open. See [the draft verification record](https://github.com/SebastianKater-Wegscheider/Kater/pull/28) for subsequent runs.
