#if os(macOS)
import CryptoKit
import Foundation
import Security
import Testing

@testable import MediaCore

// Freeze build 31's JSON and Keychain names independently of the current model.
// Writing through the current Vault would only exercise a round trip, never an upgrade.
struct LegacyLibrary {
    let service = "cloud.kater.storage-test." + UUID().uuidString
    let jellyfin = UUID()
    let playlist = UUID()
    let xtream = UUID()
    let key = SymmetricKey(size: .bits256)
    var directory: URL { URL.applicationSupportDirectory.appending(component: service) }

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
    }

    func cleanup() {
        SecItemDelete(query as CFDictionary)
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.removeItem(at: URL.cachesDirectory.appending(component: service))
    }

    private func write(_ value: Any, file: String, context: String = "") throws {
        let data = try JSONSerialization.data(withJSONObject: value)
        let box = try AES.GCM.seal(data, using: key, authenticating: Data(context.utf8))
        try #require(box.combined).write(to: directory.appending(component: file), options: .atomic)
    }

    /// Build 35 persisted no network-share field. Keep that schema independent
    /// of the current Codable implementation, including its AES-GCM context.
    func seedFileIndex35() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var add = query
        add[kSecAttrAccount as String] = "files/v1"
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        add[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
        guard SecItemAdd(add as CFDictionary, nil) == errSecSuccess else { throw PlaybackIssue.keychain }
        let video: [String: Any] = ["id": "movie", "path": "Film.mp4", "title": "Film",
                                    "identifiers": [String: String](), "subtitles": ["Film.en.srt"]]
        let changes: [String: Any] = ["seconds": 51.5, "correctedTitle": "Saved title", "favourite": true]
        let index: [String: Any] = ["videos": [video], "choices": ["movie": changes]]
        let location: [String: Any] = ["name": "Folder", "bookmark": Data([1, 2, 3]),
                                        "id": playlist.uuidString, "index": index]
        let bytes = try PropertyListSerialization.data(fromPropertyList: [location], format: .binary, options: 0)
        let box = try AES.GCM.seal(bytes, using: key, authenticating: Data("files/v1".utf8))
        try #require(box.combined).write(to: directory.appending(component: "files.v1"), options: .atomic)
    }

    func seed() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for (type, uuid) in [("Jellyfin", jellyfin), ("M3U", playlist), ("Xtream Codes", xtream)] {
            let id = uuid.uuidString
            let account = [
                "source": type, "id": id, "username": "sample", "userID": "viewer",
                "secret": "synthetic-token", "address": "https://example.invalid/" + id,
            ]
            let item: [String: Any] = ["account": account, "key": key.withUnsafeBytes { Data($0).base64EncodedString() }]
            var add = query
            add[kSecAttrAccount as String] = type
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            add[kSecValueData as String] = try JSONSerialization.data(withJSONObject: item)
            guard SecItemAdd(add as CFDictionary, nil) == errSecSuccess else { throw PlaybackIssue.keychain }

            var shelf: [String: Any] = [
                "films": [], "channels": [], "resumeIDs": [], "favourites": [], "guideFailed": false, "updated": 42,
            ]
            if type == "Jellyfin" {
                shelf["films"] = [[
                    "id": id + "/42", "itemID": "42", "title": "Pilot", "series": "North Lake",
                    "episode": "S1 E1", "seriesID": "7", "overview": "", "position": 1000, "duration": 1800,
                ]]
                shelf["resumeIDs"] = [id + "/42"]
                shelf["selectedVersions"] = ["42": "edition-B"]
                shelf["languages"] = ["7": [
                    "audio": ["language": "eng", "forced": false, "descriptive": false, "original": true],
                    "subtitlesOff": true,
                ] as [String: Any]]
                try write(["42": [
                    "id": UUID().uuidString, "item": "42", "mediaSource": "edition-B", "session": "local",
                    "method": "DirectPlay", "ticks": 11_220_000_000, "audio": 1, "captions": -1, "created": 42,
                ]], file: id + ".progress", context: id)
            } else {
                let station = id + "/" + String(repeating: "a", count: 32)
                shelf["channels"] = [[
                    "id": station, "name": "Field One", "group": "Sport", "guideID": "field",
                    "url": "https://example.invalid/live/" + id, "programmes": [],
                ] as [String: Any]]
                try write([station], file: id + ".stars", context: "stars")
            }
            try write(shelf, file: id)
        }
    }

    @MainActor func verify(_ vault: Vault) async throws {
        let film = try await vault.restore(.jellyfin)
        let (account, shelf) = try #require(film)
        #expect(account.id == jellyfin)
        #expect(account.secret == "synthetic-token")
        #expect(shelf.films.first?.itemID == "42")
        #expect(shelf.resumeIDs == [jellyfin.uuidString + "/42"])
        #expect(shelf.selectedVersions?["42"] == "edition-B")
        let audio = try JSONDecoder().decode(Track.self, from: Data(
            #"{"Index":3,"Type":"Audio","Language":"en","IsOriginal":true}"#.utf8))
        #expect(shelf.languages?["7"]?.resolve(audio: [audio], captions: []).audio == 3)
        let journal = ProgressJournal(account: account, vault: vault)
        try await journal.restore()
        #expect(journal.positions.map(\.local) == [1122])
        for (type, id) in [(Source.playlist, playlist), (.xtream, xtream)] {
            let value = try await vault.restore(type)
            let (source, guide) = try #require(value)
            #expect(source.id == id)
            #expect(guide.channels.count == 1)
            #expect(guide.favourites == Set(guide.channels.map(\.id)))
        }
    }
}

private let storageFixtures = ProcessInfo.processInfo.environment["PLAYER_STORAGE_FIXTURES"] == "1"
    || ProcessInfo.processInfo.environment["PLAYER_FIXTURES"] == "1"

@Test(.enabled(if: storageFixtures)) @MainActor
func freshInstallAndBuild35FileUpgrade() async throws {
    let fixture = LegacyLibrary()
    defer { fixture.cleanup() }
    let vault = Vault(service: fixture.service)
    #expect(try await vault.fileLibraries().isEmpty)
    try fixture.seedFileIndex35()
    let locations = try await vault.fileLibraries()
    let file = try #require(locations.first)
    #expect(file.id == fixture.playlist)
    #expect(file.share == nil && file.webDAV == nil)
    #expect(file.index.choices["movie"]?.seconds == 51.5)
    #expect(file.index.choices["movie"]?.favourite == true)
    #expect(file.index.results(search: "Saved title").first?.subtitles == ["Film.en.srt"])
    try await vault.saveFileLibraries(locations)
    let restored = try await Vault(service: fixture.service).fileLibraries()
    #expect(restored.first?.index.choices == file.index.choices)
    try await vault.saveFileLibraries([])
    #expect(try await Vault(service: fixture.service).fileLibraries().isEmpty)
}

@Test(.enabled(if: storageFixtures)) @MainActor
func restoreBuild31Storage() async throws {
    let fixture = LegacyLibrary()
    defer { fixture.cleanup() }
    try fixture.seed()
    try await fixture.verify(Vault(service: fixture.service))
    try await fixture.verify(Vault(service: fixture.service))
}

@Test(.enabled(if: storageFixtures)) @MainActor
func temporaryConnectionLeavesNoStorage() async throws {
    let fixture = LegacyLibrary()
    defer { fixture.cleanup() }
    let vault = Vault(service: fixture.service)
    let account = try Account(source: .jellyfin, address: "https://example.invalid", secret: "test", userID: "temp")
    let journal = try await ProgressJournal.connect(account, shelf: Shelf(), vault: vault, remember: false, replacing: nil)
    #expect(!journal.keepsOnDisk)
    journal.disconnect()
    let saved = try await Vault(service: fixture.service).restore(.jellyfin)
    #expect(saved == nil)
    #expect(!FileManager.default.fileExists(atPath: fixture.directory.path))
}

private struct Interruption: Error {}

@Test(.enabled(if: storageFixtures)) @MainActor
func interruptedDownloadRemovalIsRetriedOnlyForSignedOutConnections() async throws {
    let fixture = LegacyLibrary()
    defer { fixture.cleanup() }
    try fixture.seed()
    let vault = Vault(service: fixture.service)
    try await vault.migrate()
    let expired = UUID()
    for id in [expired, fixture.jellyfin] {
        let base = fixture.directory.appending(component: id.uuidString)
        let folder = base.appendingPathExtension("downloads")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for file in ["movie.mp4", "interrupted.partial"] {
            try Data("fixture".utf8).write(to: folder.appending(component: file))
        }
        try Data().write(to: base.appendingPathExtension("pending-removal"))
    }
    let unrelated = fixture.directory.appending(component: "unknown.pending-removal")
    try Data().write(to: unrelated)
    let cold = Vault(service: fixture.service)
    _ = try await cold.connectionIDs()
    let active = try await cold.downloadDirectory(fixture.jellyfin)
    for file in ["movie.mp4", "interrupted.partial"] {
        #expect(try Data(contentsOf: active.appending(component: file)) == Data("fixture".utf8))
    }
    #expect(FileManager.default.fileExists(atPath: unrelated.path))
    for suffix in ["downloads", "pending-removal"] {
        let path = fixture.directory.appending(component: expired.uuidString).appendingPathExtension(suffix)
        #expect(!FileManager.default.fileExists(atPath: path.path))
    }
    try await cold.remove(connection: fixture.jellyfin)
    #expect(!FileManager.default.fileExists(atPath: active.path))
}

@Test(.enabled(if: storageFixtures), arguments: Vault.MigrationStep.allCases) @MainActor
func migrationResumes(after interruption: Vault.MigrationStep) async throws {
    let fixture = LegacyLibrary()
    defer { fixture.cleanup() }
    try fixture.seed()
    let vault = Vault(service: fixture.service)
    do {
        try await vault.migrate { if $0 == interruption { throw Interruption() } }
        Issue.record("Missing interruption")
    } catch is Interruption {}
    let recovered = Vault(service: fixture.service)
    try await fixture.verify(recovered)
    try await fixture.verify(Vault(service: fixture.service))
    try await recovered.remove(connection: fixture.jellyfin)
    let afterSignOut = Vault(service: fixture.service)
    #expect(try await afterSignOut.restore(.jellyfin) == nil)
    #expect(try await Set(afterSignOut.connectionIDs()) == Set([fixture.playlist, fixture.xtream]))
}

@Test(.enabled(if: storageFixtures)) @MainActor
func unreadableMigrationCopyRecovers() async throws {
    let fixture = LegacyLibrary()
    defer { fixture.cleanup() }
    try fixture.seed()
    do {
        try await Vault(service: fixture.service).migrate { if $0 == .copied { throw Interruption() } }
        Issue.record("Missing interruption")
    } catch is Interruption {}
    let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: fixture.service,
        kSecAttrAccount as String: "connection/" + fixture.jellyfin.uuidString,
    ]
    let corrupted = [kSecValueData as String: Data("partial".utf8)]
    #expect(SecItemUpdate(query as CFDictionary, corrupted as CFDictionary) == errSecSuccess)
    try await fixture.verify(Vault(service: fixture.service))
}

@Test(.enabled(if: storageFixtures)) @MainActor
func scopedConnectionsSurviveRestart() async throws {
    let fixture = LegacyLibrary()
    defer { fixture.cleanup() }
    let vault = Vault(service: fixture.service)
    let a = try Account(source: .jellyfin, address: "https://a.invalid", userID: "viewer")
    let b = try Account(source: .jellyfin, address: "https://b.invalid", userID: "viewer")
    let c = try Account(source: .jellyfin, address: "https://a.invalid", userID: "viewer", id: a.id, profileID: UUID())
    #expect(a.scope.connectionID == c.scope.connectionID)
    #expect(!a.sameJellyfinUser(as: c))
    let servers = [(a, 1122, "one"), (b, 370, "two"), (c, 70, "three")]
    for (account, seconds, poster) in servers {
        let response = """
            {"Id":"42","Name":"Pilot","Type":"Episode","SeriesId":"7","SeriesName":"North Lake",
            "SeriesPrimaryImageTag":"\(poster)","UserData":{"PlaybackPositionTicks":\(seconds * 10_000_000)}}
            """
        let item = try JSONDecoder().decode(Jellyfin.Item.self, from: Data(response.utf8))
        var shelf = Shelf()
        shelf.films = [item.film(account)]
        shelf.resumeIDs = shelf.films.map(\.id)
        try await vault.save(account, shelf: shelf)
    }
    let guideA = try Account(source: .playlist, address: "https://a.invalid/m3u")
    let guideB = try Account(source: .playlist, address: "https://b.invalid/m3u")
    let m3u = "#EXTM3U\n#EXTINF:-1 tvg-id=\"field\",Field One\nhttps://stream.invalid/field.ts\n"
    for account in [guideA, guideB] {
        var shelf = Shelf()
        var channel = try #require(IPTV(account).parse(Data(m3u.utf8)).channels.first)
        channel.programmes = [Programme(title: account.label, start: .now, end: Date().addingTimeInterval(3600))]
        shelf.channels = [channel]
        try await vault.save(account, shelf: shelf)
        if account == guideA { try await vault.saveFavourites([channel.id], for: account) }
    }
    let cold = Vault(service: fixture.service)
    #expect(try await cold.connectionIDs().count == 5)
    var ids = Set<String>()
    for (account, seconds, poster) in servers {
        let result = try await cold.restore(connection: account.id)
        let (login, shelf) = try #require(result)
        #expect(login.scope == account.scope)
        let episode = try #require(shelf.films.first)
        #expect(episode.id == account.scope.media("42").storageKey)
        #expect(episode.position == Double(seconds))
        #expect(episode.imageTag == poster)
        ids.insert(episode.id)
    }
    for account in [guideA, guideB] {
        let result = try await cold.restore(connection: account.id)
        let (_, shelf) = try #require(result)
        let channel = try #require(shelf.channels.first)
        #expect(channel.guideID == "field")
        #expect(channel.programmes.first?.title == account.label)
        #expect(shelf.favourites.contains(channel.id) == (account == guideA))
        ids.insert(channel.id)
    }
    #expect(ids.count == 5)
    await #expect(throws: PlaybackIssue.invalidData) { try await cold.remove(.jellyfin) }
    // Complete and partial media share the per-connection directory. A token
    // renewal must keep both. Forgetting one server must not touch a peer.
    let dirA = try await cold.downloadDirectory(a.id)
    let dirB = try await cold.downloadDirectory(b.id)
    for folder in [dirA, dirB] {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for file in ["42.mp4", "43.partial"] {
            try Data("fixture".utf8).write(to: folder.appending(component: file))
        }
    }
    let renewal = try Account(source: .jellyfin, address: a.address.absoluteString,
        secret: "replacement", userID: a.userID, id: a.id)
    let current = try #require(try await cold.restore(connection: a.id))
    try await cold.save(renewal, shelf: current.1, replacing: a.id)
    await #expect(throws: PlaybackIssue.rejected) { try await cold.update(a, shelf: Shelf()) }
    #expect(try await cold.restore(connection: a.id)?.1.films.first?.itemID == "42")
    try await cold.rename(connection: a.id, to: "Renamed")
    try await cold.update(renewal, shelf: current.1)
    #expect(try await cold.restore(connection: a.id)?.0.name == "Renamed")
    let otherList = try Account(source: .playlist, address: guideB.address.absoluteString, id: guideA.id)
    await #expect(throws: PlaybackIssue.rejected) { try await cold.saveFavourites([], for: otherList) }
    #expect(try await cold.restore(connection: guideA.id)?.1.favourites.count == 1)
    #expect(FileManager.default.fileExists(atPath: dirA.appending(component: "42.mp4").path))
    try await cold.remove(connection: a.id)
    #expect(!FileManager.default.fileExists(atPath: dirA.path))
    await #expect(throws: PlaybackIssue.rejected) { try await cold.downloadDirectory(a.id) }
    for file in ["42.mp4", "43.partial"] {
        #expect(try Data(contentsOf: dirB.appending(component: file)) == Data("fixture".utf8))
    }
    try await cold.remove(connection: guideA.id)
    let remaining = try await Vault(service: fixture.service).connectionIDs()
    #expect(Set(remaining) == Set([b.id, c.id, guideB.id]))
    await #expect(throws: PlaybackIssue.keychain) { try await cold.update(a, shelf: Shelf()) }
}
#endif
