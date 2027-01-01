// SPDX-License-Identifier: MPL-2.0
import Foundation
import UniformTypeIdentifiers
#if !KATER_IOS15
import Synchronization
#endif

/// Check the actual Layer III frames. Servers can silently return the original
/// when transcoding is disabled, including a 320 kbps MP3 with the right MIME.
struct MusicFrames {
    private static let high = [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 0]
    private static let low = [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160, 0]
    let limit: Int?

    init(limit: Int?) { self.limit = limit }

    private var tagChecked = false
    private var position = 0
    private var frames = 0
    private(set) var verified = 0

    /// Offsets are absolute, even after the relay drops old buffered pages.
    mutating func scan(_ data: Data, base: Int, final: Bool) throws {
        let end = base + data.count
        // The server can return a native format, including lossless audio.
        // Frame-by-frame MPEG checks apply only to an explicit MP3 ceiling.
        guard let limit else {
            guard !final || end > 0 else { throw MusicLibraryError.invalidResponse }
            verified = end
            return
        }
        func byte(_ offset: Int) -> Int { Int(data[data.startIndex + offset - base]) }
        if !tagChecked, end >= 10 {
            tagChecked = true
            if data.starts(with: "ID3".utf8) {
                guard (2...4).contains(byte(3)) else { throw MusicLibraryError.incompatible }
                var size = 0
                for index in 6...9 {
                    let part = byte(index)
                    guard part < 128 else { throw MusicLibraryError.invalidResponse }
                    size = size * 128 + part
                }
                guard size <= 4 * 1024 * 1024 else { throw MusicLibraryError.invalidResponse }
                position = 10 + size + (byte(3) == 4 && byte(5) & 16 != 0 ? 10 : 0)
            }
        }
        while tagChecked && position + 4 <= end {
            let p = position
            if byte(p) == 84, byte(p + 1) == 65, byte(p + 2) == 71, end - p <= 128 {
                if final, end - p == 128 { position = end }
                break
            }
            let flags = byte(p + 1)
            let version = (flags >> 3) & 3
            let rate = byte(p + 2)
            let frequency = (rate >> 2) & 3
            guard byte(p) == 255, flags & 0xE6 == 0xE2, version != 1, frequency != 3
            else { throw MusicLibraryError.incompatible }
            let kbps = (version == 3 ? Self.high : Self.low)[rate >> 4]
            guard kbps > 0, kbps <= limit else { throw MusicLibraryError.incompatible }
            let hz = [44_100, 48_000, 32_000][frequency] / (version == 3 ? 1 : version == 2 ? 2 : 4)
            let length = (version == 3 ? 144_000 : 72_000) * kbps / hz + ((rate >> 1) & 1)
            if p + length > end { break }
            position += length
            frames += 1
        }
        if final, frames < 2 || position != end { throw MusicLibraryError.invalidResponse }
        if frames >= 2 { verified = position }
    }
}

/// One authenticated upstream transfer feeds the loopback lease. No original
/// URL, credentials or streamed audio go into a persistent cache. Readers can
/// seek in the retained window. Backpressure also applies to a queued successor.
final class MusicPipe: FileSource {
    private struct Buffer: Sendable {
        var response: HTTPURLResponse?
        var errorBody = false
        var length: Int64?
        var data = Data()
        var base = 0
        var frames: MusicFrames
        var fileExtension = "mp3"
        var original: MusicFile?
        var preparing = false
        var consumed = 0
        var suspended = false
        var finished = false
        var failure: MusicLibraryError?
        var waiters: [UUID: AsyncStream<Void>.Continuation] = [:]

        mutating func notify() {
            for waiter in waiters.values { waiter.yield() }
            waiters.removeAll()
        }
    }

    private let state: Mutex<Buffer>
    private let request: URLRequest
    private let limit: Int?
    private let suffix: String?
    private let task: URLSessionDataTask
    private let permit: ReadThrottle.Permit?
    private let transport: MusicTransport

    init(task: URLSessionDataTask, permit: ReadThrottle.Permit?, transport: MusicTransport,
         request: URLRequest, limit: Int?, suffix: String?, preparing: Bool) {
        self.request = request
        self.limit = limit
        self.suffix = suffix
        state = Mutex(Buffer(frames: MusicFrames(limit: limit)))
        self.task = task
        self.permit = permit
        self.transport = transport
        state.withLock { $0.preparing = preparing }
    }

    /// The relay only receives a player request after an explicit play.
    /// Promote the same connection instead of restarting the encoder.
    func activate() {
        state.withLock { buffer in
            guard buffer.preparing else { return }
            buffer.preparing = false
            task.priority = URLSessionTask.highPriority
            if buffer.suspended {
                buffer.suspended = false
                task.resume()
            }
        }
    }

    var length: Int64? { state.withLock { $0.length } }
    var usable: Bool { state.withLock { $0.failure == nil } }

    var fileExtension: String { state.withLock { $0.fileExtension } }

    private func audioExtension(_ mime: String) throws -> String {
        if limit != nil {
            guard ["audio/mpeg", "audio/mp3", "application/octet-stream"].contains(mime)
            else { throw MusicLibraryError.incompatible }
            return "mp3"
        }
        let ext: String?
        switch mime {
        case "audio/mpeg", "audio/mp3": ext = "mp3"
        case "audio/mp4", "audio/x-m4a": ext = "m4a"
        case "audio/flac", "audio/x-flac": ext = "flac"
        case "audio/wav", "audio/x-wav": ext = "wav"
        case "application/octet-stream", "": ext = suffix
        default: ext = UTType(mimeType: mime)?.preferredFilenameExtension
        }
        guard let ext, UTType(filenameExtension: ext)?.conforms(to: .audio) == true
        else { throw MusicLibraryError.incompatible }
        return ext
    }

    func start(_ response: URLResponse) -> Bool {
        do {
            guard let http = response as? HTTPURLResponse, http.url == task.originalRequest?.url
            else { throw MusicLibraryError.invalidResponse }
            ReadThrottle.shared.observe(http, permit: permit)
            let declared: Int64?
            if let value = http.value(forHTTPHeaderField: "Content-Length") {
                guard let length = Int64(value), length >= 0 else { throw MusicLibraryError.invalidResponse }
                declared = length
            } else {
                declared = nil
            }
            if http.statusCode == 206 {
                guard let range = http.value(forHTTPHeaderField: "Content-Range"),
                      let total = range.split(separator: "/").last.flatMap({ Int64($0) }), total > 0,
                      range == "bytes 0-\(total - 1)/\(total)", declared == nil || declared == total
                else { throw MusicLibraryError.invalidResponse }
                state.withLock { $0.length = total }
            } else {
                try OpenSubsonic.checkStatus(http.statusCode, method: "stream")
                guard http.value(forHTTPHeaderField: "Content-Range") == nil else { throw MusicLibraryError.invalidResponse }
                state.withLock { $0.length = declared }
            }
            let errorBody = ["application/json", "text/xml", "application/xml"].contains(http.mimeType ?? "")
            let ext = try errorBody ? "mp3" : audioExtension(http.mimeType ?? "")
            state.withLock {
                $0.fileExtension = ext
                if !errorBody, limit == nil, http.statusCode == 206, let length = $0.length {
                    $0.original = MusicFile(transport: transport, request: request, size: length,
                                            revision: http.value(forHTTPHeaderField: "ETag"))
                }
                $0.response = http
                $0.errorBody = errorBody
            }
            return true
        } catch {
            fail(error)
            return false
        }
    }

    func append(_ data: Data) {
        do {
            try state.withLock { buffer in
                guard !buffer.finished, buffer.response != nil,
                      data.count <= (buffer.errorBody ? 65_536 : 32 * 1024 * 1024) - buffer.data.count
                else { throw MusicLibraryError.invalidResponse }
                buffer.data.append(data)
                if buffer.errorBody { return }
                if let length = buffer.length, buffer.base + buffer.data.count > length {
                    throw MusicLibraryError.invalidResponse
                }
                try buffer.frames.scan(buffer.data, base: buffer.base, final: false)
                // A speculative lease is disposable. Stop an unusually large
                // embedded image or a server that outruns backpressure.
                if buffer.preparing, buffer.data.count > 384 * 1024 { throw MusicLibraryError.invalidResponse }
                let ahead = buffer.preparing ? 64 * 1024 : 2 * 1024 * 1024
                if !buffer.suspended && buffer.frames.verified - buffer.consumed > ahead {
                    task.suspend()
                    buffer.suspended = true
                }
                buffer.notify()
            }
        } catch {
            fail(error)
            task.cancel()
        }
    }

    private func fail(_ error: Error) {
        state.withLock { buffer in
            guard !buffer.finished else { return }
            if let error = error as? MusicLibraryError { buffer.failure = error }
            else if (error as? URLError)?.code == .timedOut { buffer.failure = .timeout }
            else { buffer.failure = .offline }
            buffer.finished = true
            buffer.notify()
        }
    }

    func completed(_ error: Error?) {
        if let error { fail(error); return }
        do {
            try state.withLock { buffer in
                guard !buffer.finished else { return }
                guard let response = buffer.response else { throw MusicLibraryError.invalidResponse }
                if buffer.errorBody {
                    try MusicTransport.Reply(response: response, data: buffer.data).checkBinary()
                    throw MusicLibraryError.invalidResponse
                }
                let actual = Int64(buffer.base + buffer.data.count)
                guard buffer.length == nil || buffer.length == actual else { throw MusicLibraryError.invalidResponse }
                try buffer.frames.scan(buffer.data, base: buffer.base, final: true)
                buffer.length = actual
                buffer.finished = true
                buffer.notify()
            }
        } catch { fail(error) }
    }

    func cancel() {
        task.cancel()
        fail(CancellationError())
    }

    func info(_ path: String) async throws -> FileEntry { throw PlaybackIssue.unsupported }
    func list(_ path: String) async throws -> [FileEntry] { throw PlaybackIssue.unsupported }

    func read(_ path: String, from offset: Int64, count: Int) async throws -> Data {
        try validateRead(offset, count)
        // Seekable originals can exceed the sliding window. Fetch a distant
        // range on demand rather than discarding minutes of audio to seek.
        if let file = state.withLock({ buffer -> MusicFile? in
            guard buffer.failure == nil, offset < Int64(buffer.base) ||
                    offset > Int64(buffer.frames.verified) + 2 * 1024 * 1024 else { return nil }
            return buffer.original
        }) {
            return try await file.read("", from: offset, count: count)
        }
        let id = UUID()
        let (events, wake) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        var signal = events.makeAsyncIterator()
        defer { state.withLock { $0.waiters[id] = nil } }
        while true {
            try transport.check()
            let result: Data? = try state.withLock { buffer in
                if let failure = buffer.failure { throw failure }
                let start = Int(offset)
                guard start >= buffer.base else { throw MusicLibraryError.missing }
                buffer.consumed = max(buffer.consumed, min(start, buffer.frames.verified))
                if !buffer.preparing && buffer.suspended && buffer.frames.verified - buffer.consumed < 1024 * 1024 {
                    buffer.suspended = false
                    task.resume()
                }
                // Advance the sliding window even when a forward seek has
                // to wait for the encoder to reach the requested offset.
                if min(start, buffer.consumed) - buffer.base > 16 * 1024 * 1024 {
                    buffer.data = Data(buffer.data.dropFirst(4 * 1024 * 1024))
                    buffer.base += 4 * 1024 * 1024
                }
                if start >= buffer.frames.verified {
                    if buffer.finished { return Data() }
                    buffer.waiters[id] = wake
                    return nil
                }
                let first = buffer.data.startIndex + start - buffer.base
                let received = min(count, buffer.frames.verified - start)
                return buffer.data.subdata(in: first..<(first + received))
            }
            if let result { return result }
            guard await signal.next() != nil else { throw CancellationError() }
        }
    }
}
