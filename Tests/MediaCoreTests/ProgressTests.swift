import Foundation
import Testing

@testable import MediaCore

private actor ProgressFixture: ProgressServer {
    enum Mode { case online, offline, lostReply, stalled }
    private var mode = Mode.online
    private var continuation: CheckedContinuation<Void, Never>?
    private var version = 0
    private var state = WatchState(PlaybackPositionTicks: 0, LastPlayedDate: nil, PlayCount: 0, Played: false)
    private(set) var posted: [Int] = []
    private(set) var events: [Jellyfin.Event] = []
    var stalled: Bool { continuation != nil }

    func set(_ mode: Mode) {
        self.mode = mode
        continuation?.resume()
        continuation = nil
    }

    func move(to position: Int, watched: Bool = false) {
        version += 1
        state = WatchState(
            PlaybackPositionTicks: Int64(position) * 10_000_000, LastPlayedDate: String(version),
            PlayCount: 1, Played: watched)
    }

    func watchState(_ item: String) async throws -> WatchState {
        if mode == .offline { throw PlaybackIssue.offline }
        return state
    }

    func send(_ event: Jellyfin.Event, record: ProgressRecord, paused: Bool) async throws {
        if mode == .stalled { await withCheckedContinuation { continuation = $0 } }
        if mode == .offline { throw PlaybackIssue.offline }
        posted.append(Int(record.seconds))
        events.append(event)
        move(to: Int(record.seconds))
        if mode == .lostReply { throw PlaybackIssue.offline }
    }
}

private func sample(_ id: UUID, local: Bool = false) throws -> Ticket {
    let film = Film(
        id: id.uuidString + "/item", itemID: "item", title: "Test", series: nil, seriesID: nil,
        episode: nil, overview: "", position: 0, duration: 1500, imageID: nil, year: nil)
    return Ticket(
        item: film, url: local ? URL(fileURLWithPath: "/sample.mp4") : try #require(URL(string: "https://example.org/video?token=synthetic")),
        session: "test-session", mediaSource: "test-media", route: .direct, audio: [], captions: [],
        audioIndex: 1, captionIndex: 3)
}

@MainActor private func offlineStop() async throws -> (ProgressJournal, ProgressFixture, Ticket) {
    let id = UUID()
    let ticket = try sample(id)
    let server = ProgressFixture()
    let history = ProgressJournal(server: server, accountID: id, vault: nil)
    _ = try await history.startingPosition("item")
    history.submit(.play, ticket: ticket, seconds: 100, paused: false)
    await history.flush()
    await server.set(.offline)
    history.submit(.progress, ticket: ticket, seconds: 150, paused: false)
    await history.flush()
    history.submit(.stop, ticket: ticket, seconds: 155, paused: true)
    await history.flush()
    #expect(history.needsRetry)
    #expect(!history.keepsOnDisk)
    #expect(history.positions.first?.local == 155)
    await server.set(.online)
    return (history, server, ticket)
}

@Test @MainActor func offlineStopOnlyReplaysOnce() async throws {
    let (history, server, _) = try await offlineStop()
    try await history.retryPending()
    try await history.retryPending()
    #expect(await server.posted == [100, 155])
    #expect(history.positions.isEmpty)
    #expect(try await history.startingPosition("item") == 155)
}

@Test @MainActor func remoteRewindAndStaleChoice() async throws {
    let (history, server, _) = try await offlineStop()
    await server.move(to: 50)
    try await history.retryPending()
    let option = try #require(history.positions.first)
    #expect(option.remote?.seconds == 50)
    #expect(!history.needsRetry)
    do {
        _ = try await history.startingPosition("item")
        Issue.record("Playback silently overwrote a conflicting position")
    } catch PlaybackIssue.progressConflict {}
    await server.move(to: 80)
    try await history.resolve(option, preferLocal: true)
    let changed = try #require(history.positions.first)
    #expect(changed.remote?.seconds == 80)
    #expect(await server.posted == [100])
    try await history.resolve(changed, preferLocal: true)
    #expect(await server.posted == [100, 155])
    #expect(history.positions.isEmpty)
}

@Test @MainActor func keepWatchedFromServer() async throws {
    let (history, server, _) = try await offlineStop()
    await server.move(to: 0, watched: true)
    try await history.retryPending()
    let option = try #require(history.positions.first)
    #expect(option.remote?.Played == true)
    try await history.resolve(option, preferLocal: false)
    #expect(try await history.startingPosition("item") == 0)
    #expect(await server.posted == [100])
}

@Test @MainActor func newerSessionAtSameBaselineTime() async throws {
    let (history, server, _) = try await offlineStop()
    await server.move(to: 100)
    try await history.retryPending()
    #expect(history.positions.first?.remote?.seconds == 100)
    #expect(await server.posted == [100])
}

@Test @MainActor func lostReplyAndForeignTicket() async throws {
    let id = UUID()
    let server = ProgressFixture()
    let history = ProgressJournal(server: server, accountID: id, vault: nil)
    _ = try await history.startingPosition("item")
    let ticket = try sample(id)
    history.submit(.play, ticket: ticket, seconds: 5, paused: false)
    await history.flush()
    await server.set(.lostReply)
    history.submit(.stop, ticket: ticket, seconds: 110, paused: true)
    await history.flush()
    #expect(history.needsRetry)
    await server.set(.online)
    try await history.retryPending()
    history.submit(.stop, ticket: try sample(UUID()), seconds: 350, paused: true)
    history.submit(.stop, ticket: ticket, seconds: .infinity, paused: true)
    await history.flush()
    #expect(history.positions.isEmpty)
    #expect(await server.posted == [5, 110])
}

private actor PlexTimeline {
    private(set) var posted: [Int] = []
    private var offset = 0
    private var views = 0

    func move(by milliseconds: Int) { offset += milliseconds }
    func markWatched() { offset = 0; views += 1 }

    func respond(_ request: URLRequest) throws -> Data {
        let url = try #require(request.url)
        switch url.path {
        case "/library/metadata/42":
            return Data(#"""
                {"MediaContainer":{"Metadata":[{"ratingKey":"42","type":"movie","title":"Test",
                  "viewOffset":\#(offset),"viewCount":\#(views)}]}}
                """#.utf8)
        case "/:/timeline":
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
            let time = try #require(query?.first { $0.name == "time" }?.value)
            offset = try #require(Int(time))
            posted.append(offset)
            if posted.count == 1 { throw PlaybackIssue.offline }
            return Data()
        default: throw PlaybackIssue.invalidAddress
        }
    }
}

@MainActor private func lostPlexReply(_ event: ProgressEvent, seconds: Double = 1122.123456)
    async throws -> (ProgressJournal, PlexTimeline, Ticket)
{
    var account = try Account(source: .plex, address: "https://example.invalid", secret: "fixture", userID: "7")
    account.plexLink = PlexPairing.Link(serverID: "fixture", device: UUID())
    let timeline = PlexTimeline()
    let server = PlexServer(account) { try await timeline.respond($0) }
    let history = ProgressJournal(server: server, accountID: account.id, vault: nil)
    let film = Film(id: account.mediaID("42"), itemID: "42", title: "Test", series: nil, seriesID: nil,
                    episode: nil, overview: "", position: 0, duration: 1500, imageID: nil, year: nil)
    let ticket = Ticket(item: film, url: account.address, session: UUID().uuidString, mediaSource: "1",
                        route: .direct, audio: [], captions: [], audioIndex: nil, captionIndex: -1)
    _ = try await history.startingPosition("42")
    history.submit(event, ticket: ticket, seconds: seconds, paused: true)
    await history.flush()
    #expect(history.networkFailed)
    return (history, timeline, ticket)
}

@Test(arguments: [-1, 0, 1]) @MainActor func plexLostStopReply(_ delta: Int) async throws {
    let (history, timeline, _) = try await lostPlexReply(.stop)
    await timeline.move(by: delta)
    try await history.retryPending()
    if delta == 0 {
        #expect(!history.networkFailed && history.positions.isEmpty)
        #expect(try await history.startingPosition("42") == 1122.123)
    } else {
        let conflict = try #require(history.positions.first)
        #expect(conflict.local == 1122.123456)
        #expect(conflict.remote?.seconds == Double(1_122_123 + delta) / 1000)
    }
    #expect(await timeline.posted == [1_122_123])
}

@Test(arguments: [false, true]) @MainActor func plexLostReplyAtStart(_ watched: Bool) async throws {
    let (history, timeline, _) = try await lostPlexReply(.stop, seconds: 0.0007)
    if watched { await timeline.markWatched() }
    try await history.retryPending()
    if watched { #expect(history.positions.first?.remote?.Played == true) }
    else { #expect(!history.networkFailed && history.positions.isEmpty) }
    #expect(await timeline.posted == [0])
}

@Test @MainActor func plexLostPauseReply() async throws {
    let (history, timeline, ticket) = try await lostPlexReply(.progress)
    history.submit(.progress, ticket: ticket, seconds: 1122.123456, paused: true)
    await history.flush()
    #expect(!history.networkFailed && history.positions.isEmpty)
    #expect(await timeline.posted == [1_122_123, 1_122_123])
}

@Test @MainActor func tickProgressPreservesSubmillisecondConflict() async throws {
    let id = UUID(), server = ProgressFixture()
    let history = ProgressJournal(server: server, accountID: id, vault: nil)
    _ = try await history.startingPosition("item")
    await server.set(.lostReply)
    history.submit(.stop, ticket: try sample(id), seconds: 110.0000001, paused: true)
    await history.flush()
    await server.set(.online)
    try await history.retryPending()
    #expect(history.positions.first?.remote?.seconds == 110)
    #expect(await server.posted == [110])
}

@Test @MainActor func stopSupersedesWaitingReports() async throws {
    let id = UUID()
    let server = ProgressFixture()
    let history = ProgressJournal(server: server, accountID: id, vault: nil)
    _ = try await history.startingPosition("item")
    let ticket = try sample(id)
    await server.set(.stalled)
    history.submit(.play, ticket: ticket, seconds: 0, paused: false)
    for _ in 0..<100 where !(await server.stalled) { try await Task.sleep(for: .milliseconds(5)) }
    #expect(await server.stalled)
    history.submit(.progress, ticket: ticket, seconds: 15, paused: false)
    history.submit(.progress, ticket: ticket, seconds: 23, paused: true)
    history.submit(.stop, ticket: ticket, seconds: 25, paused: true)
    await server.set(.online)
    await history.flush()
    #expect(await server.posted == [0, 25])
    #expect(history.positions.isEmpty)
}

@Test @MainActor func reconnectWhilePaused() async throws {
    let id = UUID()
    let ticket = try sample(id)
    let server = ProgressFixture()
    let history = ProgressJournal(server: server, accountID: id, vault: nil)
    _ = try await history.startingPosition("item")
    history.submit(.play, ticket: ticket, seconds: 100, paused: false)
    await history.flush()
    await server.set(.offline)
    history.submit(.progress, ticket: ticket, seconds: 120, paused: true)
    await history.flush()
    #expect(history.networkFailed)
    await server.set(.online)
    history.submit(.progress, ticket: ticket, seconds: 120, paused: true)
    await history.flush()
    #expect(!history.networkFailed)
    #expect(await server.posted == [100, 120])
}

#if os(macOS)
    @Test(.enabled(if: ProcessInfo.processInfo.environment["PLAYER_FIXTURES"] == "1"))
    @MainActor func expiredSessionAndRestart() async throws {
        let password = try String(contentsOfFile: ".local/jf/test-password", encoding: .utf8)
        func signIn() async throws -> Jellyfin {
            let input = try Account(
                source: .jellyfin, address: "http://127.0.0.1:18792", username: "Fixture", secret: password)
            return Jellyfin(try await Jellyfin(input).login())
        }
        let service = "cloud.kater.player.test-" + UUID().uuidString
        let vault = Vault(service: service)
        let directory = URL.applicationSupportDirectory.appending(component: service)
        func file(_ id: UUID) -> URL {
            directory.appending(component: id.uuidString).appendingPathExtension("progress")
        }

        var sessions: [Jellyfin] = []
        do {
            let old = try await signIn()
            sessions.append(old)
            let shelf = try await old.library()
            let movie = try #require(shelf.films.first { $0.series == nil })
            let ticket = try await old.prepare(movie)
            let journal = try await ProgressJournal.connect(
                old.account, shelf: shelf, vault: vault, remember: true, replacing: nil)
            _ = try await journal.startingPosition(movie.itemID)
            journal.submit(.play, ticket: ticket, seconds: 600, paused: false)
            await journal.flush()
            journal.submit(.progress, ticket: ticket, seconds: 650, paused: false)
            await journal.flush()
            #expect(!journal.networkFailed)

            try await old.logout()
            sessions.removeAll()
            journal.submit(.stop, ticket: ticket, seconds: 1122, paused: true)
            await journal.flush()
            #expect(journal.needsRetry)
            #expect(journal.keepsOnDisk)
            journal.disconnect()
            let encrypted = try Data(contentsOf: file(old.account.id))
            #expect(encrypted.range(of: Data(movie.itemID.utf8)) == nil)
            let restored = try await Vault(service: service).restore(.jellyfin)
            let restoredAccount = try #require(restored?.0)
            let cold = ProgressJournal(account: restoredAccount, vault: vault)
            try await cold.restore()
            #expect(cold.positions.first?.local == 1122)
            do {
                try await cold.retryPending()
                Issue.record("An expired token unexpectedly submitted a stop")
            } catch PlaybackIssue.rejected {}
            for (address, user) in [
                ("http://127.0.0.1:18792", "other-user"), ("https://example.org", old.account.userID),
            ] {
                let other = try Account(source: .jellyfin, address: address, userID: user)
                do {
                    _ = try await ProgressJournal.connect(
                        other, shelf: Shelf(), vault: vault, remember: true, replacing: cold)
                    Issue.record("Pending progress escaped its original account")
                } catch PlaybackIssue.unsynced {}
            }
            let fresh = try await signIn()
            sessions.append(fresh)
            let next = try await ProgressJournal.connect(
                fresh.account, shelf: fresh.library(), vault: vault, remember: true, replacing: cold)
            #expect(!FileManager.default.fileExists(atPath: file(old.account.id).path))
            #expect(FileManager.default.fileExists(atPath: file(fresh.account.id).path))
            try await next.retryPending()
            await next.flush()
            #expect(next.positions.isEmpty)
            #expect(!FileManager.default.fileExists(atPath: file(fresh.account.id).path))
            let second = try await signIn()
            sessions.append(second)
            let serverPosition = try await second.watchState(movie.itemID)
            #expect(abs(serverPosition.seconds - 1122) < 2)
            let updated = try await fresh.library()
            let same = try #require(updated.films.first { $0.itemID == movie.itemID })
            let freshTicket = try await fresh.prepare(same)
            _ = try await next.startingPosition(movie.itemID)
            next.submit(.play, ticket: freshTicket, seconds: 1122, paused: false)
            await next.flush()
            try await fresh.logout()
            sessions = [second]
            next.submit(.stop, ticket: freshTicket, seconds: 1200, paused: true)
            await next.flush()
            // Even two sessions on the same server must use their own scoped IDs.
            do {
                _ = try await second.prepare(same)
                Issue.record("A peer session accepted another connection’s film")
            } catch PlaybackIssue.rejected {}
            let peerShelf = try await second.library()
            let peerFilm = try #require(peerShelf.films.first { $0.itemID == movie.itemID })
            let peer = try await second.prepare(peerFilm)
            try await second.report(.play, ticket: peer, seconds: 420, paused: false)
            try await second.report(.stop, ticket: peer, seconds: 420, paused: true)
            let final = try await ProgressJournal.connect(
                second.account, shelf: second.library(), vault: vault, remember: true, replacing: next)
            try await final.retryPending()
            let pick = try #require(final.positions.first)
            #expect(pick.remote?.seconds == 420)
            #expect(pick.local == 1200)
            #expect(try await second.watchState(movie.itemID).seconds == 420)
            try await final.resolve(pick, preferLocal: true)
            #expect(try await second.watchState(movie.itemID).seconds == 1200)
            // Put the movie back at the beginning for the next fixture walkthrough.
            try await second.report(.stop, ticket: peer, seconds: 0, paused: true)
            try await vault.remove(.jellyfin)
            do {
                try await vault.update(old.account, shelf: shelf)
                Issue.record("A stale shelf write recreated the removed account")
            } catch PlaybackIssue.keychain {}
            #expect(try await vault.restore(.jellyfin) == nil)
            for session in sessions { try await session.logout() }
            try FileManager.default.removeItem(at: directory)
        } catch {
            for session in sessions { try? await session.logout() }
            try? await vault.remove(.jellyfin)
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }
#endif

@Test @MainActor func pausedDeviceRespectsHandoff() async throws {
    let id = UUID()
    let ticket = try sample(id)
    let server = ProgressFixture()
    let history = ProgressJournal(server: server, accountID: id, vault: nil)
    _ = try await history.startingPosition("item")
    history.submit(.play, ticket: ticket, seconds: 100, paused: false)
    await history.flush()
    history.submit(.progress, ticket: ticket, seconds: 1122, paused: true)
    await history.flush()
    await server.move(to: 1137)
    history.submit(.progress, ticket: ticket, seconds: 1122, paused: true)
    await history.flush()
    history.submit(.stop, ticket: ticket, seconds: 1122, paused: true)
    await history.flush()
    #expect(await server.posted == [100, 1122])
    #expect(history.positions.isEmpty)
    #expect(try await history.startingPosition("item") == 1137)
}

@Test func signInMatchesServerPathAndUser() throws {
    let existing = try Account(source: .jellyfin, address: "https://example.org/media/", userID: "one")
    #expect(
        existing.sameJellyfinUser(
            as: try Account(source: .jellyfin, address: "https://example.org/media", userID: "one")))
    for (url, user) in [
        ("https://example.org/other", "one"), ("http://example.org/media", "one"),
        ("https://example.org:9000/media", "one"), ("https://example.org/media", "two"),
    ] {
        let other = try Account(source: .jellyfin, address: url, userID: user)
        #expect(!existing.sameJellyfinUser(as: other))
    }
}

@Test @MainActor func immediateStopAfterTrackChange() async throws {
    let id = UUID()
    let ticket = try sample(id)
    let server = ProgressFixture()
    let history = ProgressJournal(server: server, accountID: id, vault: nil)
    _ = try await history.startingPosition("item")
    history.submit(.play, ticket: ticket, seconds: 1122, paused: true, saveSelection: true)
    history.submit(.stop, ticket: ticket, seconds: 1122, paused: true)
    await history.flush()
    #expect(await server.events == [.play, .progress, .stop])
    #expect(await server.posted == [1122, 1122, 1122])
    #expect(history.positions.isEmpty)
}

@Test @MainActor func immediateStopAfterInPlaceSelection() async throws {
    let id = UUID()
    let ticket = try sample(id)
    let server = ProgressFixture()
    let history = ProgressJournal(server: server, accountID: id, vault: nil)
    _ = try await history.startingPosition("item")
    history.submit(.play, ticket: ticket, seconds: 1122, paused: true)
    history.submit(.progress, ticket: ticket, seconds: 1122, paused: true, saveSelection: true)
    history.submit(.stop, ticket: ticket, seconds: 1122, paused: true)
    await history.flush()
    #expect(await server.events == [.play, .progress, .stop])
    #expect(history.positions.isEmpty)
}

@Test @MainActor func consecutiveDownloadedSessionsRespectRewindsAndOtherWriters() async throws {
    let id = UUID(), copy = UUID(), server = ProgressFixture()
    let history = ProgressJournal(server: server, accountID: id, vault: nil)
    let ticket = try sample(id, local: true)
    await server.move(to: 370)
    let original = try await server.watchState("item")
    for seconds in [1122, 1215, 800] {
        history.recordOffline(ticket, seconds: Double(seconds), baseline: original, downloadID: copy)
        try await history.retryPending()
        #expect(history.positions.isEmpty)
    }
    await server.move(to: 980)
    history.recordOffline(ticket, seconds: 1260, baseline: original, downloadID: copy)
    try await history.retryPending()
    let conflict = try #require(history.positions.first)
    #expect(conflict.remote?.seconds == 980)
    try await history.resolve(conflict, preferLocal: false)
    history.recordOffline(ticket, seconds: 990, baseline: original, downloadID: copy)
    try await history.retryPending()
    #expect(history.positions.isEmpty)
    #expect(await server.posted == [1122, 1215, 800, 990])
}

@Test @MainActor func downloadedPositionSurvivesDelayedAcknowledgement() async throws {
    let id = UUID(), copy = UUID(), server = ProgressFixture()
    let history = ProgressJournal(server: server, accountID: id, vault: nil)
    let ticket = try sample(id, local: true)
    let original = try await server.watchState("item")
    await server.set(.stalled)
    history.recordOffline(ticket, seconds: 180, baseline: original, downloadID: copy)
    let first = Task { try await history.retryPending() }
    for _ in 0..<100 where !(await server.stalled) { try await Task.sleep(for: .milliseconds(5)) }
    #expect(await server.stalled)
    history.recordOffline(ticket, seconds: 400, baseline: original, downloadID: copy)
    await server.set(.online)
    try await first.value
    #expect(history.positions.first?.local == 400)
    try await history.retryPending()
    #expect(history.positions.isEmpty)
    #expect(await server.posted == [180, 400])
    let old = try ProgressRecord(ticket: ticket, seconds: 20, baseline: original)
    let legacy = try ProgressArchive.decode(JSONEncoder().encode(["item": old]))
    #expect(legacy.pending["item"]?.seconds == 20)
    let snapshot = ProgressArchive(acknowledged: [copy: original])
    let restored = try ProgressArchive.decode(JSONEncoder().encode(snapshot))
    #expect(restored.acknowledged[copy] == original)
}
