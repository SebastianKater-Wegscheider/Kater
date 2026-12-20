# Build the hybrid player’s support libraries from source

This procedure builds a private replacement framework for engineering tests. It keeps AVPlayer, the local MPVUI package, mpv, FFmpeg and the separate dynamic SMB client in the hybrid configuration. The regular [archive workflow](HYBRID-TESTFLIGHT.md) still checks its original fingerprint. A private replacement cannot pass that check.

## Inputs

Use a clean checkout on an Apple silicon Mac. Start with the [local mpv and FFmpeg build](LGPL-BUILD.md#build-on-mac). That build provides eight local archives per architecture and the baseline headers and patches. Prepare its original link kit once. It contains third-party binaries for comparison. Keep it private.

Use Xcode with all three device SDKs, XcodeGen, Python 3.12 or later, CMake, Ninja, Meson, pkg-config, Make, Autoconf, Automake, GNU M4, Perl, patch and cbindgen. The initial runs used Xcode 27.2, Python 3.14, CMake 4.4.3, Ninja 1.13.2, Meson 1.12.0, Autoconf 2.72 and cbindgen 0.29.4. Put the matching tools on PATH. Use a short local path without spaces and a new output directory for each build. Cargo and the Rust installer need network access on the first run.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
python3 scripts/check-native.py
python3 scripts/testflight.py --lgpl --prepare-only
# Set WORK to the absolute directory printed by the last command.
: "${WORK:?Set WORK to the prepared workspace}"
(cd "$WORK/PlayerSources" && shasum -a 256 -c SHA256SUMS)
REF="$WORK/PlayerSources/Reference"
OUT="$WORK/SourceBuild"
mkdir -m 700 "$OUT"
```

## Build all four device variants

The [Rust helper](../scripts/native_rust.py) checks the nightly manifest, verifies each downloaded tool and installs it under the private output directory. It generates the libdovi header from the pinned source with cbindgen. The compiler builds the standard library from source for the requested Apple target. Cargo checks its lock and the evidence step checks the cached registry archives against both lockfiles.

```sh
python3 scripts/native_rust.py "$OUT" "$REF" --install --cbindgen "$(command -v cbindgen)"
python3 scripts/rebuild_support.py "$OUT/support" --references "$REF" --jobs 2
python3 scripts/native_build.py "$OUT" "$REF" all --jobs 2
python3 scripts/native_rust.py "$OUT" "$REF" --evidence
python3 scripts/native_notices.py "$OUT"
python3 scripts/native_verify.py "$WORK/Inputs" "$OUT" --inventory
```

The [builder](../scripts/native_build.py) accepts individual components in dependency order. Use `--key ios/arm64` for one variant during investigation. The other keys are `tvos/arm64`, `macos/arm64` and `macos/x86_64`. A partial inventory can show unfinished components. A final build requires all receipts.

| Group | Build order and configuration |
| --- | --- |
| TLS | GMP, Nettle including Hogweed, GnuTLS and OpenSSL. The tvOS build sets HAVE_FORK to zero. |
| Text and discs | libunibreak, FriBidi, FreeType, HarfBuzz, libass and libbluray. The latter uses the checked patches and embedded UDF reader. |
| Decoding and detection | dav1d and uchardet. The separate support builder retains 10-bit uavs3d and Mac-only LuaJIT. |
| Rendering | Little CMS, shaderc with pinned SPIR-V tools, MoltenVK with pinned dependencies, libdovi and libplacebo. The MoltenVK recipe supplies its own CMake project. Metal private APIs stay disabled. |

The [reference inventory](../scripts/lgpl/sources.json) includes more projects than a single build needs. Each receipt lists the archives that the corresponding recipe actually extracted. The [additional notices](../scripts/native_notices.py) include the Rust library texts and compiled registry sources beyond the reference inventory. Retain the original notices and the new texts together. A compiled package can have more files than appear in the final binary.

## Link and compare

```sh
python3 scripts/native_verify.py "$WORK/Inputs" "$OUT" --kit "$WORK/LinkKit" --out "$OUT/Final/Inputs"
python3 scripts/compare_playback.py "$WORK/Inputs" "$OUT/Final/Inputs" "$OUT/quality.json" --extended
```

The [verifier](../scripts/native_verify.py) checks the original kit, CPU, Apple platform, minimum OS, source and replacement digests. It requires the complete set of 82 replacements across 19 components. The 32 mpv and FFmpeg inputs remain those of the local baseline build. The verifier checks the public exports and replays the link with named libraries. It compares executable code between the two new links and records other section differences. Review the object lists. The two OpenSSL libraries have no live symbols in the reference link. Preserving that result is part of the check.

Run playback tests on an idle Mac with VideoToolbox HEVC Main 10 support and the [fixture encoders](LGPL-BUILD.md#rebuild-two-support-libraries-and-compare-playback). The test requires 24 distinct frames in order and compares decoded audio, including six independent channels. A missing frame fails the test. The 8-bit readback cannot establish HDR output, real-time pacing, HDMI transitions or audio passthrough. Repeat those checks on hardware.

Keep the recipes, records, Cargo locks, source archives, original and replacement checksums, link maps, notices and test results together in private storage. Paths in the records can identify the build machine. Keep unchanged test inputs available for independent replay. Review the header and ABI assumptions of the retained mpv and FFmpeg objects, source delivery, licences, signing, installation and the new build identity before selecting a distribution candidate. Do not copy the baseline fingerprint onto a changed framework.
