# Personal requests in Kater Test

Kater Test can pair one request account with a playback connection in the current profile. The playback connection works on its own. These integrations are for personal development and the simulated checks. Regular release builds omit their sign-in, search and submission paths. See [optional services](OPTIONAL-SERVICES.md) for distribution decisions and [music requests](PERSONAL-MUSIC.md) for DroppedNeedle.

## Connect a service

1. Connect the library you want to play from. For video use a saved Jellyfin account. For books use Audiobookshelf.
2. Open **Sources → Request Services** and choose the matching library and service. Enter the service's HTTPS base address, including any reverse proxy prefix. Use the final address because Kater rejects redirects. Plain HTTP is limited to loopback fixtures.
3. For **Seerr**, use a local Seerr email and password. Kater checks the account and retains its separate session cookie. For **ReadMeABook**, use the personal API token issued by that service. Check the displayed account and server before choosing **Connect**.

The protected login belongs to this profile and playback connection. Kater never forwards a playback credential to a request service. Signing in again with the same account preserves unresolved submissions. Removing the connection clears local access and its journal. The server may retain activity or continue processing a request. Revoke the grant on the service if necessary.

## Find a title

Start in your own library. In Search, choosing the connected service opens its catalogue and sends the selected query. A gap between numbered books can offer the same shortcut from a series. You can also open a paired service in Sources and enter a new query there. Typing in library search and browsing the series alone keep the query away from request services.

- **Film or series.** Check the title, year and type. Choose only the missing seasons you want. Specials have a separate choice. A partially available season opens the individual episodes that the paired Jellyfin user can see. Kater compares provider IDs and never matches a film to a series by name.
- **Audiobook.** Check author, narrator, language, length and abridgement where supplied. Kater requests one recording. If another edition arrives you can inspect it and decide whether to play it. Each edition keeps its own listening position.

Review the account and scope before sending. The service may start processing immediately, including automatic fulfilment or a companion ebook according to its configuration. Only submit material and operations you are authorised to request. Kater sends no server management instructions. If the reply is lost, check **My Requests** or choose **Check Again**. Kater keeps an unresolved attempt in protected storage and never retries the submission automatically.

A server can report completion before the item is visible. Open the request or choose **Check Again** to check the library. Play and Resume use a currently accessible item. A request never starts the player. Sign in again from Request Services if a session expires.

## Development contract and checks

The reference contracts are [Seerr 3.5.2](https://github.com/seerr-team/seerr/blob/v3.5.2/seerr-api.yml) and [ReadMeABook 1.4.0](https://github.com/kikootwo/ReadMeABook/blob/v1.4.0/documentation/backend/services/api-tokens.md). Server configuration, permissions and indexing can vary. The client does not configure acquisition services or store administrator API keys.

The [fixture](../scripts/request_fixture.py) binds to loopback and generates fictional data. Run `python3 scripts/test_request_fixture.py` for service checks. For an integrated run start `python3 scripts/request_fixture.py --port 19809 --status-delay 2 --index-delay 3` and run `KATER_SERVICE_FIXTURES=1 PLAYER_STORAGE_FIXTURES=1 scripts/test.sh -j 4 --filter Personal` in another terminal. Restart the fixture before repeating a submission. [The simulator suite](../Tests/PlayerUITests/ServiceRequestUITests.swift) uses the default fixture port and separate fresh iPhone simulators for the two connections.

The [walkthrough](../design/PERSONAL-REQUESTS.md) covers the path from connection to playback. The checks use synthetic accounts and media. They do not establish the access policy, processing rights or behaviour of a particular live installation.
