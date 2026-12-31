// SPDX-License-Identifier: MPL-2.0
#if os(macOS)
import Foundation
import Security
import Testing
@testable import MediaCore

// Uses only a temporary Keychain service with generated credentials. Inject
// the result of ping so these account transactions never contact a server.
@Test(.enabled(if: ProcessInfo.processInfo.environment["PLAYER_STORAGE_FIXTURES"] == "1"))
func musicAccountsAndSessionStayInTheirProfile() async throws {
    let service = "test.kater.music." + UUID().uuidString
    let directory = URL.applicationSupportDirectory.appending(component: service)
    let files = FileManager.default
    defer {
        SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: service] as CFDictionary)
        try? files.removeItem(at: directory)
    }
    let vault = Vault(service: service)
    let profile = HouseholdProfile.primary
    let other = try await vault.editProfile(name: "One more")
    let password = UUID().uuidString
    let key = UUID().uuidString
    let dropped = try await vault.connectMusic(profile: profile, service: .droppedNeedle,
        address: "https://music.example/base", credential: .password(username: "Mara", password: password),
        name: "", replacing: nil, expected: []) { _ in }
    let first = dropped.connection
    #expect(first.address == "https://music.example/base/subsonic" && first.name == "DroppedNeedle")
    #expect(first.username == "Mara" && !first.usesAPIKey)
    let navidrome = try await vault.connectMusic(profile: profile, service: .navidrome,
        address: "https://songs.example", credential: .apiKey(key),
        name: "Study", replacing: nil, expected: [first.id]) { _ in }
    let second = navidrome.connection
    #expect(second.usesAPIKey && second.name == "Study")
    let ids = [first.id, second.id]
    let queue = Data("Ferry at dawn".utf8)
    try await vault.saveMusicSession(queue, profile: profile, expected: ids)
    let storage = try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
    #expect(storage.count == 1)
    let ciphertext = try Data(contentsOf: #require(storage.first))
    #expect(ciphertext.range(of: queue) == nil)
    #expect(ciphertext.range(of: Data(password.utf8)) == nil && ciphertext.range(of: Data(key.utf8)) == nil)
    let publicData = try JSONEncoder().encode([first, second])
    #expect(publicData.range(of: Data(password.utf8)) == nil && publicData.range(of: Data(key.utf8)) == nil)
    #expect(try await vault.musicAccounts(for: other).isEmpty)
    #expect(try await vault.loadMusicSession(profile: other, expected: []) == nil)
    #expect(try await vault.connectionIDs().isEmpty)

    await #expect(throws: MusicLibraryError.reauthenticate) {
        try await vault.connectMusic(profile: profile, service: .droppedNeedle,
            address: "https://replacement.example", credential: .apiKey(key),
            name: "", replacing: first.id, expected: ids) { _ in throw MusicLibraryError.reauthenticate }
    }
    let cancelled = Task {
        try await vault.connectMusic(profile: profile, service: .navidrome,
            address: "https://replacement.example", credential: .apiKey(key),
            name: "", replacing: second.id, expected: ids) { _ in withUnsafeCurrentTask { $0?.cancel() } }
    }
    await #expect(throws: CancellationError.self) { try await cancelled.value }
    await #expect(throws: PlaybackIssue.invalidData) {
        try await vault.saveMusicSession(Data(count: 2 * 1024 * 1024 + 1), profile: profile, expected: ids)
    }
    let reopened = Vault(service: service)
    let restored = try await reopened.musicAccounts(for: profile)
    #expect(restored.map(\.connection) == [first, second])
    #expect(try await reopened.loadMusicSession(profile: profile, expected: ids) == queue)
    let third = try await reopened.connectMusic(profile: profile, service: .navidrome,
        address: "https://replacement.example", credential: .apiKey(UUID().uuidString),
        name: "", replacing: second.id, expected: ids) { _ in }
    #expect(third.connection.id != second.id)
    let updated = [first.id, third.connection.id]
    #expect(try await reopened.loadMusicSession(profile: profile, expected: updated) == nil)
    await #expect(throws: PlaybackIssue.rejected) {
        try await vault.saveMusicSession(queue, profile: profile, expected: ids)
    }
    await #expect(throws: PlaybackIssue.rejected) {
        try await vault.removeMusic(profile: profile, id: first.id, expected: ids)
    }
    try await reopened.removeMusic(profile: profile, id: third.connection.id, expected: updated)
    #expect(try await reopened.musicAccounts(for: profile).map(\.connection) == [first])
    try await reopened.saveMusicSession(queue, profile: profile, expected: [first.id])
    try await reopened.saveMusicSession(nil, profile: profile, expected: [first.id])
    #expect(try await reopened.loadMusicSession(profile: profile, expected: [first.id]) == nil)
    try await reopened.removeMusic(profile: profile, id: first.id, expected: [first.id])
    #expect(try await reopened.musicAccounts(for: profile).isEmpty)
    #expect(try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil).isEmpty)
}
#endif

#if os(macOS) && DEBUG
@Test(.enabled(if: ProcessInfo.processInfo.environment["PLAYER_STORAGE_FIXTURES"] == "1"))
func personalCatalogueIsDeviceOnlyAndIndependentOfPlayback() async throws {
    let service = "test.kater.catalogue." + UUID().uuidString
    let directory = URL.applicationSupportDirectory.appending(component: service)
    defer {
        SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: service] as CFDictionary)
        try? FileManager.default.removeItem(at: directory)
    }
    let vault = Vault(service: service)
    let profile = HouseholdProfile.primary
    let another = try await vault.editProfile(name: "Other")
    let server = CatalogueServer()
    let password = UUID().uuidString
    let account = try await vault.connectMusic(profile: profile, service: .droppedNeedle,
        address: server.root, credential: .password(username: "Mara", password: password),
        name: "Studio", replacing: nil, expected: []) { _ in }
    let first = account.connection
    #expect(try await vault.catalogueAccount(first, profile: profile) == nil)
    #expect(server.routes.isEmpty)
    let client = try server.make(scope: first.scope)
    let key = try await client.finish(client.begin())
    try await vault.setCatalogue(key, connection: first, profile: profile)
    await #expect(throws: PlaybackIssue.rejected) {
        try await vault.catalogueAccount(first, profile: another)
    }
    let queue = Data("private playback".utf8)
    try await vault.saveMusicSession(queue, profile: profile, expected: [first.id])
    let journal = try JSONDecoder().decode(DroppedNeedle.Activity.self, from: Data("""
    {"id":{"kind":"track","mbid":"\(UUID().uuidString)"},"title":"Red Ferry","artist":"Mara",
    "requestedAt":100,"status":"uncertain"}
    """.utf8))
    try await vault.rememberSubmission(journal, credential: key, connection: first, profile: profile)
    let reopened = Vault(service: service)
    let renewed = try await reopened.renewMusicPassword(for: first, password: UUID().uuidString,
                                                        profile: profile, expected: [first.id]) { _ in }
    #expect(renewed.connection == first)
    let result = try #require(await reopened.catalogueAccount(first, profile: profile))
    #expect(result.submissions == [journal])
    let restored = try server.make(scope: first.scope)
    try await restored.restore(result.credential)
    for file in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
        let data = try Data(contentsOf: file)
        for marker in [CatalogueFixture.bearer, password, "Red Ferry"] {
            #expect(data.range(of: Data(marker.utf8)) == nil)
        }
    }
    try await reopened.setCatalogue(nil, connection: first, profile: profile)
    #expect(try await reopened.catalogueAccount(first, profile: profile) == nil)
    #expect(try await reopened.loadMusicSession(profile: profile, expected: [first.id]) == queue)
    await #expect(throws: PlaybackIssue.rejected) {
        try await reopened.rememberSubmission(journal, credential: key, connection: first, profile: profile)
    }
    let replacement = try await reopened.connectMusic(profile: profile, service: .droppedNeedle,
        address: server.root + "/new", credential: .password(username: "Mara", password: password),
        name: "Studio", replacing: first.id, expected: [first.id]) { _ in }
    await #expect(throws: PlaybackIssue.rejected) {
        try await reopened.setCatalogue(key, connection: replacement.connection, profile: profile)
    }
    #expect(try await reopened.catalogueAccount(replacement.connection, profile: profile) == nil)
    try await reopened.removeMusic(profile: profile, id: replacement.connection.id, expected: [replacement.connection.id])
}
#endif

#if os(macOS)
@Test(.enabled(if: ProcessInfo.processInfo.environment["PLAYER_STORAGE_FIXTURES"] == "1"),
      arguments: MusicService.allCases)
func renewingOnlyTheNamedAccountKeepsItsQueue(_ provider: MusicService) async throws {
    let service = "test.kater.renew." + UUID().uuidString
    let directory = URL.applicationSupportDirectory.appending(component: service)
    defer {
        SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: service] as CFDictionary)
        try? FileManager.default.removeItem(at: directory)
    }
    let vault = Vault(service: service)
    let profile = HouseholdProfile.primary
    let other = try await vault.editProfile(name: "Other")
    let first = try await vault.connectMusic(profile: profile, service: provider, address: "https://music.example/sub",
        credential: .password(username: "Mara", password: UUID().uuidString), name: "Studio",
        replacing: nil, expected: []) { _ in }.connection
    let key = try await vault.connectMusic(profile: profile, service: .navidrome, address: "https://music.example/sub",
        credential: .apiKey(UUID().uuidString), name: "Study", replacing: nil, expected: [first.id]) { _ in }.connection
    let ids = [first.id, key.id]
    let queue = Data("private playback".utf8)
    try await vault.saveMusicSession(queue, profile: profile, expected: ids)
    let password = UUID().uuidString
    await #expect(throws: PlaybackIssue.rejected) {
        try await vault.renewMusicPassword(for: first, password: password, profile: other, expected: ids) { _ in }
    }
    await #expect(throws: PlaybackIssue.rejected) {
        try await vault.renewMusicPassword(for: key, password: password, profile: profile, expected: ids) { _ in }
    }
    await #expect(throws: MusicLibraryError.reauthenticate) {
        try await vault.renewMusicPassword(for: first, password: password, profile: profile, expected: ids) { _ in
            throw MusicLibraryError.reauthenticate
        }
    }
    let cancelled = Task {
        try await vault.renewMusicPassword(for: first, password: password, profile: profile, expected: ids) { _ in
            withUnsafeCurrentTask { $0?.cancel() }
        }
    }
    await #expect(throws: CancellationError.self) { try await cancelled.value }
    let renewed = try await vault.renewMusicPassword(for: first, password: password, profile: profile, expected: ids) {
        #expect($0.scope == first.scope)
    }
    #expect(renewed.connection == first)
    await #expect(throws: PlaybackIssue.rejected) {
        try await vault.renewMusicPassword(for: first, password: UUID().uuidString, profile: profile, expected: ids) { _ in
            _ = try await vault.renewMusicPassword(for: first, password: UUID().uuidString,
                                                    profile: profile, expected: ids) { _ in }
        }
    }
    let reopened = Vault(service: service)
    #expect(try await reopened.musicAccounts(for: profile).map(\.connection) == [first, key])
    #expect(try await reopened.loadMusicSession(profile: profile, expected: ids) == queue)
    #expect(try await reopened.musicAccounts(for: other).isEmpty)
}
#endif
