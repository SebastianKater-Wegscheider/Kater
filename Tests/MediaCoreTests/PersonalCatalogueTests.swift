// SPDX-License-Identifier: MPL-2.0
#if os(macOS) && DEBUG
import Foundation
import Synchronization
import Testing
@testable import MediaCore

private final class RequestsStub: URLProtocol, @unchecked Sendable {
    static let posts = Mutex<[String: [Data]]>([:])
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let url = request.url!
        let host = url.host()!
        let path = url.path
        let post = request.httpMethod == "POST"
        func reply(_ data: String, _ status: Int = 200, cookies: String? = nil) {
            var fields = ["Content-Type": "application/json"]
            if let cookies { fields["Set-Cookie"] = cookies }
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status,
                httpVersion: nil, headerFields: fields)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(data.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
        let book = #"{"audibleAsin":"B000FERRY2","title":"The Glass Ferry II","author":"Avery Lake","narrator":"Mara Vale","language":"de"}"#
        let row = #"{"id":"r1","userId":"reader","type":"audiobook","status":"awaiting_approval","audiobook":\#(book)}"#
        let video = #"{"id":321,"name":"Night Pier","mediaType":"tv","seasons":[{"seasonNumber":0,"episodeCount":1},{"seasonNumber":1,"episodeCount":3},{"seasonNumber":2,"episodeCount":3},{"seasonNumber":3,"episodeCount":2}],"mediaInfo":{"seasons":[{"seasonNumber":1,"status":5}]}}"#
        let owned = #"{"id":4,"requestedBy":{"id":7},"status":2,"media":{"mediaType":"tv","tmdbId":321},"seasons":[{"seasonNumber":2}]}"#
        let user = #"{"id":7,"username":"River","permissions":32}"#
        let cookie = request.value(forHTTPHeaderField: "Cookie")
        let bearer = request.value(forHTTPHeaderField: "Authorization")
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems ?? []
        func field(_ key: String) -> String? { query.first { $0.name == key }?.value }
        if path.contains("/api/v1/") {
            guard bearer == nil else { return reply("{}", 403) }
            if path.hasSuffix("/status") {
                return reply(#"{"version":"3.5.2"}"#, cookies: "XSRF-TOKEN=fiction; Path=/")
            }
            if path.hasSuffix("/auth/local") {
                guard post, request.value(forHTTPHeaderField: "X-XSRF-TOKEN") == "fiction" else { return reply("{}", 403) }
                return reply(user, cookies: "connect.sid=test-session; HttpOnly; Secure; Path=/")
            }
            guard cookie?.contains("connect.sid=test-session") == true else { return reply("{}", 401) }
        } else {
            guard cookie == nil, bearer == "Bearer rmab_demo" else { return reply("{}", 401) }
        }
        if post {
            var data = request.httpBody ?? Data()
            if let stream = request.httpBodyStream, data.isEmpty {
                stream.open()
                defer { stream.close() }
                var bytes = [UInt8](repeating: 0, count: 4096)
                let n = stream.read(&bytes, maxLength: bytes.count)
                if n > 0 { data = Data(bytes.prefix(n)) }
            }
            Self.posts.withLock { $0[host, default: []].append(data) }
            if host.hasPrefix("lost") { client?.urlProtocol(self, didFailWithError: URLError(.timedOut)); return }
            if path == "/proxy/api/v1/request" { return reply(owned, 201) }
            if path == "/proxy/api/requests" { return reply(#"{"request":\#(row)}"#, 201) }
            return reply("{}", 400)
        }
        switch path {
        case "/proxy/api/auth/me": reply(#"{"user":{"id":"reader","username":"River"}}"#)
        case "/proxy/api/v1/auth/me": reply(user)
        case "/proxy/api/v1/user/7/quota":
            reply(#"{"movie":{"restricted":false},"tv":{"remaining":1,"restricted":false}}"#)
        case "/proxy/api/v1/user/7/requests":
            reply(#"{"pageInfo":{"results":1},"results":[\#(owned.replacingOccurrences(of: #""id":7"#, with: #""id":6"#))]}"#)
        case "/proxy/api/v1/search": reply(#"{"results":[\#(video)]}"#)
        case "/proxy/api/v1/tv/321": reply(video)
        case "/proxy/api/audiobooks/search": reply(#"{"results":[\#(book)]}"#)
        case "/proxy/api/requests":
            guard field("myOnly") == "true", field("type") == "audiobook" else { return reply("{}", 403) }
            if field("cursor") == "next" { return reply(#"{"requests":[]}"#) }
            let hidden = row.replacingOccurrences(of: "reader", with: "another")
            reply(#"{"requests":[\#(hidden)],"nextCursor":"next"}"#)
        default: reply("{}", 404)
        }
    }
}

struct PersonalCatalogueTests {
    private func transport(_ service: RequestService, _ host: String) throws -> RequestTransport {
        let config = HTTP.privateConfiguration()
        config.protocolClasses = [RequestsStub.self]
        return try RequestTransport(service: service, address: "https://\(host)/proxy", configuration: config)
    }

    @Test func sessionsDoNotCrossOrigins() async throws {
        for address in ["http://media.example", "https://user:pw@books.example", "https://test.example/?secret=1"] {
            #expect(throws: RequestFailure.address) { try RequestTransport(service: .books, address: address) }
        }
        let api = try transport(.seerr, "example.invalid")
        defer { api.close() }
        let login = try await api.login(username: "river@example.invalid", secret: "demo")
        #expect(login.user.id == "7")
        #expect(login.secret == "test-session")
        #expect(login.user.permits(.tv))
        #expect(!RequestTransport.User(id: "0", name: "", permissions: 0).permits(.movie))
        let books = try transport(.books, "reader.invalid")
        defer { books.close() }
        await #expect(throws: RequestFailure.expired) { try await books.login(username: "", secret: "unrelated") }
        let bookUser = try await books.login(username: "", secret: "rmab_demo")
        #expect(bookUser.user.id == "reader")
    }

    @Test func aDifferentEditionNeedsAnExplicitChoice() throws {
        let title = RequestTitle(kind: .audiobook, externalID: "B000FERRY2", title: "The Glass Ferry II",
                                 author: "Avery Lake", narrator: "Mara Vale", language: "de", abridged: false, minutes: 124)
        func copy(_ asin: String, _ narrator: String = "Mara Vale", _ language: String = "German",
                  _ short: Bool = false, _ count: Int = 3) -> Audiobook {
            Audiobook(id: UUID().uuidString, title: title.title, author: title.author, narrator: narrator, duration: 7440,
                      hasCover: false, fileCount: count, asin: asin, language: language, abridged: short)
        }
        let original = copy("B000FERRY2")
        let others = [copy("B000FERRY2", "Elin West"), copy("B000FERRY2", "Mara Vale", "en"),
                      copy("B000FERRY2", "Mara Vale", "de", true), copy("B000OTHER1")]
        let nothing = RequestAvailability.recordings(title, delivered: nil, books: [])
        #expect(nothing.exact.isEmpty)
        let candidates = RequestAvailability.recordings(title, delivered: "B000OTHER1",
            books: [original, copy("B000FERRY2", "Mara Vale", "de", false, 0)] + others)
        #expect(candidates.exact == [original])
        #expect(candidates.alternatives == others)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["PLAYER_STORAGE_FIXTURES"] == "1"))
    func reserveOnlyOneMissingSeasonAndForgetCredentialsOnRemoval() async throws {
        let storage = LegacyLibrary()
        defer { storage.cleanup() }
        let vault = Vault(service: storage.service)
        let account = try Account(source: .jellyfin, address: "https://library.invalid", userID: "fiction")
        try await vault.save(account, shelf: Shelf())
        let host = UUID().uuidString.lowercased() + ".invalid"
        let api = try transport(.seerr, host)
        let login = try await api.login(username: "river@example.invalid", secret: "demo")
        let pair = RequestPair(id: UUID(), service: .seerr, profile: UUID(), library: account.id, root: api.root,
                               userID: login.user.id, name: login.user.name)
        let session = RequestSession(pair: pair, secret: login.secret, pending: [])
        try await vault.saveRequestLogin(.init(session: session), replacing: nil, profile: pair.profile)
        let client = PersonalCatalogue(session: session, vault: vault, transport: api)
        let hits = try await client.search("Night Pier")
        let item = try #require(hits.first)
        #expect(try await client.history().isEmpty)
        await #expect(throws: RequestFailure.changed) { try await client.review(item, seasons: [1]) }
        await #expect(throws: RequestFailure.quota) { try await client.review(item, seasons: [2, 3]) }
        let cancelled = try await client.review(item, seasons: [2])
        await client.cancel(cancelled)
        await #expect(throws: RequestFailure.changed) { try await client.submit(cancelled) }
        let review = try await client.review(item, seasons: [2])
        let first = Task { try? await client.submit(review) }
        let second = Task { try? await client.submit(review) }
        let outcomes = await [first.value, second.value].compactMap { $0 }
        #expect(outcomes.count == 1)
        #expect(outcomes.first?.seasons == [2])
        let posts = RequestsStub.posts.withLock { $0[host] ?? [] }
        #expect(posts.count == 1)
        let body = try #require(try JSONSerialization.jsonObject(with: posts[0]) as? [String: Any])
        #expect(body["seasons"] as? [Int] == [2])
        #expect(body["mediaId"] as? Int == 321)
        #expect(Set(body.keys) == ["mediaType", "mediaId", "seasons"])
        #expect(try await vault.requestPair(library: account.id, profile: UUID()) == nil)
        try await vault.remove(connection: account.id)
        await #expect(throws: RequestFailure.changed) { try await client.history() }
        await client.end()
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["PLAYER_STORAGE_FIXTURES"] == "1"))
    func lostBookResponseStaysReservedAfterRelaunch() async throws {
        let storage = LegacyLibrary()
        defer { storage.cleanup() }
        let vault = Vault(service: storage.service)
        let access = Audiobookshelf.Access(connection: UUID(), server: URL(string: "https://library.invalid")!,
                                            userID: "u", username: "River", token: "fiction", refresh: nil)
        try await vault.connectListening(access, books: [], replacing: nil)
        let host = "lost" + UUID().uuidString.lowercased() + ".invalid"
        let api = try transport(.books, host)
        let login = try await api.login(username: "", secret: "rmab_demo")
        let pair = RequestPair(id: UUID(), service: .books, profile: UUID(), library: access.connection, root: api.root,
                               userID: login.user.id, name: login.user.name)
        let session = RequestSession(pair: pair, secret: login.secret, pending: [])
        try await vault.saveRequestLogin(.init(session: session), replacing: nil, profile: pair.profile)
        let client = PersonalCatalogue(session: session, vault: vault, transport: api)
        let hits = try await client.search("The Glass Ferry II")
        let item = try #require(hits.first)
        let review = try await client.review(item)
        await #expect(throws: RequestFailure.uncertain) { try await client.submit(review) }
        await client.end()
        let next = try transport(.books, host)
        _ = try await next.login(username: "", secret: "rmab_demo")
        let reopened = PersonalCatalogue(session: session, vault: vault, transport: next)
        let history = try await reopened.history()
        #expect(history.map(\.state) == [.uncertain])
        await #expect(throws: RequestFailure.duplicate) { try await reopened.review(item) }
        #expect(RequestsStub.posts.withLock { $0[host]?.count } == 1)
        // A server can refresh its metadata in place after import. A reload
        // must continue to distinguish the signed-off edition from the file.
        let first = PersonalRequest(id: "rr1", item: item, seasons: [], state: .approved, libraryAsin: nil)
        #expect(try await vault.personalActivity(pair, rows: [first]) == [first])
        let changed = RequestTitle(kind: .audiobook, externalID: "B000FERRY3", title: item.title,
                                   author: item.author, narrator: "Rin Lake", language: "en")
        let imported = PersonalRequest(id: first.id, item: changed, seasons: [], state: .complete, libraryAsin: nil)
        let fresh = Vault(service: storage.service)
        let result = try await fresh.personalActivity(pair, rows: [imported])
        #expect(result.first?.item == item)
        #expect(result.first?.libraryAsin == changed.externalID)
        #expect(result.first?.state == .complete)
        try await vault.disconnectRequests(pair)
        await #expect(throws: RequestFailure.changed) { try await reopened.search("A different title") }
        #expect(try await vault.listeningState(includeBooks: false)?.connection == access.connection)
        await reopened.end()
    }
}
#endif
