# Full hybrid beta preparation

Use the [local LGPL project](LGPL-BUILD.md) for this candidate. All three applications must include AVPlayer, the local MPVUI package, the native Libmpv framework and dynamic libsmb2. The standard project in [TESTFLIGHT.md](TESTFLIGHT.md) has a different feature set. Never mix their archives, copy or source companions.

## Local verification

Run the following checks on the Mac that built the local MPVUI candidate. They require no Apple account or device. Use a clean, private revision for a versioned source companion. Keep any unrelated work in place. The archive command prints the selected folder and defaults to unsigned archives. Save the audit output outside the checkout or under an ignored directory.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
python3 scripts/check-licenses.py
python3 scripts/check-privacy.py
python3 scripts/check-relink.py
python3 scripts/check-hybrid.py
python3 scripts/testflight.py --lgpl --jobs 2
```

Set `ARCHIVE_DIR` to the printed directory and `AUDIT` to a new private directory. Use an existing verified private link kit only if its 114 checksums match this build. The [kit procedure](LGPL-BUILD.md#rebuild-two-support-libraries-and-compare-playback) creates one. The first provenance run reads public release metadata and tags from GitHub. Repeat without `--refresh` to use that saved evidence offline.

```sh
: "${ARCHIVE_DIR:?Archive directory required}" "${AUDIT:?Private report directory required}" "${KIT:?Private link kit required}"
mkdir -p "$AUDIT"
python3 scripts/testflight.py --lgpl --verify "$ARCHIVE_DIR"
python3 scripts/internal_beta.py --lgpl "$ARCHIVE_DIR"
python3 scripts/hybrid_evidence.py "$ARCHIVE_DIR" "$AUDIT/releases" "$AUDIT/evidence.json" --kit "$KIT" --refresh
python3 scripts/hybrid_link_map.py "$ARCHIVE_DIR/Inputs" "$KIT" "$AUDIT/maps"
```

The archive checks cover device families, identity, version, architecture, Top Shelf, asset catalogues, privacy declarations, dynamic library references, native build settings and licences. The second pass checks the source companion and UUIDs in the app, SMB and Top Shelf debug symbols. The prebuilt Libmpv framework has its own UUID check. Confirm the availability of its debug symbols separately. Only an explicit local export request on matching signed archives invokes Xcode export. These commands do not upload, invite, provision or install.

For the private comparison build, [compile all 19 support components from source](NATIVE-FROM-SOURCE.md). Keep the new framework and its records in a separate directory.

## Reading the evidence

- The [recipe index](../scripts/lgpl/recipes.json) records public asset IDs and release tags, exact recipe archives, the source positions used for comparison and licence options under review. The [source inventory](../scripts/lgpl/sources.json) also includes tools, examples and possible indirect inputs. A selected licence route still needs a file-level review where licence choices vary.
- The [binary audit](../scripts/hybrid_evidence.py) verifies the recorded release IDs and digests, reads each pinned XCFramework and compares the device library for each architecture with the combined link inputs. Keep the vendor ZIPs, source files and patches private while rights are under review.
- The [link replay](../scripts/hybrid_link_map.py) uses the original library order with separate input archives. A member counts only if it contributes a nonempty symbol in the live part of the map. Compare the executable code and review all other differing sections. Report this as a replay, distinct from an original build log.
- The GitHub tag, source release and recipe can agree even if the vendor compiled a different source tree. Obtain exact build records or replace unconfirmed inputs with fully documented builds. Include the [Unicode data licence](../scripts/lgpl/Unicode-LICENSE.txt) with the materials for this version. Preserve applicable source, modification, attribution and installation information. The [FFmpeg checklist](https://ffmpeg.org/legal.html) and [LGPLv3 section 4](https://spdx.org/licenses/LGPL-3.0-only.html) inform the distribution review.

## Before the first group

Keep a separate record of the tested commit, any changes since that snapshot, the actual account and bundle availability, team and provisioning including the TV app group, signing and version decisions. Repeat validation against the exact signed archives. Confirm [export compliance](https://developer.apple.com/help/app-store-connect/manage-app-information/overview-of-export-compliance/), privacy reports, third-party terms, codec and patent review, and a working version-specific source delivery path before distributing. Test the [4K handoff](SIMULATORS.md#check-the-tvos-transition-from-avplayer-to-mpv) and normal playback with the selected build on real equipment. Use synthetic media for review and keep credentials out of Git.
