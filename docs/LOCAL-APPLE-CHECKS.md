# Local Apple checks

The maintainer can run `swift` and `archives` on demand on Apple silicon. GitHub still runs `issue` and `repository`. During validation the hosted Apple jobs remain required too. A private run does not satisfy a GitHub requirement.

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

## Run manually

Run from the private installation. Substitute the current full reviewed commit ID. Review PRs again after a head or base change. Only open `codex/` PRs in this repository that contain the current `main` are eligible. Forks are excluded. There is no webhook listener, scheduled job, shared runner or service. The Mac must be awake and online for preparation and reporting.

```sh
cd "$HOME/Library/Application Support/KaterCI"
python3 -I local_apple_checks.py --main --head "$MAIN_SHA"
python3 local_apple_checks.py --pr "$PR" --head "$HEAD_SHA"
```

Each job gets a new clone of the pinned VM. A disconnected socket carries the virtual network adapter. Only guest loopback is needed for fixture tests. No host directory, clipboard, USB device, signing material or reporting token is shared. The launcher attaches a read-only ISO containing the public inputs. It checks for unexpected default routes, checks out the expected commit inside the VM, checks Xcode 27.2 and runs the same commands as [Checks](../.github/workflows/checks.yml). Archives use the unsigned AVPlayer path. Mac signature verification concerns the locally built app. No App Store or TestFlight credentials are needed.

Read private logs for skipped fixtures and failures. Treat guest output as untrusted. Keep logs local and never paste them into GitHub. Interrupted, timed out or stale work cannot report success. If a crash leaves an in-progress check, rerun on the reviewed head after recovery. If a VM remains, set `TART_HOME="$HOME/Library/Application Support/KaterCI/tart-data"` in the environment, inspect `tart list` and stop and delete only the identified abandoned `kater-check-` clone. Avoid broad pruning. Logs remain private until the maintainer removes them.

## Report and switch the required source

1. Register a private GitHub App with webhooks disabled. Give it Checks write access and Commit statuses write access for [required check source selection](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/available-rules-for-rulesets#require-status-checks-to-pass-before-merging). Select only Kater when installing. Keep its numeric App ID in `app-id` and its private key in `app.pem`, owned by this user with mode 600 in the private installation. Keep the key outside the repository. No contents write, signing or administration grant is needed by the app.
2. Run the private trial first. For a reviewed current PR, repeat with `python3 local_apple_checks.py --pr "$PR" --head "$HEAD_SHA" --publish`. A fresh installation token is limited to Checks write on this repository. Only the check name, commit and a fixed result summary are sent. Verify the source App ID and both conclusions on the exact head. Exercise interruption and verify that an interrupted check cannot pass. Preserve the hosted requirements until the comparison is complete.
3. An administrator can then switch only the expected source of `swift` and `archives` to that App. Keep strict up-to-date checking, PR review rules and the GitHub Actions source for `issue` and `repository`. Never allow an arbitrary source. Verify the effective rules and another real PR before retiring the hosted Apple jobs in a reviewed change. Update the command parity test at the same time.
4. If the Mac is unavailable, wait for a verified run. For rollback, restore the hosted jobs first, verify results and restore their source restriction before uninstalling the app. Rotate a lost or exposed key in GitHub immediately. Local builds do not grant release approval.
