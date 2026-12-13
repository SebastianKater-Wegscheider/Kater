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

@Test func localGuideBoundariesAndGaps() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "Asia/Kathmandu"))
    let date = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 23, minute: 47)))
    let window = GuideWindow(at: date, columns: 4, calendar: calendar)
    #expect(calendar.component(.minute, from: window.start) == 30)
    #expect(calendar.component(.day, from: window.ticks[1]) == 14)
    let offset = window.start.timeIntervalSince(instant)
    let early = listing("Early", offset - 100, offset + 1800)
    let slots = window.slots([
        listing("Expired", offset - 200, offset), early, early,
        listing("Overlap", offset + 1200, offset + 3600),
        listing("Late", offset + 5400, offset + 9000),
        listing("Later", offset + 7200, offset + 9000),
    ])
    #expect(slots.map(\.leading) == [0, 0.25, 0.75])
    #expect(slots.map(\.width) == [0.25, 0.25, 0.25])
    #expect(early.fraction(at: window.end) == 1)
    #expect(early.fraction(at: early.start.addingTimeInterval(-1)) == 0)
    let preview = GuidePreview.channels(at: date)
    #expect(preview.allSatisfy { $0.current(at: date) != nil && $0.next(at: date) != nil && $0.url.isFileURL })
    let order = ChannelOrder([preview[2], preview[0]])
    #expect(order.ordered(in: preview) == [preview[2], preview[0]])
    #expect(order.ordered(in: [preview[0], preview[1]]) == [preview[0]])
}

@Test func guideMetadataAndLogos() throws {
    let source = try Account(source: .playlist, address: "https://example.org/tv/list.m3u")
    let playlist = try IPTV(source).parse(
        Data(
            """
            #EXTINF:-1 tvg-logo="img/logo.png",First
            /one.ts
            #EXTINF:-1,Second
            /two.ts
            """.utf8))
    #expect(playlist.channels[0].logo?.absoluteString == "https://example.org/tv/img/logo.png")
    #expect(playlist.channels[1].logo == nil)
    for invalid in ["file:///etc/hosts", "http://example.org/img", "https://login@example.org/pic", ""] {
        #expect(IPTV.logo(invalid, relativeTo: source.address) == nil)
    }
    let xml = """
        <tv><channel id="a"><icon src="../a.png"/></channel>
        <programme channel="a" start="20270115070000 +0100" stop="20270115080000 +0100">
        <title> Original </title><title>Translation</title><sub-title>Part 2</sub-title>
        <desc><![CDATA[Ice & Fire]]></desc><category>Sport</category><icon src="/other.jpg"/></programme></tv>
        """
    let now = try #require(ISO8601DateFormatter().date(from: "2027-01-15T06:30:00Z"))
    let parsed = try Guide.schedule(Data(xml.utf8), ids: ["a"], source: source.address, now: now)
    let show = try #require(parsed.programmes["a"]?.first)
    #expect(parsed.logos["a"]?.absoluteString == "https://example.org/a.png")
    #expect(show.title == "Original" && show.subtitle == "Part 2")
    #expect(show.summary == "Ice & Fire" && show.category == "Sport")
    #expect(show.fraction(at: now) == 0.5)
}
