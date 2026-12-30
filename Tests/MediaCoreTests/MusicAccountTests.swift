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
