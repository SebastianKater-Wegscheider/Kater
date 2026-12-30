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
    #expect(fresh.guideFailed && fresh.guideRefreshAfter == instant.addingTimeInterval(1800))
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

@Test func programmeClockAtTheGuideBoundary() throws {
    var station = try #require(GuidePreview.channels(at: instant).first)
    station.programmes = [listing("Match Day", -1800, 0), listing("Extra Time", 0, 5400),
                          listing("Trackside", 5400, 7200)]
    let before = instant.addingTimeInterval(-1)
    #expect(station.current(at: before)?.title == "Match Day")
    #expect(station.next(at: before)?.title == "Extra Time")
    let current = try #require(station.current(at: instant))
    #expect(current.title == "Extra Time")
    #expect(current.fraction(at: instant) == 0)
    #expect(station.next(at: instant)?.title == "Trackside")
    station.programmes.remove(at: 1)
    #expect(station.current(at: instant) == nil)
    #expect(station.next(at: instant)?.title == "Trackside")
    station.programmes = []
    #expect(station.current(at: instant) == nil && station.next(at: instant) == nil)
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

@Test func guideFromTemporaryDownload() throws {
    let file = URL.temporaryDirectory.appending(component: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }
    let xml = """
        <tv><channel id="a"><icon src="../a.png"/></channel>
        <programme channel="a" start="20270115070000 +0100" stop="20270115080000 +0100">
        <title>Morning</title><desc>Light &amp; shade</desc></programme></tv>
        """
    let now = try #require(ISO8601DateFormatter().date(from: "2027-01-15T06:30:00Z"))
    let source = URL(string: "https://example.org/live/xmltv.php")
    try Data(xml.utf8).write(to: file)
    let guide = try Guide.schedule(file: file, ids: ["a"], source: source, now: now)
    #expect(guide.programmes["a"]?.first?.title == "Morning")
    #expect(guide.programmes["a"]?.first?.summary == "Light & shade")
    #expect(guide.logos["a"]?.absoluteString == "https://example.org/a.png")
    let compressed = try #require(
        Data(base64Encoded: "H4sIAAAAAAAC/7MpKbOzSc5IzMtLzVHITLFVKi5JLMnMz1PSt7PRB8oBANT36pQgAAAA"))
    try compressed.write(to: file)
    #expect(try Guide.schedule(file: file, ids: ["a"], source: source).programmes.isEmpty)
    try Data("<tv><programme>".utf8).write(to: file)
    #expect(throws: PlaybackIssue.invalidData) {
        try Guide.schedule(file: file, ids: ["a"], source: source)
    }
    let handle = try FileHandle(forWritingTo: file)
    defer { try? handle.close() }
    try handle.truncate(atOffset: UInt64(Guide.downloadLimit + 1))
    #expect(throws: PlaybackIssue.invalidData) {
        try Guide.schedule(file: file, ids: ["a"], source: source)
    }
}

@Test func xtreamOutputMatchesProviderCapabilities() {
    let both = ["ts", "m3u8"]
    #expect(IPTV.streamExtension(formats: both, limit: 1) == "ts")
    #expect(IPTV.streamExtension(formats: both, limit: 2) == "m3u8")
    #expect(IPTV.streamExtension(formats: both, limit: nil) == "m3u8")
    #expect(IPTV.streamExtension(formats: ["m3u8"], limit: 1) == "m3u8")
    #expect(IPTV.streamExtension(formats: ["ts"], limit: 2) == "ts")
}

@Test func xtreamWaitsOnlyForARecentlyClosedStream() async throws {
    var attempts = 0
    for deadline: ContinuousClock.Instant? in [nil, .now - .seconds(1)] {
        attempts = 0
        do {
            try await IPTV.waitForRelease(until: deadline) {
                attempts += 1
                return false
            }
            Issue.record("Occupied account was accepted")
        } catch PlaybackIssue.busy {}
        #expect(attempts == 1)
    }
    attempts = 0
    try await IPTV.waitForRelease(until: .now + .seconds(5)) {
        attempts += 1
        return attempts > 1
    }
    #expect(attempts == 2)
    attempts = 0
    do {
        try await IPTV.waitForRelease(until: .now + .seconds(5)) {
            attempts += 1
            throw PlaybackIssue.rejected
        }
        Issue.record("Rejected account was accepted")
    } catch PlaybackIssue.rejected {}
    #expect(attempts == 1)
}

@Test func packedGuideRoundTrip() throws {
    let source = try Account(source: .playlist, address: "https://example.org/tv/list.m3u")
    var stored = try shelf(source, key: "secret-guide-token")
    stored.playlistGuide = URL(string: "https://example.org/tv.xml.gz?token=signed-guide")
    var row = stored.channels[0]
    row.programmes = (0..<64).map { listing("Slot \($0)", Double($0 * 60), Double($0 * 60 + 60)) }
    stored.channels = (0...1024).map {
        Channel(id: "station-\($0)", name: row.name, group: row.group, guideID: row.guideID, url: row.url,
            programmes: row.programmes)
    }
    stored.favourites = ["station-1024"]
    stored.guideRefreshAfter = instant
    let key = Data(repeating: 71, count: 32)
    let data = try Vault.seal(stored, key: key)
    #expect(data.range(of: Data("secret-guide-token".utf8)) == nil)
    #expect(data.range(of: Data("signed-guide".utf8)) == nil)
    #expect(data.count < 1_000_000)
    let restored = try Vault.open(data, key: key)
    #expect(restored.favourites == stored.favourites)
    #expect(restored.guideRefreshAfter == instant)
    #expect(restored.playlistGuide == stored.playlistGuide)
    #expect(restored.channels == stored.channels)
    #expect(throws: (any Error).self) { try Vault.open(data.dropLast(), key: key) }
}

@Test func xtreamRespectsRateLimitsAndCancellation() async throws {
    var attempts = 0
    do {
        try await IPTV.waitForRelease(until: .now + .seconds(5)) {
            attempts += 1
            throw PlaybackIssue.busy
        }
        Issue.record("Rate limit was ignored")
    } catch PlaybackIssue.busy {}
    #expect(attempts == 1)
    let task = Task {
        try await IPTV.waitForRelease(until: .now + .seconds(5)) { false }
    }
    task.cancel()
    do {
        try await task.value
        Issue.record("Cancelled switch was accepted")
    } catch is CancellationError {}
}

@Test func streamedGuideVerifiesGzipBeforePublishing() throws {
    // Includes 150,000 spaces so the XML exceeds two inflate buffers.
    let bytes = try #require(Data(base64Encoded: "H4sIAAAAAAAC/+3NTQqCUACF0a2I0wY+A6ng6RZag4RU4B/2cP0ZQbiCRueMLnyDG9PaZAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAD8RZyX6b60w9Blt0c7jl1f522evVK7pDo/huMplGUVzqEKITuEzSdO865ddq2J6Zn6rrmOXSy+Mxa/i22ntXkDA4JMY2dKAgA="))
    let file = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }
    try bytes.write(to: file)
    let guide = try Guide.schedule(file: file, ids: ["a"], source: nil, now: instant)
    #expect(guide.programmes["a"]?.first?.title == "One")
    var corrupt = bytes
    corrupt[bytes.count - 5] ^= 1
    for invalid in [corrupt, Data(bytes.dropLast()), bytes + Data([1])] {
        try invalid.write(to: file)
        #expect(throws: PlaybackIssue.invalidData) {
            try Guide.schedule(file: file, ids: ["a"], source: nil, now: instant)
        }
    }
    #expect(throws: PlaybackIssue.invalidData) { try Guide.uncompressed(bytes, limit: 131072) }
}

@Test func partialGuideKeepsUncoveredChannelsAndArchive() throws {
    let source = try Account(source: .playlist, address: "https://example.org/tv/list.m3u")
    var stored = try shelf(source)
    stored.updated = instant
    stored.channels[0].catchUp = CatchUp(mode: "default", days: "1", template: "/{start}")
    stored.favourites = [stored.channels[1].id]
    let past = listing("Replay", -600, -100)
    let game = listing("Game", 0, 1000)
    let post = listing("Interview", 1000, 2000)
    let later = listing("Later", 2000, 3000)
    let other = listing("Other", 0, 4000)
    stored.applyGuide(["a": [past, game, post, later], "b": [other]], now: instant)
    let overtime = listing("Game", 0, 1300)
    let result: Guide.Schedule = (["a": [overtime]], [:])
    let changed = try stored.mergeGuide(result, now: instant)
    #expect(changed)
    #expect(stored.channels[0].programmes == [past, overtime, later])
    #expect(stored.channels[1].programmes == [other])
    #expect(stored.favourites == [stored.channels[1].id])
    let repeated = try stored.mergeGuide(result, now: instant.addingTimeInterval(10))
    #expect(!repeated)
    #expect(stored.canRefreshGuide(for: source, now: instant))
    #expect(!stored.canRefreshGuide(for: source, now: instant.addingTimeInterval(43200)))
    let otherAccount = try Account(source: .playlist, address: source.address.absoluteString)
    #expect(!stored.canRefreshGuide(for: otherAccount, now: instant))
    var expiring = Shelf()
    expiring.updated = instant
    expiring.channels = try IPTV(source).parse(Data("#EXTINF:-1,One\n/a.ts?expires=1800000030".utf8)).channels
    #expect(!expiring.canRefreshGuide(for: source, now: instant))
}

@Test func retryingUnchangedListingsClearsGuideWarning() throws {
    let account = try Account(source: .playlist, address: "https://example.org/list.m3u")
    var saved = try shelf(account)
    let schedule = ["a": [listing("Alpine Cup", 0, 3600)]]
    saved.applyGuide(schedule, now: instant)
    saved.guideFailed = true
    let channels = saved.channels
    let retry = instant.addingTimeInterval(60)

    // The UI needs the recovered state even if the provider returns the same schedule.
    let changed = try saved.mergeGuide((schedule, [:]), now: retry)
    #expect(changed)
    #expect(!saved.guideFailed)
    #expect(saved.guideLastUpdated == retry)
    #expect(saved.channels == channels)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["KATER_FILE_PORT"] != nil))
func guideRefreshLoopback() async throws {
    let port = try #require(ProcessInfo.processInfo.environment["KATER_FILE_PORT"])
    let base = "http://127.0.0.1:\(port)"
    let source = try Account(source: .playlist, address: base + "/lineup")
    let client = IPTV(source)
    var stored = try await client.load()
    #expect(stored.channels.first?.programmes.first?.title == "Fiction")
    let update = try #require(try await client.refreshGuide(stored))
    #expect(!update.changed)
    #expect(update.shelf.updated == stored.updated)
    for endpoint in ["/guide", "/denied", "/broken"] {
        stored.playlistGuide = URL(string: base + endpoint)
        let failed = try #require(try await client.refreshGuide(stored))
        #expect(failed.shelf.guideFailed && failed.shelf.channels == stored.channels)
        #expect(failed.shelf.guideRefreshAfter != nil)
    }
    // The full refresh got new channels but no listings. The next scheduled
    // request should fetch just the guide and keep the selected station.
    let account = try Account(source: .playlist, address: base + "/lineup", guide: base + "/recovering-guide")
    let provider = IPTV(account)
    let start = Date.now
    var pending = try await provider.load()
    let station = try #require(pending.channels.first)
    pending.favourites = [station.id]
    #expect(pending.guideFailed && pending.guideLastUpdated == nil)
    let due = try #require(pending.guideRefreshAfter)
    #expect(due >= start.addingTimeInterval(1800) && due <= Date.now.addingTimeInterval(1800))
    var prior = pending
    prior.applyGuide(["a": [Programme(title: "Saved", start: start, end: start.addingTimeInterval(3600))]], now: start)
    pending.keepAvailableListings(from: prior)
    #expect(pending.guideRefreshAfter == due && pending.guideLastUpdated == start)
    #expect(pending.channels.first?.programmes.first?.title == "Saved")
    let recovered = try #require(try await provider.refreshGuide(pending, now: due))
    #expect(recovered.changed && !recovered.shelf.guideFailed)
    #expect(recovered.shelf.channels.first?.programmes.first?.title == "Fiction")
    #expect(recovered.shelf.favourites == [station.id])
    #expect(recovered.shelf.guideLastUpdated == due)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["KATER_FILE_PORT"] != nil))
func catalogueXtreamLoopback() async throws {
    actor Recorder {
        var steps: [IPTV.XtreamStep] = []
        func record(_ step: IPTV.XtreamStep) { steps.append(step) }
    }
    let port = try #require(ProcessInfo.processInfo.environment["KATER_FILE_PORT"])
    let base = "http://127.0.0.1:\(port)"
    func provider(_ username: String) throws -> IPTV {
        IPTV(try Account(source: .xtream, address: base, guide: base + "/guide", username: username))
    }

    let progress = Recorder()
    let shelf = try await provider("sample").load { await progress.record($0) }
    #expect(shelf.channels.map(\.name) == ["City News", "Field One"])
    #expect(shelf.guideFailed)
    let lineup: [IPTV.XtreamStep] = [.signingIn, .groups, .channels]
    #expect(await progress.steps == lineup + [.guide(channels: 2), .preparing(channels: 2)])

    let empty = Recorder()
    await #expect(throws: PlaybackIssue.invalidData) {
        try await provider("empty").load { await empty.record($0) }
    }
    #expect(await empty.steps == lineup)

    let cancelled = Recorder()
    let task = Task {
        try await provider("sample").load { step in
            await cancelled.record(step)
            if step == .groups { withUnsafeCurrentTask { $0?.cancel() } }
        }
    }
    await #expect(throws: CancellationError.self) { try await task.value }
    #expect(await cancelled.steps == [.signingIn, .groups])
}
