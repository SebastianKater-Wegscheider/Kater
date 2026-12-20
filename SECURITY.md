# Reporting a security issue

Kater is in development. Security fixes target the current source on the default branch. Older snapshots have no separate maintenance stream.

## Private reports

On the project’s GitHub page, open **Security → Report a vulnerability** and send a [private report](https://docs.github.com/en/code-security/security-advisories/guidance-on-reporting-and-writing-information-about-vulnerabilities/privately-reporting-a-security-vulnerability). If the button is unavailable, use [private support](https://player.kater.cloud/support.html) to request a confidential channel. Include only that request. Keep the affected feature, reproduction steps and evidence private until a confidential channel is available.

Include the app version or commit, operating system, affected component, expected behaviour, impact and the shortest reproduction you can provide with a test account or synthetic file. Mention whether the issue occurs with AVPlayer, mpv or both. A minimal, redacted sample is usually enough.

Never send passwords, account tokens, personal libraries, real playlists, signed URLs, private keys or complete device logs. If a credential was exposed, [revoke or rotate it at the provider](https://docs.github.com/en/code-security/secret-scanning/working-with-secret-scanning-and-push-protection/remediating-a-leaked-secret) before sharing a report. Deleting a public message alone cannot invalidate a copied credential.

## What to report

Examples include credentials appearing in an export, one household profile opening another profile’s files, a connection sending authorisation to the wrong server or a download escaping the selected folder. Use a regular issue for playback and layout problems that carry no security risk.

For a proposed fix, describe the affected versions, add a regression test using fictional data and coordinate public disclosure with the maintainer. Check the [privacy notes](docs/PRIVACY.md) for what may appear in a shared playback report.
