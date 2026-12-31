// SPDX-License-Identifier: MPL-2.0
#if os(macOS) && (KATER_TEST || DEBUG)
import Foundation
import Security
import Testing
@testable import MediaCore

struct MusicDownloadTests {
    private static let port = ProcessInfo.processInfo.environment["KATER_MUSIC_FILES_PORT"].flatMap(UInt16.init)
    private let scope = LibraryScope(connectionID: UUID(), profileID: UUID())

    @Test func rejectUnverifiableOrMixedSelections() {
        let album = MusicID(scope: scope, kind: .album, value: "a1")
        let song = MusicID(scope: scope, kind: .track, value: "t1")
        func track(_ size: Int64, suffix: String = "wav") -> MusicTrack {
            MusicTrack(id: song, title: "Test", album: album, suffix: suffix, size: size)
        }
        let other = MusicID(scope: LibraryScope(connectionID: UUID()), kind: .playlist, value: "p1")
        #expect(MusicDownload.Selection(id: album, name: "", tracks: [track(0)]) == nil)
        #expect(MusicDownload.Selection(id: album, name: "", tracks: [track(1, suffix: "../wav")]) == nil)
        #expect(MusicDownload.Selection(id: album, name: "", tracks: [track(2), track(1)]) == nil)
        #expect(MusicDownload.Selection(id: other, name: "", tracks: [track(1)]) == nil)
        #expect(MusicDownload.Selection(id: album, name: "", tracks: [track(2), track(2)])?.bytes == 2)
    }

    @Test func insufficientSpaceBeforeTransfer() async throws {
        let root = URL.temporaryDirectory.appending(component: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let destination = root.appending(component: "recording.wav")
        let writer = DownloadWriter(file: destination, size: .max)
        let source = try LocalFileSource(root: root.appending(component: "unused.wav"))
        await #expect(throws: DownloadError.space) { try await writer.run(source: source) { _ in } }
        #expect(try destination.resourceValues(forKeys: [.fileSizeKey]).fileSize == 0)
    }

    @Test func removingFilesKeepsSharedTracksAndStreamingBookmarks() throws {
        let song = MusicID(scope: scope, kind: .track, value: "t1")
        let stream = MusicTrack(id: song, title: "Test")
        let discarded = stream.downloaded(UUID())
        let retained = UUID()
        let shared = stream.downloaded(retained)
        var queue = MusicQueue()
        queue.start([discarded, shared, discarded, shared.libraryReference], at: 1)
        let current = try #require(queue.current?.id)
        queue.record(28, for: current)
        queue.toggleShuffle()
        queue.retainDownloads([retained])
        #expect(queue.current?.id == current && queue.elapsed == 28 && queue.index == 0)
        queue.toggleShuffle()
        #expect(queue.upcoming.count == 1 && queue.upcoming.first?.track.localCopy == nil)
        #expect(try MusicQueue.restore(JSONEncoder().encode(queue), in: scope)?.current?.id == current)
        queue.retainDownloads([])
        #expect(queue.order.isEmpty)
    }

    private func fixture(_ state: String) async throws {
        let port = try #require(Self.port)
        let url = try #require(URL(string: "http://127.0.0.1:\(port)/fixture/travel/travel/\(state)"))
        let (data, _) = try await URLSession.shared.data(from: url)
        #expect(data == Data("fixture ready".utf8))
    }

    @Test(.enabled(if: Self.port != nil))
    func recoverVerifyShareExpireAndSignOut() async throws {
        let port = try #require(Self.port)
        let service = "test.kater.recordings." + UUID().uuidString
        let root = URL.applicationSupportDirectory.appending(component: service)
        let files = FileManager.default
        defer {
            SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: service] as CFDictionary)
            try? files.removeItem(at: root)
        }
        let vault = Vault(service: service)
        let account = try await vault.connectMusic(profile: .primary, service: .droppedNeedle,
            address: "http://127.0.0.1:\(port)/travel", credential: .password(username: "demo", password: "demo"),
            name: "", replacing: nil, expected: [])
        let source = account.connection
        let client = account.client
        #expect(try await vault.downloadLibrary(source, profile: .primary, create: false) == nil)
        let store = try #require(try await vault.downloadLibrary(source, profile: .primary, create: true))
        let album = try #require(try await client.newestAlbums(limit: 1).first)
        let tracks = try await client.tracks(in: album.id)
        let first = try #require(tracks.first)
        let selected = try #require(MusicDownload.Selection(id: album.id, name: album.name, tracks: tracks))
        let list = try #require(try await client.playlists().first)
        let members = try await client.entries(in: list.id).map(\.track)
        let mix = try #require(MusicDownload.Selection(id: list.id, name: list.name, tracks: members))
        #expect(try await client.downloadPermission(for: source))
        #expect(try await client.supportsDownload(first))

        let pause = Task {
            try await store.saveOwnRecordings(selected, using: client) { bytes in
                if bytes >= 2_097_152 { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }
        await #expect(throws: CancellationError.self) { try await pause.value }
        let recovered = try #require(try await vault.downloadLibrary(source, profile: .primary, create: false))
        try await recovered.restore()
        let partial = try #require(try await recovered.snapshots().first)
        #expect(partial.available.isEmpty && !partial.complete && partial.received == 2_097_152)
        try await fixture("revision")
        await #expect(throws: DownloadError.changed) {
            try await recovered.saveOwnRecordings(selected, using: client) { _ in }
        }
        #expect(try await recovered.snapshots().first?.received == 2_097_152)
        try await fixture("ready")
        try await recovered.saveOwnRecordings(selected, using: client) { bytes in
            #expect(bytes >= 2_097_152)
        }
        let snapshot = try #require(try await recovered.snapshots().first)
        #expect(snapshot.complete && snapshot.received == selected.bytes)
        let local = try #require(snapshot.available.first)
        #expect(local.artwork == nil && local.localCopy != nil)
        let path = try await recovered.stream(local, readerID: client.readerID).url
        #expect(path.isFileURL)
        let directory = path.deletingLastPathComponent()
        #expect(try directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        let index = try Data(contentsOf: directory.appending(component: "library.v1"))
        #expect(index.range(of: Data(album.name.utf8)) == nil)
        try await fixture("change")
        await #expect(throws: DownloadError.changed) {
            try await recovered.saveOwnRecordings(mix, using: client) { _ in }
        }
        #expect(try await recovered.stream(local, readerID: client.readerID).url == path)
        try await fixture("ready")
        try await recovered.saveOwnRecordings(mix, using: client) { _ in }
        let groups = try await recovered.snapshots()
        let savedList = try #require(groups.first { $0.id == list.id })
        #expect(savedList.available.count == 4 && savedList.complete)
        #expect(savedList.available[0].localCopy == local.localCopy)
        #expect(savedList.available[2].localCopy == local.localCopy)
        let unique = try await recovered.stream(savedList.available[1], readerID: client.readerID).url
        try await fixture("offline")
        try await recovered.remove(list.id)
        #expect(!files.fileExists(atPath: unique.path) && files.fileExists(atPath: path.path))
        let cold = try #require(try await Vault(service: service).downloadLibrary(source, profile: .primary, create: false))
        try await cold.restore()
        #expect(try await cold.stream(local, readerID: client.readerID).url == path)
        await #expect(throws: MusicLibraryError.missing) { try await client.stream(local) }

        let output = try FileHandle(forWritingTo: path)
        try output.write(contentsOf: Data("broken".utf8))
        try output.close()
        await #expect(throws: DownloadError.damaged) { try await cold.stream(local, readerID: client.readerID) }
        #expect(try await cold.snapshots().first?.available.count == 2)
        #expect(try await cold.snapshots().first?.damaged == true)
        try await fixture("ready")
        try await cold.saveOwnRecordings(selected, using: client) { _ in }
        #expect(try await cold.snapshots().first?.complete == true)
        try await fixture("revoke")
        await #expect(throws: DownloadError.permission) {
            try await cold.saveOwnRecordings(mix, using: client) { _ in }
        }
        #expect(try await cold.snapshots().isEmpty)
        try await fixture("ready")
        try await cold.saveOwnRecordings(selected, using: client, expires: Date.now.addingTimeInterval(600)) { _ in }
        try await cold.expire(now: .now.addingTimeInterval(601))
        #expect(try await cold.snapshots().isEmpty)
        try await cold.saveOwnRecordings(selected, using: client) { _ in }
        try await vault.removeMusic(profile: .primary, id: source.id, expected: [source.id])
        #expect(!files.fileExists(atPath: directory.path))
    }

    @Test(.enabled(if: Self.port != nil), arguments: ["full", "travelweak", "travelreplace"])
    func rejectUnavailableOrChangedOriginal(mode: String) async throws {
        let port = try #require(Self.port)
        let address = "http://127.0.0.1:\(port)/\(mode)"
        let client = try OpenSubsonic(scope: scope, service: .navidrome, address: address,
                                     credential: .password(username: "demo", password: "demo"))
        let owner = MusicConnection(scope: scope, service: .navidrome, address: address, name: "", username: "demo")
        let album = try #require(try await client.newestAlbums(limit: 1).first)
        let tracks = try await client.tracks(in: album.id)
        let selected = try #require(MusicDownload.Selection(id: album.id, name: album.name, tracks: tracks))
        let root = URL.temporaryDirectory.appending(component: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = MusicDownloads(owner: owner, root: root, key: Data(repeating: 1, count: 32))
        if mode == "travelweak" {
            await #expect(throws: DownloadError.version) { try await client.supportsDownload(tracks[0]) }
        }
        let reason: DownloadError = mode == "full" ? .permission : mode == "travelweak" ? .version : .changed
        await #expect(throws: reason) {
            try await store.saveOwnRecordings(selected, using: client) { _ in }
        }
        #expect(try await store.snapshots().flatMap(\.available).isEmpty)
        if mode == "full" {
            let stream = try await client.stream(tracks[0])
            #expect(!stream.url.isFileURL)
        }
    }
}
#endif
