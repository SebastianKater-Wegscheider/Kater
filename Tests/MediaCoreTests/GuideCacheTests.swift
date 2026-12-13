import Foundation
import Testing

@testable import MediaCore

private let instant = Date(timeIntervalSince1970: 1_800_000_000)
private func listing(_ title: String, _ start: TimeInterval, _ end: TimeInterval) -> Programme {
    Programme(title: title, start: instant.addingTimeInterval(start), end: instant.addingTimeInterval(end))
}

private func shelf(_ source: Account, key: String = "fresh") throws -> Shelf {
    var shelf = Shelf()
    let content = """
        #EXTM3U x-tvg-url="../guides/schedule.xml.gz"
        #EXTINF:-1 tvg-id="a",One
        /station/one.ts?key=\(key)
        #EXTINF:-1 tvg-id="b",Two
        /station/two.ts
        """
    let playlist = try IPTV(source).parse(Data(content.utf8))
    #expect(playlist.guide?.absoluteString == "https://example.org/guides/schedule.xml.gz")
    shelf.channels = playlist.channels
    return shelf
}

@Test func guideFailurePreservesOnlyRelevantListings() throws {
    let source = try Account(source: .playlist, address: "https://example.org/tv/list.m3u")
    var old = try shelf(source, key: "old")
    let previous = listing("Before", -200, 0)
    let current = listing("Live", 0, 3600)
    let next = listing("After", 3600, 7200)
    let loaded = instant.addingTimeInterval(-120)
    old.applyGuide(["a": [previous, current, next], "b": [previous]], now: loaded)
    var fresh = try shelf(source)
    fresh.guideFailed = true
    fresh.keepAvailableListings(from: old, now: instant)
    #expect(fresh.channels[0].programmes == [current, next])
    #expect(fresh.channels[0].url.query == "key=fresh")
    #expect(fresh.channels[1].programmes.isEmpty)
    #expect(fresh.guideLastUpdated == loaded)
    #expect(fresh.guideFailed && fresh.guideRefreshAfter == nil)
    var second = try shelf(source)
    second.guideFailed = true
    second.keepAvailableListings(from: fresh, now: next.start)
    #expect(second.guideLastUpdated == loaded)
    #expect(second.channels[0].programmes == [next])
    var expired = try shelf(source)
    expired.guideFailed = true
    expired.keepAvailableListings(from: second, now: next.end)
    #expect(expired.guideLastUpdated == nil)
    #expect(expired.channels[0].programmes.isEmpty)
    let replacement = try Account(source: .playlist, address: source.address.absoluteString)
    var other = try shelf(replacement)
    other.guideFailed = true
    other.keepAvailableListings(from: old, now: instant)
    #expect(other.guideLastUpdated == nil)
    #expect(other.channels.allSatisfy { $0.programmes.isEmpty })
    var cancelled = try shelf(source)
    cancelled.applyGuide([:], now: instant)
    cancelled.keepAvailableListings(from: old, now: instant)
    #expect(cancelled.channels.allSatisfy { $0.programmes.isEmpty })
    #expect(cancelled.guideLastUpdated == instant)
}

@Test func guideRefreshWindowAndInvalidResponse() throws {
    let source = try Account(source: .playlist, address: "https://example.org/tv/list.m3u")
    var fresh = try shelf(source)
    #expect(fresh.guideRefreshAfter == nil)
    for (end, due) in [(300, 1800), (7200, 3600), (172800, 14400)] {
        fresh.applyGuide(["a": [listing("Live", 0, Double(end))]], now: instant)
        #expect(fresh.guideRefreshAfter == instant.addingTimeInterval(Double(due)))
    }
    for text in ["<html>Login</html>", "<response><tv/></response>", "<tv><programme>"] {
        #expect(throws: PlaybackIssue.self) {
            _ = try Guide.read(Data(text.utf8), ids: ["a"], now: instant)
        }
    }
    #expect(try Guide.read(Data("<tv/>".utf8), ids: ["a"], now: instant).isEmpty)
    // Older encrypted caches lack the two new optional date fields.
    let old = try JSONEncoder().encode(Shelf())
    let restored = try JSONDecoder().decode(Shelf.self, from: old)
    #expect(restored.guideLastUpdated == nil)
    #expect(restored.guideRefreshAfter == nil)
}
