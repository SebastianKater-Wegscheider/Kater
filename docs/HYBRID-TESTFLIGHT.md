# Full hybrid beta preparation

See [Alpha 1](../ALPHA.md) for the private test scope, release checks and open device work.

Use the [local LGPL project](LGPL-BUILD.md) for this candidate. All three applications must include AVPlayer, the local MPVUI package, the native Libmpv framework and dynamic libsmb2. The explicit AVPlayer-only project in [TESTFLIGHT.md](TESTFLIGHT.md) has a different feature set. Never mix their archives, copy or source companions.

## Local verification

The default archive and internal beta commands require the [reviewed source build](NATIVE-FROM-SOURCE.md). The optional `--lgpl` spelling selects the same profile. The public CI job uses `--av-only` for its separate smoke test because it has no private native artifacts. A missing or changed source build stops hybrid packaging.

Use a clean checkout and the Mac with the pinned MPVUI baseline. Keep each reviewed build in its [fingerprint directory](NATIVE-FROM-SOURCE.md#review-and-archive-the-result) under `.local/from-source` or pass its path with `--source-build` when archiving. The commands below need no Apple account or device.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
python3 scripts/check-licenses.py
python3 scripts/check-privacy.py
python3 scripts/check-relink.py
python3 scripts/check-hybrid.py
python3 scripts/check-native.py
python3 scripts/check-release.py
python3 scripts/testflight.py --jobs 2
# Set ARCHIVE_DIR to the printed directory.
: "${ARCHIVE_DIR:?Archive directory required}"
python3 scripts/testflight.py --verify "$ARCHIVE_DIR"
python3 scripts/internal_beta.py "$ARCHIVE_DIR"
python3 scripts/check-viewing.py --hybrid-archive "$ARCHIVE_DIR"
```

The viewing check runs a synthetic library on the Mac with the selected release framework. It checks MP4 through AVPlayer and MKV through mpv, including seeking, track changes and saved subtitle timing. The standalone `check-viewing.py --lgpl` command uses the older comparison framework. Record the native build fingerprint with every release result.

The archive contains the selected input hashes, source build records, original reference inventory, Rust source and notices, playback report, frozen app source and exact release lock. The verifier checks the framework on every platform against the lock. The internal check also compares the recorded report and debug symbol UUIDs for the app, SMB and Top Shelf. Confirm availability of Libmpv debug symbols separately. Only an explicit local export request on matching signed archives invokes Xcode export. These commands do not upload, invite, provision or install.

For the vendor comparison, run the following separately on the **reference workspace** created by `--prepare-only`. Use a new private audit directory. The first run reads public release data and later runs can use the cache.

```sh
: "${WORK:?Reference workspace required}" "${AUDIT:?Private report directory required}"
mkdir -p "$AUDIT"
python3 scripts/hybrid_evidence.py "$WORK" "$AUDIT/releases" "$AUDIT/evidence.json" --kit "$WORK/LinkKit" --refresh
python3 scripts/hybrid_link_map.py "$WORK/Inputs" "$WORK/LinkKit" "$AUDIT/maps"
```

## Reading the evidence

- The [recipe index](../scripts/lgpl/recipes.json) records public asset IDs and release tags, exact recipe archives, the source positions used for comparison and licence options under review. The [source inventory](../scripts/lgpl/sources.json) also includes tools, examples and possible indirect inputs. A selected licence route still needs a file-level review where licence choices vary.
- The [binary audit](../scripts/hybrid_evidence.py) verifies the recorded release IDs and digests, reads each pinned XCFramework and compares the device library for each architecture with the combined link inputs. Keep the vendor ZIPs, source files and patches private while rights are under review.
- The [link replay](../scripts/hybrid_link_map.py) uses the original library order with separate input archives. A member counts only if it contributes a nonempty symbol in the live part of the map. Compare the executable code and review all other differing sections. Report this as a replay, distinct from an original build log.
- The GitHub tag, source release and recipe can agree even if the vendor compiled a different source tree. Obtain exact build records or replace unconfirmed inputs with fully documented builds. Include the [Unicode data licence](../scripts/lgpl/Unicode-LICENSE.txt) with the materials for this version. Preserve applicable source, modification, attribution and installation information. The [FFmpeg checklist](https://ffmpeg.org/legal.html) and [LGPLv3 section 4](https://spdx.org/licenses/LGPL-3.0-only.html) inform the distribution review.

## Before the first group

Keep a separate record of the tested commit, any changes since that snapshot, the actual account and bundle availability, team and provisioning including the TV app group, signing and version decisions. Repeat validation against the exact signed archives. Confirm [export compliance](https://developer.apple.com/help/app-store-connect/manage-app-information/overview-of-export-compliance/), privacy reports, third-party terms, codec and patent review, and a working version-specific source delivery path before distributing. Test the [4K handoff](SIMULATORS.md#check-the-tvos-transition-from-avplayer-to-mpv) and normal playback with the selected build on real equipment. Use synthetic media for review and keep credentials out of Git.
