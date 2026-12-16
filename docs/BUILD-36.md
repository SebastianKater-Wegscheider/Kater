# Build 36 · Network folders

16 December 2026 · Kater 0.1.0 (36) · local development

[Files](GUIDE.md#files-and-downloads) can open a read-only SMB 2/3 folder or NFSv3 export on iPhone, iPad, Mac and Apple TV. The local picker remains limited to iOS, iPadOS and macOS. A manual address works independently of Bonjour. Discovery starts only on request. The stored location belongs to the encrypted file index for the current profile.

The [SMB client](../Sources/MediaCore/SMBShare.swift) uses a serial queue for each native context. Named accounts request signing. Guest mode is explicit. The [NFS client](../Sources/MediaCore/NFSShare.swift) uses bounded RPC messages over TCP, with an anonymous identity and either a specified mount port or portmapper lookup. Neither client mounts a system volume. Use a trusted network. NFSv3 traffic is unencrypted.

A recursive scan recognises films and episodes, local artwork, NFO titles, external captions and existing file choices. An incomplete scan leaves the previous snapshot in place. Folder browsing and search operate on the saved index. A private loopback endpoint streams requested byte ranges to AVPlayer or mpv. Decoder URLs contain no share path or account information. Unsupported media can still fail locally. Kater does not ask a media server to convert files read from a share.

## Reproduction

Run from the repository root with Xcode, Go, the generated media from `scripts/fixtures.sh` and the [local hybrid dependencies](LGPL-BUILD.md). The optional test server is a separate executable. It serves only a temporary folder on loopback with advertising disabled. Do not point it at personal files.

```sh
mkdir -p .local
git clone https://github.com/macos-fuse-t/go-smb2.git .local/nas-test-server
git -C .local/nas-test-server checkout --detach 277a9300411249a881a05f7a910f5a83ae3395f2
(cd .local/nas-test-server && go build -mod=mod -o ../nas-test-server-bin .)
python3 scripts/check-nas.py --smb-server .local/nas-test-server-bin
```

The [probe](../scripts/check-nas.swift) uses a disposable, two-video fixture. The guest SMB check covered directory access, indexing, subtitle loading, resume and a byte-for-byte comparison of a partial read. The signed SMB and NFS checks also shut down the server, attempted a rescan, restarted the service and read from the original player URL. The saved position, favourite and corrected title survived. NFS denied the restricted file. On Mac, both sources played MKV with mpv and MP4 with AVPlayer, seeking to 61 and 7 seconds while paused. [Build 35](BUILD-35.md#nextcloud) records the WebDAV comparison. The playback probe is now shared across the three protocols.

## Packaging and acceptance

The hybrid build uses [SwiftSMB 5.3.0](https://github.com/RuiNelson/SwiftSMB/tree/v5.3.0) to compile the dynamic libsmb2 product. [Staging](../scripts/smb.py) freezes the package, its C submodule, build manifest, checksums and notices. [Archive verification](../scripts/testflight.py) checks for an embedded framework, matching architectures, dynamic linkage, Bonjour declarations and the client revision in the notices. The package-free AVPlayer variant includes NFS and WebDAV. It omits SMB.

The unsigned build 36 archives passed local verification for iOS arm64, tvOS arm64 and macOS arm64 and x86_64. All 16 corresponding-source checksums matched. The first hybrid package linked the SMB framework but omitted it from the bundle. Explicit embedding in the XcodeGen app template corrected this before the successful archive run.

A real NAS, Bonjour across a LAN, network permission prompts, server sleep, Wi-Fi changes, domain logins and remote-control operation on Apple TV still need field checks. No distribution or licence approval is implied.
