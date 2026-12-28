import Darwin
import Foundation
import Testing

@testable import MPVPlayback

struct LiveInputTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["KATER_FILE_PORT"] != nil), arguments: [false, true])
    func stalledConsumer(cancel: Bool) async throws {
        let port = try #require(ProcessInfo.processInfo.environment["KATER_FILE_PORT"])
        let path = cancel ? "large" : "range"
        let input = try LiveInput(url: #require(URL(string: "http://127.0.0.1:\(port)/\(path)")))
        defer { input.stop() }
        let fd = try #require(input.source.host.flatMap(Int32.init))
        input.start()

        // Wait for the first bytes without consuming them. Let the sender
        // fill the socket and reach its 750 ms backpressure threshold.
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        let first = try await receive(fd, into: &buffer, flags: MSG_PEEK)
        try #require(first > 0)
        try await Task.sleep(for: .seconds(1))
        if cancel {
            #expect(!input.finished)
            input.stop()
            await input.waitForClose()
            #expect(input.finished)
            #expect(try await receive(fd, into: &buffer) == 0)
            return
        }

        var bytes = Data()
        while true {
            let count = try await receive(fd, into: &buffer)
            if count == 0 { break }
            bytes.append(contentsOf: buffer.prefix(count))
        }
        #expect(input.issue == nil)
        #expect(bytes == Data((0..<(251 * 2048)).map { UInt8($0 % 251) }))
    }

    // Keep a broken EOF or cancellation path from hanging the test process.
    private func receive(_ fd: Int32, into buffer: inout [UInt8], flags: Int32 = 0) async throws -> Int {
        let deadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < deadline {
            let n = recv(fd, &buffer, buffer.count, flags | MSG_DONTWAIT)
            if n >= 0 { return n }
            if errno == EINTR { continue }
            guard errno == EAGAIN else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            try await Task.sleep(for: .milliseconds(5))
        }
        throw POSIXError(.ETIMEDOUT)
    }
}
