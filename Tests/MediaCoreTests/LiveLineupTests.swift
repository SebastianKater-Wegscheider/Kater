import Foundation
import Testing
@testable import MediaCore

private func liveFixture(_ lines: [(String, String)]) throws -> [Channel] {
    let source = try Account(source: .playlist, address: "https://example.invalid/list.m3u")
    let playlist = lines.enumerated().map { i, line in
        "#EXTINF:-1 group-title=\"\(line.0)\",\(line.1)\n/\(i).ts\n"
    }.joined()
    return try IPTV(source).parse(Data(("#EXTM3U\n" + playlist).utf8)).channels
}

@Test func dividersBecomeScopedHeadingsAndNeverEnterTheZapOrder() async throws {
    let input = try liveFixture([("Sports", "### League HD/4K ###"), ("News", "News #1"),
        ("Sports", "Field 1"), ("Sports", "Sport #3"), ("Sports", "### Unbalanced")])
    let index = StationIndex(input)
    #expect(index.headings == [input[2].id: "League HD/4K"])
    #expect(index[input[0].id] == nil)
    #expect(index.channels.count == 4)
    #expect(index.liveGroups.count == 2)
    #expect(try await index.findChannels("League").isEmpty)
    #expect(ChannelOrder(index.channels).neighbour(of: input[4].id, forward: true) == input[1].id)
    var settings = LivePreferences()
    settings.original = true
    let restored = StationIndex(input, preferences: settings)
    #expect(restored.channels == input)
    #expect(restored.headings.isEmpty)
    #expect(restored[input[0].id]?.url == input[0].url)
}

@Test func sameGroupNameStaysSeparateAcrossSourcesAndPreferencesAreScoped() throws {
    let a = try liveFixture([("Sport", "Match 1"), ("Local", "News")])
    let b = try liveFixture([("Sport", "Match 1")])
    let index = StationIndex(a + b)
    #expect(index.liveGroups.map(\.raw) == ["Sport", "Local", "Sport"])
    let group = index.liveGroups[0]
    let other = index.liveGroups[2]
    #expect(group.id != other.id)
    #expect(index.liveChannels(in: group.id, favourites: [], recent: []) == [a[0]])
    var settings = LivePreferences()
    settings.scope = other.id
    settings.pinned = [group.id, other.id]
    settings.positions = [group.id: a[0].id, other.id: b[0].id]
    settings.visited(a[0].id)
    settings.visited(b[0].id)
    settings.visited(a[0].id)
    #expect(index.liveChannels(in: LivePreferences.recent, favourites: [], recent: settings.recentIDs) == [a[0], b[0]])
    let pruned = settings.restricted(to: [try #require(group.source)])
    #expect(pruned.pinned == [group.id])
    #expect(pruned.positions == [group.id: a[0].id])
    #expect(pruned.scope.isEmpty && pruned.recentIDs == [a[0].id])
    #expect(pruned.visits == [a[0].id: 2])
}

@Test func encryptedLiveSettingsSurviveRelaunchWithoutEmbeddingTheGuide() async throws {
    let service = "test.live." + UUID().uuidString
    let vault = Vault(service: service)
    var state = LivePreferences()
    state.pinned = ["Private station"]
    state.visited("sample")
    try await vault.saveLivePreferences(state)
    let fresh = Vault(service: service)
    #expect(try await fresh.livePreferences() == state)
    let url = URL.applicationSupportDirectory.appending(component: service).appending(component: "live.v1")
    let bytes = try Data(contentsOf: url)
    #expect(bytes.range(of: Data("Private station".utf8)) == nil)
    try await vault.saveLivePreferences(.init())
    #expect(try await fresh.livePreferences() == LivePreferences())
    #expect(!FileManager.default.fileExists(atPath: url.path))
    try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
}
