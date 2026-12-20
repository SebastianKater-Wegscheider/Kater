import Foundation
@testable import MediaCore
import Testing

private let storage = ProcessInfo.processInfo.environment["PLAYER_STORAGE_FIXTURES"] == "1"
private let fixtureAccount = TraktAccount(client: "fixture-client", redirect: "urn:ietf:wg:oauth:2.0:oob",
    token: "private-token", refresh: "private-refresh", expires: Date().addingTimeInterval(4000))

private func film(episode: Bool = false) -> Film {
    Film(id: "private-library/42", itemID: "42", title: "Private Title", series: episode ? "Series" : nil,
         seriesID: episode ? "series42" : nil, episode: episode ? "S2 E4" : nil, overview: "", position: 0,
         duration: 300, imageID: nil, year: nil, seasonNumber: episode ? 2 : nil, episodeNumber: episode ? 4 : nil)
}

private actor TraktFixture {
    enum Mode { case normal, refused, expired, wrongHost, missing, ambiguous, wrongEpisode, timeout, lost, stalled, offline, rateLimit }
    var mode: Mode = .normal
    private(set) var paths = [String]()
    private(set) var delays = [Double]()
    private(set) var polls = 0
    private(set) var rating: Int?
    private(set) var watchedAt: String?
    private(set) var blocked: CheckedContinuation<Void, Never>?
    func set(_ mode: Mode) { self.mode = mode }
    func resume() { blocked?.resume(); blocked = nil }
    func delay(_ delay: Double) { delays.append(delay) }
    func count(_ path: String) -> Int { paths.filter { $0 == path }.count }
    nonisolated var client: TraktClient {
        TraktClient(send: { try await self.request($0) }, sleep: { await self.delay($0) })
    }

    func request(_ req: URLRequest) async throws -> TraktClient.Reply {
        let url = try #require(req.url)
        let oauth = url.path.hasPrefix("/oauth/")
        #expect(url.scheme == "https")
        #expect(url.host() == (oauth ? "auth.trakt.tv" : "api.trakt.tv"))
        #expect(req.value(forHTTPHeaderField: "trakt-api-key") == "fixture-client")
        #expect(req.value(forHTTPHeaderField: "trakt-api-version") == "2")
        let bearer = req.value(forHTTPHeaderField: "Authorization")
        if oauth { #expect(bearer == nil) }
        else { #expect(bearer == "Bearer private-token" || bearer == "Bearer new-token") }
        let raw = String(decoding: req.httpBody ?? Data(), as: UTF8.self)
        #expect(!raw.contains("client_secret"))
        #expect(!url.absoluteString.contains("private") && !url.absoluteString.contains("fixture-client"))
        #expect(!raw.contains("private-library") && !raw.contains("Private Title"))
        var body = [String: Any]()
        if let bytes = req.httpBody {
            body = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
            #expect(req.httpMethod == "POST")
        } else { #expect(req.httpMethod == "GET") }
        paths.append(url.path)
        func reply(_ value: Any, _ status: Int = 200) throws -> TraktClient.Reply {
            .init(status: status, data: try JSONSerialization.data(withJSONObject: value))
        }
        let movie: [String: Any] = ["title":"Example", "ids":["trakt": 71, "imdb":"tt1234567"] as [String: Any]]
        let episode: [String: Any] = ["ids":["trakt": 88], "season":2, "number": mode == .wrongEpisode ? 9 : 4]
        let tokens: [String: Any] = ["access_token":"new-token","refresh_token":"new-refresh",
            "created_at":Int(Date().timeIntervalSince1970),"expires_in":604800,"token_type":"Bearer"]
        switch url.path {
        case "/oauth/device/code":
            #expect(body.count == 1 && body["client_id"] as? String == "fixture-client")
            let host = mode == .wrongHost ? "trakt.tv.invalid" : "auth.trakt.tv"
            return try reply(["device_code":"secret-device","user_code":"VISIBLE","verification_url":"https://\(host)/activate",
                              "expires_in":900,"interval":5] as [String: Any])
        case "/oauth/device/token":
            #expect(body["code"] as? String == "secret-device")
            polls += 1
            if mode == .refused { return .init(status: 418) }
            if mode == .expired { return .init(status: 410) }
            if polls == 1 { return .init(status: 400) }
            if polls == 2 { return .init(status: 429, retry: 12) }
            return try reply(tokens)
        case "/oauth/token":
            #expect(body["refresh_token"] as? String == "private-refresh")
            #expect(body["grant_type"] as? String == "refresh_token")
            #expect(body["redirect_uri"] as? String == fixtureAccount.redirect)
            return try reply(tokens)
        case "/oauth/revoke":
            #expect(body["token"] as? String != nil)
            return .init(status: 200)
        case "/search/imdb/tt1234567":
            if mode == .offline { throw URLError(.notConnectedToInternet) }
            if mode == .missing { return try reply([]) }
            let hit: [String: Any] = ["type": "movie", "movie": movie]
            return try reply(mode == .ambiguous ? [hit,hit] : [hit])
        case "/search/tmdb/66":
            #expect(url.query == "type=show")
            return try reply([["type":"show", "show":["ids":["trakt":19,"tmdb":66]]] as [String:Any]])
        case "/shows/19/seasons/2/episodes/4": return try reply(episode)
        case "/scrobble/start", "/scrobble/pause", "/scrobble/stop":
            if mode == .rateLimit { return .init(status: 429, retry: 45) }
            let episodic = body["episode"] != nil
            let name = episodic ? "episode" : "movie"
            let ids = (body[name] as? [String: Any])?["ids"] as? [String: Int]
            #expect(ids == ["trakt": episodic ? 88 : 71])
            let percent = try #require(body["progress"] as? Double)
            if mode == .stalled { await withCheckedContinuation { blocked = $0 } }
            var action = url.lastPathComponent
            if action == "stop" && percent >= 80 {
                action = "scrobble"
                if mode != .timeout { watchedAt = Date().ISO8601Format() }
                if mode == .timeout || mode == .lost { throw URLError(.timedOut) }
            }
            return try reply(["action":action, name:episodic ? episode : movie] as [String:Any], 201)
        case "/sync/history", "/sync/history/movies/71":
            if req.httpMethod == "POST" {
                let movies = try #require(body["movies"] as? [[String:Any]])
                watchedAt = try #require(movies.first?["watched_at"] as? String)
                return try reply(["added":["movies":1]],201)
            }
            guard let date = watchedAt else { return try reply([]) }
            return try reply([["type":"movie", "movie":movie, "watched_at":date] as [String:Any]])
        case "/sync/playback":
            return try reply([["type":"episode","episode":episode,"show":["title":"Show","ids":["trakt":19]] as [String:Any],
                "progress":53.2, "paused_at":"2026-02-02T03:04:05.000Z"] as [String:Any]])
        case "/sync/ratings", "/sync/ratings/remove":
            if req.httpMethod == "GET" {
                guard let rating else { return try reply([]) }
                return try reply([["type":"movie","movie":movie,"rating":rating] as [String:Any]])
            }
            let entries = try #require(body["movies"] as? [[String:Any]])
            rating = entries.first?["rating"] as? Int
            return try reply([rating == nil ? "deleted" : "added":["movies":1]],201)
        default: throw TraktIssue.invalid
        }
    }
}

@Test func traktRetryDelayHandlesExtremeDates() {
    let now = Date(timeIntervalSinceReferenceDate: 0)
    var record = TraktRecord(account: fixtureAccount)
    #expect(record.retryDelay(at: now) == nil)
    record.retryAfter = now.addingTimeInterval(0.25)
    #expect(record.retryDelay(at: now) == 1)
    #expect(record.retryDelay(at: now.addingTimeInterval(1)) == nil)
    record.retryAfter = now.addingTimeInterval(Double(Int.max))
    #expect(record.retryDelay(at: now) == Int.max)
}

@Test func traktDeviceFlowRespectsPollingAndRotatesPublicClientTokens() async throws {
    let fixture = TraktFixture()
    let client = fixture.client
    let id = fixtureAccount.client, uri = fixtureAccount.redirect
    let code = try await client.code(client: id, redirect: uri)
    #expect(code.display == "VISIBLE")
    let account = try await client.approve(code, client: id, redirect: uri)
    #expect(account.refresh == "new-refresh")
    #expect(await fixture.delays == [5, 5, 12])
    await fixture.set(.wrongHost)
    await #expect(throws: TraktIssue.invalid) { try await client.code(client: id, redirect: uri) }
    await fixture.set(.refused)
    await #expect(throws: TraktIssue.denied) { try await client.approve(code, client: id, redirect: uri) }
    await fixture.set(.expired)
    await #expect(throws: TraktIssue.expired) { try await client.approve(code, client: id, redirect: uri) }
}

@Test func traktRequiresProviderIdentityAndExactEpisode() async throws {
    let fixture = TraktFixture()
    let client = fixture.client
    #expect(TraktTitle(film: film(), providers: ["imdb": "tt0"]) == nil)
    #expect(TraktTitle(film: film(), providers: ["tmdb":"1", "Tmdb":"2"]) == nil)
    #expect(TraktTitle(film: film(), providers: ["tvdb":"2"]) == nil)
    let movie = try #require(TraktTitle(film: film(), providers: ["Imdb":"tt1234567"]))
    let show = try #require(TraktTitle(film: film(episode: true), providers: ["tmdb":"66"]))
    #expect(try await client.resolve(movie, account: fixtureAccount) == 71)
    #expect(try await client.resolve(show, account: fixtureAccount) == 88)
    await fixture.set(.wrongEpisode)
    await #expect(throws: TraktIssue.notFound) { try await client.resolve(show, account: fixtureAccount) }
    await fixture.set(.ambiguous)
    await #expect(throws: TraktIssue.notFound) { try await client.resolve(movie, account: fixtureAccount) }
    await fixture.set(.missing)
    await #expect(throws: TraktIssue.notFound) { try await client.resolve(movie, account: fixtureAccount) }
}

@MainActor
private func withTrakt(_ body: @MainActor (TraktFixture, Vault, TraktSession, TraktTitle, String) async throws -> Void) async throws {
    let name = "cloud.kater.trakt.test-" + UUID().uuidString
    let vault = Vault(service: name)
    let fixture = TraktFixture()
    let session = TraktSession(vault: vault, client: fixture.client)
    let movie = try #require(TraktTitle(film: film(), providers: ["Imdb":"tt1234567"]))
    func cleanup() async {
        await session.suspend()
        try? await vault.saveTrakt(nil)
        try? FileManager.default.removeItem(at: URL.applicationSupportDirectory.appending(component: name))
    }
    do { try await body(fixture, vault, session, movie, name) }
    catch { await cleanup(); throw error }
    await cleanup()
}

@Test(.enabled(if: storage)) @MainActor
func traktProfilePrivacyAndRatings() async throws {
    try await withTrakt { fixture, vault, session, movie, name in
        let id = UUID()
        await session.restore()
        session.observe(.play, id: id, title: movie, seconds: 0, duration: 200, paused: false)
        #expect(await fixture.paths.isEmpty)
        session.link(clientID: fixtureAccount.client, redirectURI: fixtureAccount.redirect)
        await session.settle()
        #expect(session.linked && !session.sharing)
        session.observe(.play, id: id, title: movie, seconds: 20, duration: 200, paused: false)
        session.setSharing(true, local: false)
        let local = try #require(TraktTitle(film: film(), providers: ["imdb":"tt1234567"], local: true))
        session.observe(.play, id: id, title: local, seconds: 20, duration: 200, paused: false)
        #expect(session.pending == 0)
        session.rate(movie, value: 11)
        session.rate(movie, value: 7)
        session.rate(movie, value: 7)
        await session.settle()
        #expect(await fixture.rating == 7)
        #expect(await fixture.count("/sync/ratings") == 1)
        session.load(.ratings)
        await session.settle()
        #expect(session.activity.first?.rating == 7)
        session.rate(movie, value: nil)
        await session.settle()
        #expect(await fixture.rating == nil)
        let data = try Data(contentsOf: URL.applicationSupportDirectory.appending(component: name).appending(component: "trakt.v1"))
        for value in ["new-token", "new-refresh", "fixture-client", "tt1234567"] {
            #expect(data.range(of: Data(value.utf8)) == nil)
        }
        let peer = Vault(service: name + ".profile.other")
        #expect(try await peer.traktRecord() == nil)
        await session.unlink()
        #expect(!session.linked && session.activity.isEmpty && session.pending == 0)
        #expect(try await vault.traktRecord() == nil)
        #expect(await fixture.count("/oauth/revoke") == 1)
    }
}

@Test(.enabled(if: storage)) @MainActor
func traktRepeatedPlayPauseAndStopAreCoalesced() async throws {
    try await withTrakt { fixture, vault, session, _, _ in
        var account = fixtureAccount
        account.expires = .distantPast
        try await vault.saveTrakt(TraktRecord(account: account, playback: true))
        await session.restore()
        let item = try #require(TraktTitle(film: film(episode: true), providers: ["tmdb":"66"]))
        let id = UUID()
        for (event, position, paused) in [(ProgressEvent.play, 1.0, false), (.progress, 40, false),
            (.progress, 48, true), (.progress, 48, true), (.progress, 48, false),
            (.stop, 95, true), (.stop, 95, true)] {
            session.observe(event, id: id, title: item, seconds: position, duration: 100, paused: paused)
            await session.settle()
        }
        #expect(await fixture.count("/scrobble/start") == 2)
        #expect(await fixture.count("/scrobble/pause") == 1)
        #expect(await fixture.count("/scrobble/stop") == 1)
        #expect(await fixture.count("/oauth/token") == 1)
        #expect(await fixture.count("/shows/19/seasons/2/episodes/4") == 1)
        #expect(try await vault.traktRecord()?.account.refresh == "new-refresh")
        #expect(session.pending == 0)
        session.load(.playback)
        await session.settle()
        #expect(session.activity.first?.progress == 53.2)
        #expect(session.activity.first?.date != nil)
        #expect(session.activity.first?.title.contains("Show S2 E4") == true)
    }
}

@Test(.enabled(if: storage)) @MainActor
func traktLostCompletionResponseSurvivesRestartWithoutSecondPost() async throws {
    try await withTrakt { fixture, vault, session, movie, name in
        try await vault.saveTrakt(TraktRecord(account: fixtureAccount, playback: true))
        await session.restore()
        let id = UUID()
        session.observe(.play, id: id, title: movie, seconds: 0, duration: 100, paused: false)
        await session.settle()
        await fixture.set(.lost)
        session.observe(.stop, id: id, title: movie, seconds: 99, duration: 100, paused: false)
        await session.settle()
        #expect(session.pending == 1 && session.message == TraktIssue.uncertain.localizedDescription)
        await session.suspend()
        let restored = TraktSession(vault: Vault(service: name), client: fixture.client)
        await restored.restore()
        await restored.settle()
        #expect(restored.pending == 0)
        #expect(await fixture.count("/sync/history/movies/71") == 1)
        restored.observe(.play, id: id, title: movie, seconds: 0, duration: 100, paused: false)
        restored.observe(.stop, id: id, title: movie, seconds: 99, duration: 100, paused: false)
        await restored.settle()
        #expect(await fixture.count("/scrobble/stop") == 1)
        restored.load(.history)
        await restored.settle()
        #expect(restored.activity.first?.title == "Example")
        await restored.suspend()
    }
}

@Test(.enabled(if: storage)) @MainActor
func traktUncertainResultNeedsConfirmationOrCancellation() async throws {
    try await withTrakt { fixture, vault, session, movie, _ in
        try await vault.saveTrakt(TraktRecord(account: fixtureAccount, playback: true))
        await session.restore()
        let id = UUID()
        session.observe(.play, id: id, title: movie, seconds: 0, duration: 100, paused: false)
        await session.settle()
        await fixture.set(.timeout)
        session.observe(.stop, id: id, title: movie, seconds: 90, duration: 100, paused: false)
        await session.settle()
        session.retry(review: true)
        await session.settle()
        #expect(session.pending == 1 && session.awaitingReview == 1)
        #expect(await fixture.count("/scrobble/stop") == 1)
        session.rate(movie, value: 6)
        await session.settle()
        #expect(await fixture.rating == 6)
        #expect(session.pending == 1 && session.awaitingReview == 1)
        session.discardUnconfirmed()
        await session.settle()
        #expect(try await vault.traktRecord()?.queue.isEmpty == true)
        #expect(session.linked)
    }
}

@Test(.enabled(if: storage)) @MainActor
func traktUnlinkDuringTransferDiscardsStaleReply() async throws {
    try await withTrakt { fixture, vault, session, movie, _ in
        try await vault.saveTrakt(TraktRecord(account: fixtureAccount, playback: true))
        await session.restore()
        await fixture.set(.stalled)
        session.observe(.play, id: UUID(), title: movie, seconds: 5, duration: 100, paused: false)
        let deadline = ContinuousClock.now + .seconds(3)
        while await fixture.blocked == nil && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(await fixture.blocked != nil)
        await session.unlink()
        await fixture.resume()
        try await Task.sleep(for: .milliseconds(50))
        #expect(!session.linked && session.pending == 0)
        #expect(try await vault.traktRecord() == nil)
    }
}

@Test(.enabled(if: storage)) @MainActor
func traktOfflineCompletionRetainsOriginalDateAndRespectsRateLimit() async throws {
    try await withTrakt { fixture, vault, session, movie, name in
        try await vault.saveTrakt(TraktRecord(account: fixtureAccount, playback: true))
        await session.restore()
        let id = UUID()
        await fixture.set(.offline)
        session.observe(.play, id: id, title: movie, seconds: 0, duration: 100, paused: false)
        await session.settle()
        session.observe(.stop, id: id, title: movie, seconds: 99, duration: 100, paused: false)
        await session.settle()
        await session.suspend()
        var snapshot = try #require(try await vault.traktRecord())
        try #require(snapshot.queue.count == 1)
        let past = Date(timeIntervalSinceNow: -7200)
        snapshot.queue[0].created = past
        try await vault.saveTrakt(snapshot)
        await fixture.set(.normal)
        let restored = TraktSession(vault: Vault(service: name), client: fixture.client)
        await restored.restore()
        await restored.settle()
        #expect(await fixture.watchedAt == past.ISO8601Format())
        #expect(restored.pending == 0)
        await fixture.set(.rateLimit)
        restored.observe(.play, id: UUID(), title: movie, seconds: 10, duration: 100, paused: false)
        await restored.settle()
        #expect(restored.issue == .throttled(45))
        restored.retry()
        await restored.settle()
        #expect(await fixture.count("/scrobble/start") == 1)
        #expect(restored.pending == 1)
        await restored.suspend()
    }
}

@Test func tmdbExpiryAlsoAppliesToPendingLocalTransfers() throws {
    let now = Date()
    let hit = TMDB.Match(id: 11, kind: .movie, title: "Film", year: nil, overview: nil,
                         language: "en", rating: nil, fetchedAt: now)
    let cached = try #require(TraktTitle(film: film(), providers: [:], local: true, match: hit))
    let nfo = try #require(TraktTitle(film: film(), providers: ["tmdb": "11"], local: true))
    let server = try #require(TraktTitle(film: film(), providers: ["tmdb": "11"]))
    let account = TraktAccount(client: "test", redirect: "test", token: "test", refresh: "test", expires: now)
    var record = TraktRecord(account: account)
    record.queue = [cached, nfo, server].map { TraktTransfer(title: $0, action: .rate(8)) }
    var restored = try PropertyListDecoder().decode(TraktRecord.self, from: PropertyListEncoder().encode(record))
    let early = restored.removeTMDBMatches(at: now)
    #expect(!early)
    let expired = restored.removeTMDBMatches(at: now.addingTimeInterval(180 * 86400))
    #expect(expired)
    #expect(restored.queue.map(\.title) == [nfo, server])
    let cleared = record.removeTMDBMatches(all: true)
    #expect(cleared)
    #expect(record.queue.map(\.title) == [nfo, server])
}

@Test(.enabled(if: storage)) @MainActor
func tmdbClearAlsoInvalidatesAnAlreadyPlayingTitle() async throws {
    try await withTrakt { _, vault, session, _, _ in
        try await vault.saveTrakt(TraktRecord(account: fixtureAccount, playback: true, localFiles: true))
        await session.restore()
        let hit = TMDB.Match(id: 11, kind: .movie, title: "Test", year: nil, overview: nil,
                             language: "en", rating: nil, fetchedAt: .now)
        let item = try #require(TraktTitle(film: film(), providers: [:], local: true, match: hit))
        let id = UUID()
        session.observe(.play, id: id, title: item, seconds: 5, duration: 100, paused: false)
        #expect(session.pending == 1)
        session.removeTMDBMatches(all: true)
        session.observe(.stop, id: id, title: item, seconds: 91, duration: 100, paused: false)
        session.rate(item, value: 8)
        #expect(session.pending == 0)
        await session.settle()
        #expect(try await vault.traktRecord()?.queue.isEmpty == true)
    }
}
