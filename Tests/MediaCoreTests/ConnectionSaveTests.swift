import Foundation
import Security
import Testing

@testable import MediaCore

@Test(.enabled(if: ProcessInfo.processInfo.environment["PLAYER_STORAGE_FIXTURES"] == "1"),
      arguments: [Source.playlist, .jellyfin])
func failedConnectionEditPreservesSavedLibrary(_ source: Source) async throws {
    let service = "test.edit." + UUID().uuidString
    #if os(tvOS)
        let directory = URL.cachesDirectory.appending(component: service)
    #else
        let directory = URL.applicationSupportDirectory.appending(component: service)
    #endif
    let files = FileManager.default
    defer {
        SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: service] as CFDictionary)
        try? files.removeItem(at: directory)
    }
    let vault = Vault(service: service)
    let id = UUID()
    func account(_ name: String) throws -> Account {
        try Account(source: source, address: "https://example.invalid/library",
                    guide: source == .playlist ? "https://example.invalid/\(name).xml" : "",
                    secret: name, userID: "viewer", id: id, name: name)
    }
    let old = try account("Original")
    let edit = try account("Edited")
    let peer = try Account(source: .playlist, address: "https://other.invalid/list")
    func shelf(_ name: String) throws -> Shelf {
        var shelf = Shelf()
        if source == .playlist {
            let playlist = "#EXTM3U\n#EXTINF:-1 tvg-id=\"one\",\(name)\nhttps://example.invalid/one.ts\n"
            shelf.channels = try IPTV(old).parse(Data(playlist.utf8)).channels
        } else {
            let data = Data(#"{"Id":"42","Name":"\#(name)","Type":"Movie"}"#.utf8)
            shelf.films = [try JSONDecoder().decode(Jellyfin.Item.self, from: data).film(old)]
        }
        return shelf
    }
    let first = try shelf("Harbour")
    try await vault.save(old, shelf: first)
    var other = Shelf()
    other.channels = try IPTV(peer).parse(Data("#EXTM3U\n#EXTINF:-1,Other\nhttps://other.invalid/two.ts\n".utf8)).channels
    try await vault.save(peer, shelf: other)
    var preferences = LivePreferences()
    if let station = first.channels.first {
        try await vault.saveFavourites([station.id], for: old)
        preferences.scope = LiveGroup.key(station)
        try await vault.saveLivePreferences(preferences)
    }

    // Only the disposable shelf directory is read-only. Keychain edits can still succeed.
    let permissions = try #require(files.attributesOfItem(atPath: directory.path)[.posixPermissions] as? NSNumber)
    do {
        try files.setAttributes([.posixPermissions: 0o500], ofItemAtPath: directory.path)
        defer { try? files.setAttributes([.posixPermissions: permissions], ofItemAtPath: directory.path) }
        let replacement = try shelf("Bridge")
        await #expect(throws: CocoaError.self) {
            try await vault.save(edit, shelf: replacement, replacing: id)
        }
    }

    func verify(_ expected: Account, title: String) async throws {
        let reopened = Vault(service: service)
        let (stored, library) = try #require(try await reopened.restore(connection: id))
        #expect(stored == expected)
        let (second, otherLibrary) = try #require(try await reopened.restore(connection: peer.id))
        #expect(second == peer)
        #expect(otherLibrary.channels.first?.name == "Other")
        if let station = first.channels.first {
            #expect(library.channels.first?.name == title)
            #expect(library.favourites == [station.id])
            #expect(try await reopened.livePreferences() == preferences)
        } else {
            #expect(library.films.first?.title == title)
        }
    }
    try await verify(old, title: "Harbour")
    try await vault.save(edit, shelf: shelf("Bridge"), replacing: id)
    try await verify(edit, title: "Bridge")
    var renamed = edit
    renamed.name = "Renamed"
    try await vault.rename(connection: id, to: renamed.name)
    try await verify(renamed, title: "Bridge")
    try await vault.update(edit, shelf: shelf("Ferry"))
    try await verify(renamed, title: "Ferry")
    try await vault.save(old, shelf: first, replacing: id)
    try await verify(old, title: "Harbour")
}
