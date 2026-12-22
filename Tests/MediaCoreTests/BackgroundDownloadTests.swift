// SPDX-License-Identifier: MPL-2.0
import Foundation
import Testing

@testable import MediaCore

struct BackgroundDownloadTests {
    private let origin = URL(string: "https://media.example.org/recording")!

    @Test func windowIncludesFollowingTracksButBoundsWork() throws {
        let block = DownloadWindow.block
        let small = (0..<80).map { (url: origin.appending(component: String($0)), size: Int64(128)) }
        let window = DownloadWindow(files: small)
        let spans = window.spans(from: 2, offset: 75, ranges: false)
        #expect(spans.count == DownloadWindow.capacity)
        #expect(spans[0] == DownloadSpan(url: small[2].url, size: 128, start: 75, end: 128))
        #expect(spans[1] == DownloadSpan(url: small[3].url, size: 128, start: 0, end: 128))
        let mixed = DownloadWindow(files: [small[0], (origin, block * 3 + 2), small[1]])
        #expect(mixed.spans(from: 0, offset: 0, ranges: false).count == 1)
        let split = mixed.spans(from: 1, offset: block, ranges: true)
        #expect(split.map(\.start) == [block, 2 * block, 3 * block, 0])
        #expect(split.map(\.end) == [2 * block, 3 * block, 3 * block + 2, 128])
        let unsplit = mixed.spans(from: 1, offset: 0, ranges: false)
        #expect(unsplit.count == 2)
        #expect(unsplit.first?.request(authorization: "fixture").value(forHTTPHeaderField: "Range") == nil)
    }

    @Test func acceptsOnlyTheRequestedSpanOrAnIntactOriginal() throws {
        let span = DownloadSpan(url: origin, size: 100, start: 40, end: 60)
        let request = span.request(authorization: "fixture")
        #expect(request.url == origin)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "fixture")
        #expect(request.value(forHTTPHeaderField: "Accept-Encoding") == "identity")
        #expect(request.value(forHTTPHeaderField: "Range") == "bytes=40-59")
        func response(_ code: Int, _ range: String = "", url: URL? = nil) throws -> HTTPURLResponse {
            try #require(HTTPURLResponse(url: url ?? origin, statusCode: code, httpVersion: nil,
                headerFields: ["Content-Range": range]))
        }
        #expect(try span.validate(response(206, "bytes 40-59/100"), length: 20) == 40..<60)
        let tail = DownloadSpan(url: origin, size: 100, start: 40, end: 100)
        #expect(try tail.validate(response(200), length: 100) == 0..<100)
        #expect(throws: PlaybackIssue.invalidData) { try span.validate(response(200), length: 100) }
        for range in ["bytes 41-60/100", "bytes 40-59/101", "bytes 40-60/100", ""] {
            #expect(throws: PlaybackIssue.invalidData) { try span.validate(response(206, range), length: 20) }
        }
        #expect(throws: PlaybackIssue.invalidData) { try span.validate(response(200), length: 20) }
        #expect(throws: PlaybackIssue.rejected) { try span.validate(response(403), length: 100) }
        #expect(throws: PlaybackIssue.invalidData) {
            try span.validate(response(200, url: URL(string: "https://elsewhere.example.org/recording")), length: 100)
        }
    }
}

extension FileSourceTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["KATER_FILE_PORT"] != nil))
    func stagedRangesAndFollowingTracks() async throws {
        let port = try #require(ProcessInfo.processInfo.environment["KATER_FILE_PORT"])
        let url = try HTTP.address("http://127.0.0.1:\(port)/")
        let session = DownloadSession(configuration: HTTP.privateConfiguration())
        let size: Int64 = 251 * 2048
        let files = [("large", size * 35), ("ignore", size), ("small", 8), ("denied", 8)]
        let batch = DownloadBatch(files: files.map { (url.appending(component: $0.0), $0.1) }, session: session)
        for index in 0...2 {
            let start: Int64 = index == 2 ? 0 : 73
            let count = files[index].1
            let sink = ReceivedBytes(offset: start)
            try await batch.stream(index: index, authorization: "fixture", from: start, progress: { _ in }) { data, end in
                try await sink.append(data, end: end, small: index == 2)
            }
            #expect(await sink.offset == count)
        }
        await #expect(throws: PlaybackIssue.rejected) {
            try await batch.stream(index: 3, authorization: "fixture", from: 0, progress: { _ in }) { _, _ in
                Issue.record("Refused body reached the writer")
            }
        }
        let slow = DownloadBatch(files: [(url.appending(component: "slow"), 8)], session: session)
        let task = Task {
            try await slow.stream(index: 0, authorization: "fixture", from: 0, progress: { _ in }) { _, _ in
                Issue.record("Cancelled download reached the writer")
            }
        }
        try await Task.sleep(for: .milliseconds(50))
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }
}

private actor ReceivedBytes {
    var offset: Int64

    init(offset: Int64) { self.offset = offset }

    func append(_ data: Data, end: Int64, small: Bool) throws {
        try #require(end == offset + Int64(data.count))
        if small {
            #expect(data == Data("abcdefgh".utf8))
        } else {
            #expect(data.first == UInt8(offset % 251))
            #expect(data.last == UInt8((end - 1) % 251))
        }
        offset = end
    }
}
