// SPDX-License-Identifier: MPL-2.0
import Foundation
import Testing
@testable import MediaCore

@Test func searchRefreshDropsOnlyExpiredProgrammeMatches() async throws {
    let change = Date(timeIntervalSince1970: 1_800_000_000)
    let before = change.addingTimeInterval(-1)
    let fixture = URL(fileURLWithPath: "/dev/null")
    let source = UUID().uuidString
    let station = Channel(id: "\(source)/field", name: "Field 31 HD", group: "League", guideID: "", url: fixture)
    var match = Channel(id: "\(source)/arena", name: "Arena", group: "League", guideID: "", url: fixture)
    match.programmes = [Programme(title: "Field finals", start: change.addingTimeInterval(-1800), end: change)]
    let index = StationIndex([station, match])
    #expect(index.visibleGroups.count == 1)
    let scope = try #require(index.visibleGroups.first?.id)
    let global = try await index.search("Field", now: before)
    let local = try await index.liveSearch("Field", scope: scope, preferences: .init(), favourites: [], now: before)
    #expect(global.map(\.channel.id) == [station.id, match.id])
    #expect(local.stations.map(\.id) == [station.id, match.id])
    #expect(local.programmes[match.id]?.title == "Field finals")

    let updated = try await index.search("Field", now: change)
    let refreshed = try await index.liveSearch("Field", scope: scope, preferences: .init(), favourites: [], now: change)
    #expect(updated.map(\.channel.id) == [station.id])
    #expect(refreshed.stations.map(\.id) == [station.id])
    #expect(refreshed.programmes.isEmpty)
}
