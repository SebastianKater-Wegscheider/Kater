import Foundation
import Testing

@testable import MediaCore

@Test func jellyfinEventHandshakeAndFiltering() throws {
    let account = try Account(source: .jellyfin, address: "https://example.invalid:3434/media/",
        secret: "test-session", userID: "u")
    let client = Jellyfin(account)
    let request = try client.eventRequest()
    #expect(request.url?.absoluteString == "wss://example.invalid:3434/media/socket")
    #expect(request.value(forHTTPHeaderField: "Authorization") == client.authorization)
    let local = try Account(source: .jellyfin, address: "http://localhost:8096", secret: "session", userID: "u")
    #expect(try Jellyfin(local).eventRequest().url?.absoluteString == "ws://localhost:8096/socket")
    let other = try Account(source: .emby, address: "https://example.invalid", secret: "session", userID: "u")
    #expect(throws: PlaybackIssue.unsupported) { try Jellyfin(other).eventRequest() }
    typealias Event = Jellyfin.LibraryEvent
    #expect(Event.parse(Data(#"{"MessageType":"LibraryChanged","Data":{"ItemsRemoved":["a"]}}"#.utf8)) == .changed)
    #expect(Event.parse(Data(#"{"MessageType":"ForceKeepAlive","Data":30}"#.utf8)) == .keepAlive(15))
    #expect(Event.parse(Data(#"{"MessageType":"UserDataChanged"}"#.utf8)) == nil)
    #expect(Event.parse(Data("broken".utf8)) == nil)
}

@Test func jellyfinProbeFindsReplacementsDatesAndBackfills() throws {
    let account = try Account(source: .jellyfin, address: "https://example.invalid")
    var shelf = Shelf()
    let item = try JSONDecoder().decode(Jellyfin.Item.self,
        from: Data(#"{"Id":"x","Type":"Movie","DateCreated":"2026-04-03T00:00:00Z"}"#.utf8))
    shelf.films = [item.film(account)]
    func reload(_ page: String) throws -> Bool { try Jellyfin.needsReload(Data(page.utf8), comparedTo: shelf) }
    #expect(try !reload(#"{"Items":[{"Id":"x","DateCreated":"2026-04-03T00:00:00Z"}],"TotalRecordCount":1}"#))
    #expect(try reload(#"{"Items":[{"Id":"x","DateCreated":"2026-04-03T00:00:00Z"}],"TotalRecordCount":2}"#))
    #expect(try reload(#"{"Items":[{"Id":"y","DateCreated":"2026-04-03T00:00:00Z"}],"TotalRecordCount":1}"#))
    #expect(try reload(#"{"Items":[{"Id":"x","DateCreated":"2026-04-04T00:00:00Z"}],"TotalRecordCount":1}"#))
    #expect(try reload(#"{"Items":[],"TotalRecordCount":0}"#))
    #expect(try reload(#"{"Items":[]}"#))
}

@Test(.timeLimit(.minutes(1))) @MainActor func jellyfinTriggersMergeAndStop() async throws {
    let account = try Account(source: .jellyfin, address: "https://example.invalid")
    let (events, signal) = AsyncStream<JellyfinUpdates.Trigger>.makeStream()
    let (hold, release) = AsyncStream<Void>.makeStream()
    var seen = [JellyfinUpdates.Trigger]()
    let updates = JellyfinUpdates(account: account, coalescing: .milliseconds(20)) { reason in
        seen.append(reason)
        signal.yield(reason)
        if seen.count == 1 {
            // Hold the first refresh open until the test has queued the second burst.
            var gate = hold.makeAsyncIterator()
            _ = await gate.next()
        }
    }
    defer {
        release.finish()
        updates.stop()
    }
    updates.request(.poll)
    updates.request(.change)
    updates.request(.activation)
    updates.request(.change)
    var iterator = events.makeAsyncIterator()
    let first = await iterator.next()
    try #require(first == .change)
    updates.request(.activation)
    updates.request(.poll)
    release.finish()
    let second = await iterator.next()
    try #require(second == .activation)
    updates.stop()
    updates.request(.change)
    try await Task.sleep(for: .milliseconds(60))
    #expect(seen == [.change, .activation])
}

@Test(.timeLimit(.minutes(1))) @MainActor func jellyfinTimerOnlyRunsWhileObserving() async throws {
    let account = try Account(source: .jellyfin, address: "https://example.invalid")
    let (events, signal) = AsyncStream<JellyfinUpdates.Trigger>.makeStream()
    var seen = [JellyfinUpdates.Trigger]()
    let updates = JellyfinUpdates(account: account, interval: .milliseconds(40)) { reason in
        seen.append(reason)
        signal.yield(reason)
    }
    defer { updates.stop() }
    var iterator = events.makeAsyncIterator()
    let first = await iterator.next()
    try #require(first == .poll)
    updates.stop()
    let count = seen.count
    try await Task.sleep(for: .milliseconds(90))
    #expect(count > 0 && seen.count == count && seen.allSatisfy { $0 == .poll })
}

@Test func jellyfinAutomaticReadKeepsPendingProgressOnlyForExistingItems() throws {
    let account = try Account(source: .jellyfin, address: "https://example.invalid")
    var old = Shelf()
    for id in ["a", "removed", "b"] {
        let item = try JSONDecoder().decode(Jellyfin.Item.self,
            from: Data("{\"Id\":\"\(id)\",\"Type\":\"Movie\"}".utf8))
        old.films.append(item.film(account))
    }
    old.resumeIDs = old.films.map(\.id)
    var latest = Shelf()
    latest.films = [old.films[0], old.films[2]]
    latest.resumeIDs = [old.films[2].id]
    old.films[0].position = 60
    old.films[2].position = 170
    latest.films[1].position = 200
    latest.keepJellyfinProgress(from: old, protecting: ["a", "removed"])
    #expect(latest.films.map(\.position) == [60, 200])
    #expect(latest.resumeIDs == [account.mediaID("a"), account.mediaID("b")])
}
