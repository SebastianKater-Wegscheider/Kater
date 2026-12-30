# Catalogue and request simulation

**Review open.** Use a local Kater Test build or a debug simulator. The regular release omits the preview, its synthetic entries, the simulator launch argument and all simulated actions. No secret, device sign-in, external catalogue query, service write or music file is involved in this exercise. Library playback continues using its own connection. See the [provider decision](https://github.com/SebastianKater-Wegscheider/Kater/issues/187#issuecomment-8231732541).

## Walkthrough

Start with a connected music profile in Discover. The earlier [library-only view](native/music-iphone-discover.png) stops at Refresh when the library contains no albums. Keep Library selected until the listener chooses Catalogue Preview. Deny or cancel access, then try again. Browse artwork, search for an album, choose a version and cancel the confirmation. Confirm only the desired selection. Check status and return to the same selection. Compare the studio and live recordings independently. Use My Requests to return later. The local simulation retains each decision per library and profile. A new approval is required to reopen music after disconnecting. Reset Simulation clears the fictional library state.

| Task | Linked FigCraft review | Simulator observation |
| --- | --- | --- |
| Discover albums with no listening history | [D008 and D030](https://github.com/SebastianKater-Wegscheider/Kater/blob/5322a4917ca7e1c07a3920bdb852e4201f8e7b06/design/EXPLORE-MUSIC.md) | [iPhone](native/preview-catalogue.png) and [iPad](native/preview-pad.png) with fictional covers, studio and live results |
| Choose the exact recording | [R004 and R024](https://github.com/SebastianKater-Wegscheider/Kater/blob/5322a4917ca7e1c07a3920bdb852e4201f8e7b06/design/REQUEST-PREVIEW.md) | [English confirmation](native/preview-confirm.png), [German live edition](native/preview-live-de.png), [TV primary focus](native/preview-tv.png) |
| Keep the selected season or narrator | [R005 and R023](https://github.com/SebastianKater-Wegscheider/Kater/blob/5322a4917ca7e1c07a3920bdb852e4201f8e7b06/design/REQUEST-PREVIEW.md) | iPhone chose only Season 2, then the [English edition](native/preview-book.png) of The Glass Ferry |
| Resume interrupted storage simulation | [O010 through O014](https://github.com/SebastianKater-Wegscheider/Kater/blob/5322a4917ca7e1c07a3920bdb852e4201f8e7b06/design/MANAGE-MUSIC.md) | [Retry and completion](native/preview-storage.png) after relaunch on iPhone. No local audio is claimed. |

## Simulator findings

- A first iPhone script hit the accessory with the same song title. Target the accessible name including the edition and scroll the full row into view. A system confirmation popover also omitted a visible Cancel action. An alert now gives the exact selection, Simulate Request and Cancel. Returning preserves the other recording and the position in the list.
- On TV the accessory initially received focus before Request. Explicit primary focus, more space between album cards and a two-column detail now keep the artwork, title and choices in view. Back and full status recovery on TV need further testing.
- Search, account access and request status are separate. A local status refresh advances a scripted scenario. It does not check a real import. The preview never offers Play on an unverified result. A simulated playlist uses occurrence identities. The imported list with a missing entry stays read-only. Storage is a state exercise on iPhone, iPad and Mac only.
- Simulated service navigation currently starts with a music profile. A video-only or book-only profile retains its existing navigation. Live service pairing, request reconciliation with actual playback, playlist provider mutations, real offline files, keyboard and VoiceOver review, larger type on all new screens, external service and uncoached use remain open. No hardware evidence is claimed.

Use MobileUITests/CataloguePreviewUITests with the AV-only simulator scheme. The isolated fixture starts with a fresh scope and suppresses persistence. The iPhone and iPad test selects a studio recording, checks cancellation and duplicate prevention, advances pending approval through a library scan, returns and checks the live recording stayed untouched. Full app runs are separate from that isolated fixture. The storage-enabled Swift run reported 331 tests including 27 environment skips and 13 additional display tests with no failures. The English/German catalogue includes 1,312 entries.

Both simulator sizes also passed the German album regression with the system language set to English. Expire the code, retry, search for Night, select Night Windows and choose the unknown response. Check that the only follow-up is a status refresh. Return to the unchanged query. An earlier test targeted a picker by its current value, which is not its accessibility label. A dedicated identifier now targets the picker across languages.
