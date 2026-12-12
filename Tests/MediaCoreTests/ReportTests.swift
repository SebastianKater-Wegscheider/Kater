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
    #expect(report.text.hasPrefix("Player 0.1.0 (2) · 1234abcd5678"))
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
    #expect(invalid.text.hasPrefix("Player development (local)"))
    #expect(!invalid.text.contains("example"))
    #expect(!invalid.text.contains("private-user"))
}
