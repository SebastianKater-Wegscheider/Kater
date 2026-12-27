import Foundation
import Testing

@testable import MediaCore

// Start the disposable loopback provider with scripts/check-xtream-import.py.
@Test(.enabled(if: ProcessInfo.processInfo.environment["KATER_IMPORT_PORT"] != nil))
func xtreamImportRecovery() async throws {
    let environment = ProcessInfo.processInfo.environment
    let port = try #require(environment["KATER_IMPORT_PORT"].flatMap(UInt16.init))
    let base = "http://127.0.0.1:\(port)"
    func provider(_ scenario: String) throws -> IPTV {
        IPTV(try Account(source: .xtream, address: base, username: scenario, secret: "demo"))
    }

    // One bad record and a repeated stream ID do not count as extra channels.
    let retry = try provider("retry")
    await #expect(throws: PlaybackIssue.self) { try await retry.load() }
    let recovered = try await retry.load()
    #expect(recovered.channels.map(\.name) == ["Alpine", "Field One"])
    #expect(recovered.channels.map(\.group) == ["Travel", "Travel"])
    #expect(recovered.channels.first?.current(at: .now) != nil)
    #expect(!recovered.guideFailed)

    await #expect(throws: PlaybackIssue.invalidData) { try await provider("empty").load() }
    let missing = try await provider("missing").load()
    #expect(missing.guideFailed)
    #expect(missing.channels.map(\.name) == recovered.channels.map(\.name))

    // Cancel only once the fixture is serving the guide, after the lineup succeeded.
    let pending = Task { try await provider("cancel").load() }
    defer { pending.cancel() }
    let (data, _) = try await URLSession.shared.data(from: URL(string: base + "/waiting")!)
    try #require(try JSONDecoder().decode(Bool.self, from: data))
    pending.cancel()
    await #expect(throws: CancellationError.self) { try await pending.value }

    if environment["KATER_SLOW_IMPORT"] == "1" {
        let start = ContinuousClock.now
        let slow = try await provider("slow").load()
        #expect(start.duration(to: .now) >= .seconds(60))
        #expect(slow.channels.map(\.name) == recovered.channels.map(\.name))
        #expect(slow.channels.first?.current(at: .now) != nil)
        #expect(!slow.guideFailed)
    }
}
