// SPDX-License-Identifier: MPL-2.0
import Foundation
import Testing
@testable import MediaCore

@Test func launchChecksRequireFreshMatchingCatalogues() throws {
    let account = try Account(source: .jellyfin, address: "https://fixture.invalid")
    let item = try JSONDecoder().decode(Jellyfin.Item.self,
        from: Data(#"{"Id":"x","Name":"Sunset","Type":"Movie"}"#.utf8))
    var shelf = Shelf()
    let now = shelf.updated
    #expect(!shelf.canResumeOnLaunch(language: nil, now: now))
    shelf.films = [item.film(account)]
    #expect(shelf.canResumeOnLaunch(language: nil, now: now))
    #expect(!shelf.canResumeOnLaunch(language: "de", now: now))
    shelf.metadataLanguage = "de"
    #expect(shelf.canResumeOnLaunch(language: "de", now: now.addingTimeInterval(899)))
    #expect(!shelf.canResumeOnLaunch(language: "de", now: now.addingTimeInterval(900)))
    #expect(!shelf.canResumeOnLaunch(language: "de", now: now.addingTimeInterval(-1)))
    shelf.accessRevoked = true
    #expect(!shelf.canResumeOnLaunch(language: "de", now: now))
}

@Test @MainActor func activationDuringAnActivationDoesNotRepeatTheRead() async throws {
    let account = try Account(source: .jellyfin, address: "https://fixture.invalid")
    let (events, signal) = AsyncStream<Void>.makeStream()
    let (hold, release) = AsyncStream<Void>.makeStream()
    var seen = [JellyfinUpdates.Trigger]()
    let updates = JellyfinUpdates(account: account) { reason in
        seen.append(reason)
        signal.yield()
        var iterator = hold.makeAsyncIterator()
        _ = await iterator.next()
    }
    defer { updates.stop() }
    updates.request(.activation)
    var iterator = events.makeAsyncIterator()
    _ = await iterator.next()
    updates.request(.activation)
    updates.request(.activation)
    release.finish()
    try await Task.sleep(for: .milliseconds(50))
    #expect(seen == [.activation])
}

@Test func lazySearchKeepsAliasesAndCastScopedAcrossConcurrentReads() async throws {
    let accounts = try (1...2).map { try Account(source: .jellyfin, address: "https://fixture.invalid/\($0)") }
    let item = try JSONDecoder().decode(Jellyfin.Item.self,
        from: Data(#"{"Id":"a","Name":"Ferry","Type":"Movie"}"#.utf8))
    let films = accounts.map(item.film)
    let data = TitleMetadata(genres: [], people: ["Alex River"], rating: nil, year: nil, logo: nil,
                             added: nil, alias: "Morgenrot")
    let snapshot = LibraryDiscovery(catalogue: Catalogue(films), films: films,
        metadata: [films[0].scopedTitleID: data], scoped: true)
    async let alias = snapshot.search("morgen", scope: .movies)
    async let people = snapshot.search("river", scope: .people)
    async let none = snapshot.search("morgen", scope: .all, connection: accounts[1].id)
    let (first, second, third) = try await (alias, people, none)
    #expect(first.titles.map(\.id) == [films[0].id])
    #expect(second.people.first?.titles.map(\.id) == [films[0].id])
    #expect(third.titles.isEmpty && third.people.isEmpty)
    #expect(try await snapshot.search("ferry", scope: .all).titles.count == 2)
}

@Test func unversionedArtworkExpiresEvenAfterBeingReadAndStaysBounded() throws {
    let folder = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let secret = Data(repeating: 3, count: 32)
    let key = ArtworkKey("cover")
    let data = Data("sample".utf8)
    let cache = try ArtworkFiles(folder: folder, secret: secret, countLimit: 3)
    try cache.write(data, key: key, expiring: true)
    let file = try #require(FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first)
    try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-600)], ofItemAtPath: file.path)
    let reopened = try ArtworkFiles(folder: folder, secret: secret, countLimit: 3)
    #expect(reopened.read(key) == nil)
    #expect(reopened.read(key, maxAge: 86400) == data)
    #expect(reopened.read(key, maxAge: 120) == nil)
    #expect(reopened.read(key, maxAge: 86400) == data)
    for i in 0..<8 { try reopened.write(data, key: ArtworkKey(String(i), tag: "v1")) }
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count <= 3)
}

@Test func lastDismissedPreviewCancelsItsRead() async throws {
    let vault = Vault(service: "cloud.kater.preview-check." + UUID().uuidString)
    let previews = AudioPreviews(vault: vault, owner: .books(UUID()))
    let key = ArtworkKey("artwork", tag: "v1")
    let (events, signal) = AsyncStream<Void>.makeStream()
    let (results, result) = AsyncStream<Bool>.makeStream()
    let load = Task {
        try await previews.load(key, image: true, force: true) {
            signal.yield()
            do { try await Task.sleep(for: .seconds(2)) }
            catch { result.yield(true); throw error }
            result.yield(false)
            return Data()
        }
    }
    var started = events.makeAsyncIterator()
    _ = await started.next()
    load.cancel()
    await #expect(throws: CancellationError.self) { try await load.value }
    var status = results.makeAsyncIterator()
    let cancelled = await status.next()
    #expect(cancelled == true)
}

#if os(macOS)
@Test(.enabled(if: ProcessInfo.processInfo.environment["PLAYER_STORAGE_FIXTURES"] == "1"))
func videoArtworkUsesTheCurrentConnectionAndRejectsLateWriters() async throws {
    let fixture = LegacyLibrary()
    defer { fixture.cleanup() }
    let vault = Vault(service: fixture.service)
    let first = try Account(source: .emby, address: "https://cinema.example", secret: "first", userID: "u")
    let second = try Account(source: .plex, address: "https://cinema.example", secret: "second", userID: "v")
    let key = ArtworkKey("image")
    let data = Data("image bytes".utf8)
    for account in [first, second] { try await vault.save(account, shelf: Shelf()) }
    try await vault.saveImage(data, key: key, for: first)
    try await vault.saveArtwork([key: data], for: first)
    #expect(try await Vault(service: fixture.service).cachedImage(key, for: first) == data)
    #expect(try await vault.cachedImage(key, for: second) == nil)
    let renewed = try Account(source: .emby, address: "https://cinema.example", secret: "new", userID: "u", id: first.id)
    try await vault.save(renewed, shelf: Shelf())
    await #expect(throws: PlaybackIssue.rejected) { try await vault.saveArtwork([key: data], for: first) }
    await #expect(throws: PlaybackIssue.rejected) { try await vault.saveImage(data, key: key, for: first) }
    #expect(try await vault.artwork(for: renewed)[key] == data)
    try await vault.remove(connection: renewed.id)
    await #expect(throws: PlaybackIssue.keychain) { try await vault.saveArtwork([key: data], for: renewed) }
}

private actor PreviewServer {
    var reads = 0
    var failure: MusicLibraryError?
    func fail(_ error: MusicLibraryError?) { failure = error }
    func reply(_ request: URLRequest) async throws -> OpenSubsonic.Reply {
        reads += 1
        if let failure { throw failure }
        try await Task.sleep(for: .milliseconds(20))
        let body: String
        switch request.url?.lastPathComponent {
        case "getAlbumList2.view": body = #""albumList2":{"album":[{"id":"a","name":"Secret harbour","coverArt":"p"}]}"#
        case "getPlaylists.view": body = #""playlists":{"playlist":[{"id":"b","name":"Dawn"}]}"#
        case "search3.view": body = #""searchResult3":{"artist":[{"id":"c","name":"River"}]}"#
        default: throw MusicLibraryError.invalidRequest
        }
        let data = Data(#"{"subsonic-response":{"status":"ok",\#(body)}}"#.utf8)
        return .init(status: 200, data: data)
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["PLAYER_STORAGE_FIXTURES"] == "1"))
func musicRowsShareReadsReopenOfflineAndForgetRevokedSessions() async throws {
    let fixture = LegacyLibrary()
    defer { fixture.cleanup() }
    let vault = Vault(service: fixture.service)
    let profile = HouseholdProfile.primary
    let other = try await vault.editProfile(name: "Other")
    let endpoint = URL(string: "https://music.example")!
    func signIn(_ owner: HouseholdProfile) async throws -> Vault.MusicAccount {
        try await vault.connectMusic(profile: owner, service: .navidrome, address: endpoint.absoluteString,
            credential: .apiKey(UUID().uuidString), name: "Library", replacing: nil, expected: []) { _ in }
    }
    let source = try await signIn(profile)
    let second = try await signIn(other)
    defer { source.client.cancel(); second.client.cancel() }
    let server = PreviewServer()
    var remote = try OpenSubsonic(scope: source.connection.scope, root: endpoint) { try await server.reply($0) }
    remote.previews = source.client.previews
    let client = remote
    async let home = client.previewAlbums()
    async let library = client.previewAlbums()
    let (first, next) = try await (home, library)
    #expect(first.first?.id == next.first?.id && first.first?.name == "Secret harbour")
    #expect(await server.reads == 1)
    _ = try await client.previewArtists()
    _ = try await client.previewPlaylists()
    #expect(await server.reads == 3)
    let owner = AudioPreviews.Owner.music(source.connection.scope, profile)
    let path = URL.cachesDirectory.appending(component: fixture.service).appending(component: owner.folder)
    let entries = try FileManager.default.contentsOfDirectory(at: path, includingPropertiesForKeys: nil)
    #expect(entries.count == 3)
    for entry in entries {
        #expect(try Data(contentsOf: entry).range(of: Data("Secret harbour".utf8)) == nil)
    }
    let reopened = Vault(service: fixture.service)
    let fresh = try #require(try await reopened.musicAccounts(for: profile).first)
    let cached = await fresh.client.savedPreview(collections: true)
    #expect(cached?.albums.first?.id.scope == source.connection.scope)
    #expect(cached?.artists.first?.name == "River" && cached?.playlists.first?.name == "Dawn")
    #expect(await second.client.savedPreview(collections: true) == nil)
    await #expect(throws: PlaybackIssue.rejected) {
        try await vault.audioPreview(ArtworkKey("albums", tag: "music-row-v1"),
            owner: .music(source.connection.scope, other), maxAge: 120)
    }
    fresh.client.cancel()
    #expect(await fresh.client.savedPreview(collections: true) == nil)
    await client.discardPlaylistPreview()
    #expect(await client.savedPreview(collections: true)?.playlists.isEmpty == true)
    #expect(try await client.previewPlaylists().first?.name == "Dawn")
    #expect(await server.reads == 4)
    await server.fail(.offline)
    #expect(try await client.previewAlbums().count == 1)
    await #expect(throws: MusicLibraryError.offline) { try await client.previewAlbums(force: true) }
    #expect(await client.savedPreview(collections: false)?.albums.count == 1)
    await server.fail(.reauthenticate)
    await #expect(throws: MusicLibraryError.reauthenticate) { try await client.previewAlbums(force: true) }
    #expect(await client.savedPreview(collections: true) == nil)
    await server.fail(nil)
    _ = try await client.previewAlbums(force: true)
    try await vault.removeMusic(profile: profile, id: source.connection.id, expected: [source.connection.id])
    #expect(!FileManager.default.fileExists(atPath: path.path))
    await #expect(throws: PlaybackIssue.rejected) {
        try await vault.saveAudioPreview(Data([1]), key: ArtworkKey("late", tag: "v1"), owner: owner)
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["PLAYER_STORAGE_FIXTURES"] == "1"))
func audioCoversSurviveAColdStartAndLeaveWithTheirAccount() async throws {
    let fixture = LegacyLibrary()
    defer { fixture.cleanup() }
    let vault = Vault(service: fixture.service)
    let id = UUID()
    let access = Audiobookshelf.Access(connection: id, server: URL(string: "https://books.invalid")!,
        userID: "one", username: "A", token: UUID().uuidString, refresh: nil)
    try await vault.connectListening(access, books: [], replacing: nil)
    let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appending(path: "Config/Kater.png")
    let bytes = try Data(contentsOf: source)
    let key = ArtworkKey("same-id", tag: "recording-a")
    let covers = AudioPreviews(vault: vault, owner: .books(id))
    _ = try await covers.load(key, image: true) { bytes }
    let restored = AudioPreviews(vault: Vault(service: fixture.service), owner: .books(id))
    let data = try await restored.load(key, image: true) { throw PlaybackIssue.offline }
    #expect(data == bytes)
    #expect(await restored.saved(ArtworkKey("same-id", tag: "recording-b")) == nil)
    try await vault.disconnectListening(id)
    #expect(await covers.saved(key) == nil)
    await #expect(throws: PlaybackIssue.rejected) {
        try await vault.saveAudioPreview(bytes, key: key, owner: .books(id))
    }
}
#endif
