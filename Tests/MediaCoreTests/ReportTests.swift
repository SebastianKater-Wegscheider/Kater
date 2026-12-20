import CryptoKit
import Foundation
import Testing

@testable import MediaCore

@Test func reportContainsOnlySelectedMetadata() throws {
    let report = PlaybackReport(
        route: .relay, state: .failed, issue: .busy, connected: [.playlist, .jellyfin],
        issues: [.jellyfin: .rejected], missingGuides: [.playlist], pending: true,
        build: [
            "CFBundleShortVersionString": "0.1.0", "CFBundleVersion": "2",
            "PlayerRevision": "1234abcd5678", "SourceUser": "private-user",
        ])
    #expect(report.text.hasPrefix("Kater 0.1.0 (2) · 1234abcd5678"))
    #expect(report.text.contains("MPEG-TS relay"))
    #expect(report.text.contains("M3U · Guide unavailable"))
    #expect(report.text.contains("Jellyfin · Progress pending"))
    #expect(!report.text.contains("private-user"))
    #expect(!report.text.contains("Xtream"))
    let invalid = PlaybackReport(
        route: .none, state: .idle, issue: nil, connected: [], issues: [:], missingGuides: [], pending: false,
        build: [
            "CFBundleShortVersionString": "https://example.org", "CFBundleVersion": "2\nprivate-user",
            "PlayerRevision": "token=example",
        ])
    #expect(invalid.text.hasPrefix("Kater development (local)"))
    #expect(!invalid.text.contains("example"))
    #expect(!invalid.text.contains("private-user"))
}

@Test func reportsAndConfigurationOmitProviderCredentials() throws {
    let secrets = ["PlexPrivateFlag", "EmbyPrivateFlag", "QuickConnectPrivateFlag", "SignaturePrivateFlag",
                   "XtreamPrivateFlag", "PlaylistPrivateFlag"]
    var plex = try Account(source: .plex, address: "https://plex.example", secret: secrets[0], userID: "8")
    plex.plexLink = PlexPairing.Link(serverID: "fixture", device: UUID())
    let accounts = [
        plex, try Account(source: .emby, address: "https://emby.example", secret: secrets[1], userID: "7"),
        try Account(source: .jellyfin, address: "https://server.example", secret: secrets[2], userID: "9"),
        try Account(source: .playlist, address: "https://tv.example/live/user/\(secrets[4])/1.ts?sig=\(secrets[3])",
                    guide: "https://tv.example/\(secrets[5])/guide.xml"),
        try Account(source: .xtream, address: "https://tv.example", username: "viewer", secret: secrets[4])
    ]
    var shelf = Shelf()
    shelf.playlistGuide = URL(string: "https://tv.example/guide.xml?token=\(secrets[5])")
    let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
    let snapshot = try ConfigurationSnapshot(connections: accounts,
        libraries: Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, shelf) }),
        ephemeral: [], defaults: defaults, matchingKey: SymmetricKey(size: .bits256))
    let serialized = String(decoding: try JSONEncoder().encode(snapshot), as: UTF8.self)
    let headers = ["X-Plex-Token: ", "X-Emby-Token: ", "secret=", "?signature=", "/live/viewer/", "api_key="]
    for (field, secret) in zip(headers, secrets) {
        let marker = field + secret
        let report = PlaybackReport(route: .transport, state: .failed, issue: .offline, connected: [],
            issues: [:], missingGuides: [], pending: false, build: [
                "CFBundleShortVersionString": marker, "CFBundleVersion": marker, "PlayerRevision": marker,
                "description": marker])
        #expect(!report.text.contains(secret))
        #expect(!serialized.contains(secret))
    }
}
