import Foundation
import Testing

@testable import MediaCore

@Test func cataloguePauseIsBoundedAndIsolated() throws {
    let gate = ReadThrottle()
    let a = UUID(), b = UUID()
    let url = URL(string: "https://provider.example/channels")!
    let alias = URL(string: "https://PROVIDER.example:443/a")!
    let other = URL(string: "https://provider.example:444/b")!
    let permit = try gate.begin(url, account: a, now: 0)
    func response(_ code: Int, after: String) -> HTTPURLResponse {
        HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: ["Retry-After": after])!
    }
    for code in [401, 403, 409, 453, 509] {
        gate.observe(response(code, after: "8"), permit: permit, now: 1)
        #expect(try gate.begin(alias, account: a, now: 2)?.probe == nil)
    }
    gate.observe(response(429, after: "25"), permit: permit, now: 5)
    gate.observe(response(429, after: "2"), permit: permit, now: 6)
    #expect(throws: PlaybackIssue.busy) { try gate.begin(alias, account: a, now: 29) }
    #expect(try gate.begin(url, account: b, now: 10)?.probe == nil)
    #expect(try gate.begin(other, account: a, now: 10)?.probe == nil)
    #expect(try gate.begin(url, account: nil, now: 10) == nil)
    let probe = try #require(try gate.begin(alias, account: a, now: 30))
    #expect(probe.probe != nil)
    #expect(throws: PlaybackIssue.busy) { try gate.begin(url, account: a, now: 31) }
    gate.observe(response(503, after: "10"), permit: probe, now: 31)
    gate.finish(probe)
    #expect(throws: PlaybackIssue.busy) { try gate.begin(url, account: a, now: 40) }
    gate.finish(try gate.begin(url, account: a, now: 41))
    #expect(try gate.begin(url, account: a, now: 42)?.probe == nil)
}

@Test func catalogueRetryIncludesHTTPDates() {
    #expect(ReadThrottle.delay("Thu, 01 Jan 1970 00:01:40 GMT", now: Date(timeIntervalSince1970: 20)) == 80)
    #expect(ReadThrottle.delay("0") == 1)
    #expect(ReadThrottle.delay("999999999999999999999999") == 3600)
    for value in ["-3", "NaN", "inf", "no", ""] { #expect(ReadThrottle.delay(value) == 60) }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["KATER_FILE_PORT"] != nil))
func cataloguePauseLoopback() async throws {
    let port = try #require(ProcessInfo.processInfo.environment["KATER_FILE_PORT"])
    let url = try HTTP.address("http://127.0.0.1:\(port)/throttle")
    await CatalogueReads.$accountID.withValue(UUID()) {
        await #expect(throws: PlaybackIssue.busy) { try await HTTP.data(url) }
        await #expect(throws: PlaybackIssue.busy) { try await HTTP.image(url) }
    }
    let separate = try await CatalogueReads.$accountID.withValue(UUID()) { try await HTTP.data(url) }
    #expect(separate.isEmpty)
}

@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["KATER_FILE_PORT"] != nil))
func catalogueRecoveryLoopback() async throws {
    let port = try #require(ProcessInfo.processInfo.environment["KATER_FILE_PORT"])
    let base = "http://127.0.0.1:\(port)/wake/"
    let server = try Account(source: .jellyfin, address: base)
    let playlist = try Account(source: .playlist, address: base)
    func read(_ path: String, post: Data? = nil) async throws -> Data {
        try await HTTP.data(HTTP.address(base + path), post: post)
    }

    try await CatalogueReads.refresh(server, whileCurrent: { true }) {
        let body = try await read("recovered")
        #expect(body == Data("complete".utf8))
        await #expect(throws: PlaybackIssue.offline) { try await read("outage") }
        await #expect(throws: PlaybackIssue.offline) { try await read("write", post: Data("{}".utf8)) }
        await #expect(throws: PlaybackIssue.rejected) { try await read("denied") }
        await #expect(throws: PlaybackIssue.offline) { try await read("unavailable") }
        await #expect(throws: PlaybackIssue.busy) { try await read("limited") }
    }
    await #expect(throws: PlaybackIssue.offline) { try await read("ordinary") }
    await #expect(throws: PlaybackIssue.offline) {
        try await CatalogueReads.refresh(playlist, whileCurrent: { true }) { try await read("playlist") }
    }
    let other = try Account(source: .plex, address: base)
    await #expect(throws: CancellationError.self) {
        try await CatalogueReads.refresh(other, whileCurrent: { false }) { try await read("suspended") }
    }
    var checks = 0
    await #expect(throws: CancellationError.self) {
        try await CatalogueReads.refresh(other, whileCurrent: {
            checks += 1
            return checks == 1
        }) { try await read("superseded") }
    }
    #expect(checks == 2)
}

@Test func catalogueRecoveryHonoursTaskCancellation() async throws {
    let server = try Account(source: .jellyfin, address: "https://example.invalid")
    let request = URLRequest(url: server.address)
    let task = Task {
        try await CatalogueReads.refresh(server, whileCurrent: { true }) {
            var attempts = 0
            defer { #expect(attempts == 1) }
            return try await CatalogueReads.recoveringInterruption(request, image: false) {
                attempts += 1
                withUnsafeCurrentTask { $0?.cancel() }
                throw URLError(.cancelled)
            }
        }
    }
    await #expect(throws: CancellationError.self) { try await task.value }
}

@Test func catalogueRecoveryExcludesTimeoutsTrustFailuresAndArtwork() async throws {
    let server = try Account(source: .jellyfin, address: "https://example.invalid")
    let request = URLRequest(url: server.address)
    await CatalogueReads.refresh(server, whileCurrent: { true }) {
        for (code, image) in [(URLError.Code.timedOut, false), (.secureConnectionFailed, false),
            (.serverCertificateUntrusted, false), (.networkConnectionLost, true)]
        {
            var attempts = 0
            await #expect(throws: URLError.self) {
                try await CatalogueReads.recoveringInterruption(request, image: image) {
                    attempts += 1
                    throw URLError(code)
                }
            }
            #expect(attempts == 1)
        }
    }
}
