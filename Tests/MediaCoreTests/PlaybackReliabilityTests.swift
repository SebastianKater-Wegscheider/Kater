import Foundation
import Testing
@testable import MediaCore

private actor InterruptedSource: FileSource {
    let first: PlaybackIssue
    let size: Int64
    var offsets = [Int64]()
    var checks = 0

    init(_ first: PlaybackIssue = .offline, size: Int64 = 10) {
        self.first = first
        self.size = size
    }

    func info(_ path: String) async throws -> FileEntry {
        checks += 1
        return FileEntry(path: path, directory: false, size: size, modified: Date(timeIntervalSince1970: 1234))
    }
    func list(_ path: String) async throws -> [FileEntry] { [] }
    func read(_ path: String, from offset: Int64, count: Int) async throws -> Data {
        offsets.append(offset)
        if offsets.count == 1 { throw first }
        return Data(repeating: UInt8(offset), count: count)
    }
}

struct PlaybackReliabilityTests {
    private func read(_ source: InterruptedSource, modified: Date? = nil) async throws -> Data {
        try await FileRelay.readBlock(source, path: "movie", size: 10, modified: modified, offset: 7, count: 3)
    }

    @Test func resumeSameBlockAfterOutage() async throws {
        let source = InterruptedSource()
        #expect(try await read(source) == Data([7, 7, 7]))
        #expect(await source.offsets == [7, 7])
        #expect(await source.checks == 1)
    }

    @Test func noRetriesOnPermissionFailures() async throws {
        let source = InterruptedSource(.rejected)
        await #expect(throws: PlaybackIssue.rejected) { try await read(source) }
        #expect(await source.checks == 0)
    }

    @Test func abortOnChangedFile() async {
        let resized = InterruptedSource(size: 12)
        await #expect(throws: PlaybackIssue.invalidData) { try await read(resized) }
        let replaced = InterruptedSource()
        await #expect(throws: PlaybackIssue.invalidData) { try await read(replaced, modified: Date(timeIntervalSince1970: 5)) }
        #expect(await replaced.offsets == [7])
    }

    @Test func teardownCancelsBackoff() async throws {
        let source = InterruptedSource()
        let task = Task { try await read(source) }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(await source.checks == 0)
    }

    @Test func playbackReportsOnlyDescribeTheChosenRoute() {
        let routes: [PlaybackReport.Route] = [.direct, .remux, .audioOnly, .transcode, .live, .transport, .relay]
        #expect(Set(routes.compactMap(\.explanation)).count == routes.count)
        for route in routes {
            let report = PlaybackReport(route: route, state: .playing, issue: nil, connected: [], issues: [:],
                missingGuides: [], pending: false, engine: .avPlayer, recovery: .reconnect,
                build: ["PlayerRevision": "https://nas.invalid/private"])
            #expect(report.text.contains(route.rawValue))
            #expect(report.text.contains("Player · AVPlayer"))
            #expect(report.text.contains(PlaybackReport.Recovery.reconnect.rawValue))
            #expect(!report.text.contains("private"))
        }
        #expect(PlaybackReport.Route.none.explanation == nil)
    }
}
