// SPDX-License-Identifier: MPL-2.0
import Foundation
import Testing
@testable import MediaCore

@Test func scheduleSearchRetainsChannelOrderWhenListingsExpire() async throws {
    let boundary = Date(timeIntervalSince1970: 1_800_000_000)
    let before = boundary.addingTimeInterval(-1)
    let source = UUID().uuidString
    let current = Programme(title: "Field finals", start: boundary.addingTimeInterval(-1800), end: boundary)
    let next = Programme(title: "Extra time", start: boundary, end: boundary.addingTimeInterval(1800))
    func station(_ name: String, shows: [Programme]) -> Channel {
        var channel = Channel(id: "\(source)/\(name)", name: name, group: "League", guideID: "", url: URL(fileURLWithPath: "/dev/null"))
        channel.programmes = shows
        return channel
    }
    let one = station("Field 1", shows: [current, next])
    let two = station("Arena", shows: [current, next])
    let three = station("Field 3", shows: [])
    let group = [three, two, one]
    let index = StationIndex([one, two, three])

    for schedule in [false, true] {
        let start = try await index.search("Field", in: group, now: before, includeChannelSchedule: schedule)
        #expect(start.map(\.channel.id) == group.map(\.id))
        #expect(start.map { $0.shows.map(\.title) } == [[], [current.title], schedule ? [current.title, next.title] : [current.title]])

        let updated = try await index.search("Field", in: group, now: boundary, includeChannelSchedule: schedule)
        #expect(updated.map(\.channel.id) == [three.id, one.id])
        #expect(updated.map { $0.shows.map(\.title) } == [[], schedule ? [next.title] : []])
    }
}
