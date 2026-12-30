# Local Apple checks

GitHub Actions runs `issue` and `repository` on Linux for every PR. Both must pass. After review, a maintainer runs the same [launcher command](#run-manually) for every PR. The dedicated GitHub App reports `swift` and `archives` on the reviewed commit. Both must pass unless the launcher verifies a documentation-only change. A private run publishes no results.

## Documentation-only pull requests

A README edit with screenshots can proceed while another PR uses the Mac VM. The installed launcher compares the full Git trees of current `main` and the reviewed head, including deletions and both sides of moves. No label, PR description or special command selects this path.

Every changed file must be a regular, non-executable file in the following list.

- `AGENTS.md`, `ALPHA.md`, `CONTRIBUTING.md`, `MANIFESTO.md`, `README.md`, `ROADMAP.md`, `SECURITY.md` or `.github/PULL_REQUEST_TEMPLATE.md`.
- Markdown (`.md`) and preview images (`.png`, `.jpg`, `.jpeg`, `.gif`, `.svg`) under `docs/` or `design/`. [The launcher](../scripts/local_apple_checks.py) accepts names starting with an ASCII letter, digit, hyphen or underscore. Later characters may also include spaces and dots.

Four guides under `docs/` are [source package inputs](../scripts/source_pack.py) and always require builds (`LGPL-BUILD.md`, `HYBRID-TESTFLIGHT.md`, `NATIVE-FROM-SOURCE.md` and `RELINKING.md`).

With `--publish`, verify that the dedicated app reports **both** Apple checks as `skipped` for that head. This records the scope check without reserving the VM, downloading dependencies or building an app. A missing or cancelled check still blocks the merge.

Mixed changes, unknown paths, source package inputs such as `BUILDING.md` and `NOTICE.md`, empty diffs and `--main` runs take the full build path. A failed comparison or stale revision stops the run. Review again against current `main` before retrying.

## Install from a trusted checkout

Use a reviewed copy of the launcher outside any PR worktree. A pull request can change build scripts and tests. Review the entire change, including dependency pins and workflow edits, before choosing its full commit ID. Never run a submitted launcher or copy a PR's files into the installation directory.

Use a Mac with hardware virtualization, enough free space for the [Tart image](https://github.com/cirruslabs/macos-image-templates/pkgs/container/macos-tahoe-xcode) and a disposable copy, 8 guest CPUs, 16 GiB guest RAM, Git and Python 3.11 or newer. The first download is about 71 GB compressed. The virtual disk has a 140 GB logical size. Allow extra space for changes during builds.

Install reviewed copies of [Tart](https://tart.run/quick-start/) and XcodeGen for the current user. This configuration targets Tart 2.43.0 and XcodeGen 2.49.0. The host needs only the public MPVUI archive in the normal SwiftPM cache. Run `swift package resolve --force-resolved-versions` once from trusted main if needed. The launcher checks the ZIP digest and creates new public mirrors for Swift packages and the SMB submodule. Changes to package URLs, pins or the Xcode image require review of the launcher and another offline trial.

```sh
umask 077
ci="$HOME/Library/Application Support/KaterCI"
mkdir -p "$ci/bin"
chmod 700 "$ci"
# Keep the signed Tart app intact and link its executable at "$ci/bin/tart".
xcodegen="$(command -v xcodegen)"
install -m 700 "$xcodegen" "$ci/bin/xcodegen"
mkdir -p "$ci/share/xcodegen"
# Use the matching presets from the same XcodeGen installation.
cp -R "$(dirname "$xcodegen")/../share/xcodegen/SettingPresets" "$ci/share/xcodegen/"
install -m 600 scripts/local_apple_checks.py scripts/kater_check_app.py "$ci/"
python3 scripts/test_local_apple_checks.py
```

After a launcher update merges, reinstall both Python files together from reviewed `main` and rerun the offline tests. An older installation may still build documentation changes.

## Run manually

Run from the private installation. Substitute the current full reviewed commit ID. Review PRs again after a head or base change. Only open `codex/` PRs in this repository that contain the current `main` are eligible. Forks are excluded. There is no webhook listener, scheduled job, shared runner or service. The Mac must be awake and online for preparation and reporting.

```sh
cd "$HOME/Library/Application Support/KaterCI"
python3 -I local_apple_checks.py --main --head "$MAIN_SHA"
python3 -Es local_apple_checks.py --pr "$PR" --head "$HEAD_SHA"
# Publish both conclusions after review, including verified documentation skips
python3 -Es local_apple_checks.py --pr "$PR" --head "$HEAD_SHA" --publish
```

Each build job gets a new clone of the pinned VM. A disconnected socket carries the virtual network adapter. Only guest loopback is needed for fixture tests. No host directory, clipboard, USB device, signing material or reporting token is shared. The launcher attaches a read-only ISO containing the public inputs. It checks for unexpected default routes, checks out the expected commit inside the VM, checks Xcode 27.2 and runs the commands defined in [the launcher](../scripts/local_apple_checks.py). `swift` resolves the pinned packages, checks iOS 15 compatibility, runs Swift and loopback tests, builds the Mac app and checks its signature and the lockfile. `archives` builds unsigned AVPlayer archives for iOS, tvOS and macOS, compares the source and symbols and builds the compact iOS 15 target. No App Store or TestFlight credentials are needed.

Read private logs for skipped fixtures and failures. Treat guest output as untrusted. Keep logs local and never paste them into GitHub. Interrupted, timed out or stale work cannot report success. If a crash leaves an in-progress check, rerun on the reviewed head after recovery. If a VM remains, set `TART_HOME="$HOME/Library/Application Support/KaterCI/tart-data"` in the environment, inspect `tart list` and stop and delete only the identified abandoned `kater-check-` clone. Avoid broad pruning. Logs remain private until the maintainer removes them.

## Reporting and recovery

1. Register a private GitHub App with webhooks disabled. Give it Checks write access and Commit statuses write access for [required check source selection](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/available-rules-for-rulesets#require-status-checks-to-pass-before-merging). Select only Kater when installing. Keep its numeric App ID in `app-id` and its private key in `app.pem`, owned by this user with mode 600 in the private installation. Keep the key outside the repository. No contents write, signing or administration grant is needed by the app.
2. The launcher requests a fresh installation token limited to Checks write for this repository. Only the name, commit and fixed progress or result fields go to GitHub. Verify the app identity and both conclusions on the exact head. A green check from another app with the same name does not count.
3. Keep the expected sources pinned to the dedicated app for `swift` and `archives` and to GitHub Actions for `issue` and `repository`. Keep strict up-to-date checking and the PR review rules. When replacing the app, compare successful runs on a reviewed PR and test interruption before switching the source. Never allow an arbitrary source.
4. A maintainer must review the full diff and prepare a same-repository `codex/` branch from current main for contributions that the launcher cannot check directly. Preserve attribution and link the original review. Only run against the reviewed commit. If the head or main changes, review the new combination and run again.
5. If the Mac is unavailable, wait for a verified run. For rollback, restore the hosted Apple jobs from the parent of the migration in a reviewed change, restore the matching workflow tests and confirm both hosted results before switching those two required sources back. Keep the app available until rollback is complete. Rotate a lost or exposed key in GitHub immediately. Local builds do not grant release approval.
