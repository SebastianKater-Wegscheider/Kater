import Foundation
import MediaCore
import Testing

@testable import MPVPlayback

@Test(.enabled(if: ProcessInfo.processInfo.environment["KATER_FILE_PORT"] != nil))
func liveRedirectLoopbackMPV() async throws {
    let port = try #require(ProcessInfo.processInfo.environment["KATER_FILE_PORT"])
    for (path, expected) in [("hop", PlaybackIssue.busy), ("foreign", .offline), ("again", .offline)] {
        let input = try LiveInput(url: URL(string: "http://127.0.0.1:\(port)/\(path)")!)
        defer { input.stop() }
        input.start()
        let deadline = ContinuousClock.now + .seconds(5)
        while input.issue == nil, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(input.issue == expected)
    }
}
