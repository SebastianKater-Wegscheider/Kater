# Contributing to Kater

A useful first contribution can be a failing test, a more precise translation or a report showing where someone lost their place in the player. A private media server, a signing certificate and the original design files are all optional.

For sensitive findings, follow [Security](SECURITY.md). For a public issue, use fictional titles and remove account information, server addresses, playlist links and identifiers. Describe the starting screen, the action, the result and the expected behaviour. Include the device family, OS, Kater version and playback engine where relevant.

## From an issue to a pull request

Search [open and closed issues](https://github.com/SebastianKater-Wegscheider/Kater/issues?q=is%3Aissue) before making a change. [Open an issue](https://github.com/SebastianKater-Wegscheider/Kater/issues/new/choose) if the task is new. Describe the goal and a way to verify it. Use one issue for related fixes and tests. Propose independent improvements separately. We maintain project records in English and welcome reports in German too.

The [work board](ROADMAP.md#work-board) tracks progress. Start a short branch from current `main`, for example `123-restore-tv-focus`. For visible changes, complete the [design review](#design-without-the-private-prototypes) before coding. Open a focused draft PR with a descriptive title and a line such as `Closes #123`. Use `Refs #123` for a partial change. Replace the example number with a Kater issue number. The `issue` check verifies the link.

Describe how to test the change and include one sentence for the release notes. Maintainers label the PR and squash it once verification and required checks pass. An issue can close before the fix reaches a device. We track availability in the issue and the [release notes](docs/RELEASING.md).

## Media and rights

Use generated or independently cleared test material. For new assets, record the creator, source, permission, scope and required notices. Keep private evidence outside Git. Only propose integrations that respect provider access, copy permissions, regional controls and concurrent stream limits. Leave working playlists, seller referrals and access credentials out of issues and patches. [Report rights concerns privately](https://player.kater.cloud/support.html).

## First build

Use a Mac with full Xcode. The verified toolchain is Xcode 27.2, Swift 6.4.2, XcodeGen 2.49 and Python 3. If necessary, point the current shell at Xcode with `export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`. Run commands from the root of your checkout.

### Explore the app without an account

Install XcodeGen with `brew install xcodegen` if needed. Generate the AVPlayer project.

```sh
xcodegen generate --spec testflight.yml
open KaterTestFlight.xcodeproj
```

Choose `KaterMobile` on an iPhone or iPad simulator, `KaterTV` on a tvOS simulator, or `KaterMac` on My Mac. The AVPlayer project has no remote package dependencies and omits mpv and SMB. For a populated channel list, add `--lineup-fixture` to the scheme’s Run arguments in Debug on a simulator or Mac. Use `--live-tab` on a simulator to open Live TV directly. This local sample is for browsing. Remove the arguments for regular setup.

### Play two demo channels locally

Use the AVPlayer project on My Mac or a simulator. Remove any sample launch arguments first. You need Python 3, FFmpeg and ffprobe on the Mac. From the repository root, run the following in a terminal.

```sh
python3 scripts/review-media.py
python3 -m http.server 18840 --bind 127.0.0.1 --directory .local/testflight/review-media/TV
```

Choose **Set Up Live TV → M3U playlist**. Enter `http://127.0.0.1:18840/channels.m3u` and connect for this session. Open **Live TV**, play Kater Lab 1, switch to Kater Lab 2 and check the guide. Both channels are finite, synthetic 150-second samples with a quiet tone. They finish even if the schedule shows a longer programme. Stop the server with Control-C. Regenerate the samples to refresh an old guide.

This example serves only the generated TV directory to this Mac. A physical phone’s loopback address points to the phone itself. Use a separate authorised HTTPS source on real devices. See the [demo notes](docs/TESTFLIGHT.md#prepare-a-demo-for-apple) for the optional Jellyfin episodes.

### Work on playback or storage

The [development project](project.yml) includes mpv and SMB. Its first build downloads the dependencies in [Package.resolved](Package.resolved). Keep the [GPL development build](docs/PLAYER-LICENSES.md) local.

```sh
scripts/test.sh
scripts/build-mac.sh release
open .local/Kater.app
```

For the development schemes in Xcode, run `xcodegen generate --spec project.yml` and open `Kater.xcodeproj`. Edit the project specifications and regenerate the project. Generated projects, local media and build output stay out of Git.

## Design without the private prototypes

Start with the [public design guide](design/README.md), [task list](design/FEATURE-JOURNEYS.md#tasks-and-acceptance-criteria) and [native comparisons](design/FEATURE-JOURNEYS.md#native-comparisons). The [design requirements](AGENTS.md) apply to interface changes. Tests, internal changes with no visible effect and documentation can skip the prototype.

1. Reproduce the task with fictional data. Capture the starting point. Explain the first action, the expected result and the route back. For a proposal, a written walkthrough or an annotated screenshot is enough to start the discussion.
2. For a new flow, create a small, independent linked FigCraft file locally using your own permitted resources. Walk through success, cancellation, failure and recovery before implementation. If you have no FigCraft access, open the design proposal first. A maintainer can complete the prototype step and share the frame references and permitted previews. Existing verified frames can cover a restoration exactly as described in the design requirements.
3. Include a short review note under `design/` and link it from the [design index](design/README.md). Provide frame references, approved flattened previews, observed results and missing checks. Keep editable files and Apple libraries private. Use fresh app captures when preview rights are uncertain.
4. Repeat the walkthrough in the app. Check English and German, large text, light and dark appearance, accessibility and navigation on affected devices. For Apple TV, include focus and Back. Distinguish simulator and hardware evidence. Ask for help with unavailable hardware and leave those checks open.

## Before opening a pull request

Every PR needs passing `issue` and `repository` checks from GitHub Actions. After reviewing the full diff against current `main`, a maintainer runs the [trusted Apple launcher](docs/LOCAL-APPLE-CHECKS.md#documentation-only-pull-requests) on the exact head. For a documentation-only change such as a README edit with screenshots, the dedicated GitHub App reports both `swift` and `archives` as `skipped`. All other changes require both Apple builds to pass. Repeat the review and checks when the head or `main` changes.

- Keep changes focused. Explain what changed for the viewer and how to reproduce the original problem. Add a regression test when possible.
- Run `python3 scripts/check-docs.py` and `python3 scripts/check-localizations.py`. Stage new documentation and assets first so the link check can see them. For UI work, follow the [full language and device checks](AGENTS.md#3-verify-the-running-app-before-marking-the-feature-complete).
- Run `scripts/test.sh` for Swift changes. Tests needing dedicated fixtures may skip. List the skipped checks, affected platforms and any failures. Use the [simulator guide](docs/SIMULATORS.md) for a full playback task.
- To run the unsigned AVPlayer checks used by `archives`, use `python3 scripts/testflight.py --av-only` and follow the [verification steps](docs/TESTFLIGHT.md#local-preparation-without-an-apple-team). The default command builds a [full hybrid candidate](docs/HYBRID-TESTFLIGHT.md) and requires the reviewed native libraries.
- Review `git diff --cached`, including new files, image metadata and your commit identity. Choose a [private commit email](https://docs.github.com/en/account-and-profile/how-tos/email-preferences/setting-your-commit-email-address) before committing if needed.
- Submit work you have permission to share under the [project licence](LICENSE). Keep third-party notices intact and identify any new dependencies, their sources, licences and effect on distribution.
