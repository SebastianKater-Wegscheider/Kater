# Build the hybrid player’s support libraries from source

The regular hybrid archive requires the reviewed native inputs and exact framework bytes. The [archive workflow](HYBRID-TESTFLIGHT.md) keeps AVPlayer, MPVUI, mpv, FFmpeg and the dynamic SMB client. A private relink by itself is insufficient. New maintainers can follow the steps below to build and evaluate a new candidate entirely locally. Never give a modified library the previous release identity.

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
# Retain the checked Rust source tarball for the archive companion.
PYTHONPATH=scripts python3 - "$OUT" <<'PYTHON'
import sys, tomllib
from pathlib import Path
import native_rust
tools = Path(sys.argv[1]) / "tools"
manifest = native_rust.checked(tools / "rust.toml", native_rust.CHANNEL_HASH)
asset = tomllib.loads(manifest.read_text())["pkg"]["rust-src"]["target"]["*"]
native_rust.download(asset["xz_url"], tools / "rust-src.tar.xz", asset["xz_hash"])
PYTHON
python3 scripts/rebuild_support.py "$OUT/support" --references "$REF" --jobs 2
python3 scripts/native_build.py "$OUT" "$REF" all --jobs 2
python3 scripts/native_rust.py "$OUT" "$REF" --evidence
python3 scripts/native_notices.py "$OUT"
python3 scripts/native_verify.py "$WORK/Inputs" "$OUT" --inventory
```

The [builder](../scripts/native_build.py) accepts individual components in dependency order. Use `--key ios/arm64` for one variant during investigation. The other keys are `tvos/arm64`, `macos/arm64` and `macos/x86_64`. A partial inventory can show unfinished components. A final build requires all receipts.

| Group | Build order and configuration |
| --- | --- |
| TLS | GMP, Nettle including Hogweed, GnuTLS 3.8.14 with GNU Libtasn1 4.21.0 and OpenSSL. The tvOS build sets HAVE_FORK to zero. |
| Text and discs | libunibreak, FriBidi, FreeType, HarfBuzz, libass and libbluray. The latter uses the checked patches and embedded UDF reader. |
| Decoding and detection | dav1d and uchardet. The separate support builder retains 10-bit uavs3d and Mac-only LuaJIT. |
| Rendering | Little CMS, shaderc with pinned SPIR-V tools, MoltenVK with pinned dependencies, libdovi and libplacebo. The MoltenVK recipe supplies its own CMake project. Metal private APIs stay disabled. |

The [reference inventory](../scripts/lgpl/sources.json) includes more projects than a single build needs. Each receipt lists the archives that the corresponding recipe actually extracted. The [additional notices](../scripts/native_notices.py) include the Rust library texts and compiled registry sources beyond the reference inventory. Retain the original notices and the new texts together. A compiled package can have more files than appear in the final binary.

### TLS sources

The [GnuTLS release archive](https://www.gnupg.org/ftp/gcrypt/gnutls/v3.8/) and the [Libtasn1 release](https://ftp.gnu.org/gnu/libtasn1/) are pinned separately. Verify new GnuTLS downloads against the [project keyring](https://www.gnutls.org/download.html) before changing the pins. Keep detached signatures outside the build input directory.

The recipe compiles only the LGPL C library from Libtasn1 for each target. GnuTLS uses those headers and the static library. The two sets of object files share the existing GnuTLS archive so the linker can select individual objects. Each GnuTLS receipt must include both source digests. Both projects contribute their licence and authorship texts to the source package.

The mpvkit recipe tag 3.8.11 identifies the earlier vendor comparison. Its source is pinned separately in [recipes.json](../scripts/lgpl/recipes.json) for the vendor audit. The release uses the two source archives from [sources.json](../scripts/lgpl/sources.json).

## Link and compare

```sh
python3 scripts/native_verify.py "$WORK/Inputs" "$OUT" --kit "$WORK/LinkKit" --out "$OUT/Final/Inputs"
python3 scripts/compare_playback.py "$WORK/Inputs" "$OUT/Final/Inputs" "$OUT/quality.json" --extended
```

For an update, keep the previous verified hybrid until the new build passes. Set `PREVIOUS` to its archive directory and repeat the same eight cases directly against the previous release inputs. Keep the two reports separate.

```sh
: "${PREVIOUS:?Previous hybrid archive directory required}"
python3 scripts/compare_playback.py "$PREVIOUS/Inputs" "$OUT/Final/Inputs" "$OUT/previous-quality.json" --extended
```

The [verifier](../scripts/native_verify.py) checks the original kit, CPU, Apple platform, minimum OS, source and replacement digests. It requires the complete set of 82 replacements across 19 components. The 32 mpv and FFmpeg inputs remain those of the local baseline build. The verifier checks the public exports and replays the link with named libraries. It compares executable code between the two new links and records other section differences. Review the object lists. The two OpenSSL libraries have no live symbols in the reference link. Preserving that result is part of the check.

Run playback tests on an idle Mac with VideoToolbox HEVC Main 10 support and the [fixture encoders](LGPL-BUILD.md#rebuild-two-support-libraries-and-compare-playback). The test requires 24 distinct frames in order and compares decoded audio, including six independent channels. A missing frame fails the test. The 8-bit readback cannot establish HDR output, real-time pacing, HDMI transitions or audio passthrough. Repeat those checks on hardware.

Keep the recipes, records, Cargo locks, source archives, original and replacement checksums, link maps, notices and test results together in private storage. Paths in the records can identify the build machine. Keep unchanged test inputs available for independent replay. Review header compatibility with the retained mpv and FFmpeg objects, source delivery, licences, signing and installation before distribution.

## Private debug symbols

The pinned mpv and FFmpeg recipes produce optimized code with debug line tables. The [native verifier](../scripts/native_verify.py) runs [dsymutil](../scripts/native_symbols.py) on each actual link while its merged object archive still exists. It removes the private debug map from the shipping library afterwards. The two Mac DWARF slices share one universal dSYM. Keep `Final/Inputs/Symbols` next to the reviewed build. The release proposal records a DWARF hash for each platform. New archives copy the bundles into `dSYMs/Libmpv.framework.dSYM` and check UUIDs and source lines for both `mpv_create` and `avcodec_license` on every architecture.

Keep debug bundles private. A missing, empty, modified or wrong-architecture bundle fails the hybrid release check. Earlier binaries need their own matching symbols. A rebuild with a different UUID cannot supply them. The AVPlayer-only project has no Libmpv dependency.

## Review and archive the result

Run the [release checker](../scripts/native_release.py) on the reference workspace and the completed source build. The output must be a new file.

```sh
python3 scripts/native_release.py "$WORK/Inputs" "$OUT" "$WORK/proposed-source-build.json"
diff -u scripts/lgpl/source-build.json "$WORK/proposed-source-build.json"
```

The [release lock](../scripts/lgpl/source-build.json) identifies the measured outputs, all 114 selected link inputs, baseline evidence, notices, build receipts, compiled Rust packages and the extended playback comparison. It contains hashes only. Rebuilding even the same source can change linker stubs or fixture hashes. A difference requires a new review. Inspect the maps, receipts, version pins, comparisons and actual app behaviour before adopting a proposal. Commit the reviewed lock and its SHA-256 in [check-licenses.py](../scripts/check-licenses.py) together. The archive command never refreshes the lock.

When the approved files are available, use `python3 scripts/testflight.py --source-build "$OUT"` from the committed revision. To keep multiple builds, place each under `.local/from-source/<fingerprint>` using the proposed native build fingerprint printed above. By default the archive command selects the directory matching the checked-in lock. If that directory is absent, it checks the original `.local/from-source` layout. Both paths require the complete lock match. An explicit `--source-build` takes precedence. Keep these directories private. The source companion under PlayerSources/SourceBuild contains versioned recipes, path-filtered receipts, verified.json, quality.json, Rust sources and the supplementary notices. The original MPVUI artifacts and lock describe the baseline. ReferenceBuild.json and ReferenceLinkInputs.json preserve its identity. LinkInputs.json and the embedded build record describe the actual release selection. Use the same checkout for subsequent validation.
