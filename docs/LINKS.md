# Local links and Shortcuts

The [link parser](../Sources/MediaCore/MediaLink.swift) accepts a local connection UUID and an item ID. A local link can be copied from a title's **Share Local Link** action. It is specific to the authorised connection on that device. Treat the two identifiers as private. Neither a server URL nor credentials are part of the link.

| URL | Result after opening Kater |
| --- | --- |
| `kater://open/<connection>/<item>` | Display details for a visible title |
| `kater://play/<connection>/<item>` | Confirm playback of the specified film or episode |
| `kater://save/<connection>/<item>` | Confirm adding to the server watchlist. A repeated request leaves a saved title in place. |
| `kater://download/<connection>/<item>` | Review a foreground download on Mac, iPhone or iPad. Server policy and source checks still apply. |

Actions are lowercase. The connection is a UUID. The item is one to 128 ASCII letters, digits, hyphens or underscores. Extra path components, URL parameters, user information, fragments, redirects and callbacks are outside this interface. A link cannot switch profiles, unlock a PIN, replace active playback or connect a new server. Locked profiles ignore incoming links. Opening an unavailable item produces the same result as opening a hidden one.

The [Infuse third-party API](https://support.firecore.com/hc/en-us/articles/215090997-API-for-Third-Party-Apps-Services) provides a reference for the action names. Kater does not accept a queue of arbitrary URLs or send history to callback URLs.

## Reading the current title

On Mac, iPhone and iPad, the **Get Current Kater Title** Shortcuts action is read-only. Enable **Allow Shortcuts to Read the Current Title** under **Sources → Services & Privacy** for an unprotected profile. The intent requires local device authentication. It returns an empty string when disabled, locked, switching profiles, idle, starting playback or running without the active player in memory. Turning the setting off revokes subsequent reads. Nothing listens on a network port. No action exposes a path, server, token, position, queue or history. A shortcut that receives a title can save or forward it. Enable access only for trusted shortcuts.

## Files that contain links

A UTF-8 file up to 8 KiB can contain one HTTP or HTTPS address. Use HTTPS for privacy. A `.strm` file needs a supported video or HLS filename extension. The picker shows the origin for confirmation, then reads the file again to detect changes. A [STRMLNK](https://support.firecore.com/hc/en-us/articles/31568155261207-STRMLNK-Files) opens a destination through the operating system. The operating system may choose a browser. A successful handoff proves neither playback nor position, so it leaves viewing history unchanged. Nested link files and Kater callbacks are rejected. The destination server controls subsequent redirects.

Run [the parser and file tests](../Tests/MediaCoreTests/FileSourceTests.swift) with `scripts/test.sh`. Test Shortcuts discovery, universal-link handoff to an installed provider, user cancellation and malformed destinations in a signed installation.
