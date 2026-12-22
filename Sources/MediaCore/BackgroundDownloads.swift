// SPDX-License-Identifier: MPL-2.0
import Foundation

/// A bounded HTTP range is also the unit that can be discarded on pause.
/// A server ignoring the first Range may return one complete original instead.
struct DownloadSpan: Equatable, Sendable {
    let url: URL
    let size: Int64
    let start: Int64
    let end: Int64

    func request(authorization: String) -> URLRequest {
        var request = URLRequest(url: url)
        request.setValue(authorization, forHTTPHeaderField: "Authorization")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if start > 0 || end < size {
            request.setValue("bytes=\(start)-\(end - 1)", forHTTPHeaderField: "Range")
        }
        return request
    }

    func validate(_ response: HTTPURLResponse, length: Int64) throws -> Range<Int64> {
        try PlaybackIssue.check(response)
        // The system follows redirects automatically for background transfers.
        // Never import a result from a different origin.
        guard let final = response.url, final.scheme == url.scheme, final.host == url.host,
            final.port == url.port, final.user == nil, final.password == nil,
            response.expectedContentLength < 0 || response.expectedContentLength == length,
            (response.value(forHTTPHeaderField: "Content-Encoding") ?? "identity").lowercased() == "identity"
        else { throw PlaybackIssue.invalidData }
        if response.statusCode == 200, end == size, length == size { return 0..<size }
        guard response.statusCode == 206, length == end - start,
            response.value(forHTTPHeaderField: "Content-Range") == "bytes \(start)-\(end - 1)/\(size)"
        else { throw PlaybackIssue.invalidData }
        return start..<end
    }
}

#if !KATER_IOS15
import Synchronization

#if os(iOS)

/// Only the live profile's writer can accept a result. A new process discards
/// unclaimed system tasks and resumes from validated checkpoints on request.
public enum BackgroundDownloads {
    private static let identifier = "cloud.kater.player.offline"
    static let session: DownloadSession = {
        let config = URLSessionConfiguration.background(withIdentifier: identifier)
        config.isDiscretionary = false
        config.sessionSendsLaunchEvents = true
        config.httpMaximumConnectionsPerHost = 2
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        return DownloadSession(configuration: config)
    }()

    @MainActor private static var completion: (() -> Void)?

    @MainActor public static func reconnect() { _ = session }

    @MainActor public static func handleEvents(_ id: String, completionHandler: @escaping () -> Void) {
        guard id == identifier else { completionHandler(); return }
        completion = completionHandler
        reconnect()
    }

    @MainActor fileprivate static func finishEvents() {
        let handler = completion
        completion = nil
        handler?()
    }
}
#endif

/// The same delegate can exercise the transfer and cancellation path in
/// loopback tests without starting an iOS system background session.
final class DownloadSession: Sendable {
    private let delegate = DownloadDelegate()
    private let session: URLSession
    private let generation = UUID().uuidString

    init(configuration: URLSessionConfiguration) {
        session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        if configuration.identifier != nil {
            session.getAllTasks { [generation] tasks in
                for task in tasks where task.taskDescription != generation { task.cancel() }
            }
        }
    }

    deinit { session.invalidateAndCancel() }

    fileprivate func schedule(_ span: DownloadSpan, authorization: String) -> PendingDownload {
        let task = session.downloadTask(with: span.request(authorization: authorization))
        task.taskDescription = generation
        task.countOfBytesClientExpectsToReceive = span.end - span.start
        let (events, sink) = AsyncThrowingStream<DownloadEvent, Error>.makeStream(bufferingPolicy: .bufferingNewest(1))
        delegate.register(task, span: span, sink: sink)
        task.resume()
        return PendingDownload(task: task, span: span, events: events)
    }
}

/// Keep temporary files alive through out-of-order delivery. No provider
/// name, request, token or resume data is written to Kater's transfer index.
private final class StagedDownload: Sendable {
    let file: URL
    let bytes: Range<Int64>

    init(_ location: URL, bytes: Range<Int64>) throws {
        self.bytes = bytes
        file = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
        try FileManager.default.moveItem(at: location, to: file)
    }

    deinit { try? FileManager.default.removeItem(at: file) }
}

private enum DownloadEvent: Sendable {
    case progress(Int64)
    case finished(StagedDownload)
}

private struct PendingDownload: Sendable {
    let task: URLSessionDownloadTask
    let span: DownloadSpan
    let events: AsyncThrowingStream<DownloadEvent, Error>
}

private final class DownloadDelegate: NSObject, URLSessionDownloadDelegate {
    private struct Entry: Sendable {
        let span: DownloadSpan
        let sink: AsyncThrowingStream<DownloadEvent, Error>.Continuation
        var result: StagedDownload?
    }
    private let entries = Mutex<[Int: Entry]>([:])

    func register(_ task: URLSessionTask, span: DownloadSpan,
        sink: AsyncThrowingStream<DownloadEvent, Error>.Continuation) {
        entries.withLock { $0[task.taskIdentifier] = Entry(span: span, sink: sink) }
    }

    func urlSession(_ session: URLSession, downloadTask task: URLSessionDownloadTask,
        didWriteData written: Int64, totalBytesWritten total: Int64, totalBytesExpectedToWrite expected: Int64) {
        guard let entry = entries.withLock({ $0[task.taskIdentifier] }) else { return }
        guard let response = task.response as? HTTPURLResponse else { return }
        let offset = response.statusCode == 206 ? entry.span.start : 0
        let limit = response.statusCode == 206 ? entry.span.end - offset : entry.span.size
        if !(200...299).contains(response.statusCode) {
            do { try PlaybackIssue.check(response) }
            catch { entries.withLock { $0.removeValue(forKey: task.taskIdentifier) }?.sink.finish(throwing: error) }
            task.cancel()
        } else if max(total, expected) > limit || (response.statusCode == 200 && entry.span.end < entry.span.size) {
            entries.withLock { $0.removeValue(forKey: task.taskIdentifier) }?.sink.finish(throwing: PlaybackIssue.invalidData)
            task.cancel()
        } else {
            entry.sink.yield(.progress(offset + total))
        }
    }

    func urlSession(_ session: URLSession, downloadTask task: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL) {
        let id = task.taskIdentifier
        guard let entry = entries.withLock({ $0[id] }) else { return }
        do {
            guard let response = task.response as? HTTPURLResponse,
                let length = try location.resourceValues(forKeys: [.fileSizeKey]).fileSize
            else { throw PlaybackIssue.invalidData }
            let bytes = try entry.span.validate(response, length: Int64(length))
            let result = try StagedDownload(location, bytes: bytes)
            entries.withLock { $0[id]?.result = result }
        } catch {
            entries.withLock { $0.removeValue(forKey: id) }?.sink.finish(throwing: error)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let entry = entries.withLock({ $0.removeValue(forKey: task.taskIdentifier) }) else { return }
        if let error { entry.sink.finish(throwing: error) }
        else if let result = entry.result {
            entry.sink.yield(.finished(result))
            entry.sink.finish()
        } else { entry.sink.finish(throwing: PlaybackIssue.invalidData) }
    }

    #if os(iOS)
        func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
            Task { @MainActor in BackgroundDownloads.finishEvents() }
        }
    #endif
}
#endif

/// Schedule ahead across track boundaries so suspension doesn't require a
/// wake-up for each chapter. Bound both queued tasks and temporary disk use.
struct DownloadWindow: Sendable {
    typealias File = (url: URL, size: Int64)
    static let block: Int64 = 8 * 1024 * 1024
    static let capacity = 32

    let files: [File]

    func spans(from index: Int, offset: Int64, ranges: Bool) -> [DownloadSpan] {
        var result: [DownloadSpan] = []
        var cursor = offset
        for file in files[index...] {
            // Probe each large file before issuing parallel range requests.
            if file.size - cursor > Self.block && !result.isEmpty { break }
            while cursor < file.size {
                let end = cursor + (ranges ? min(Self.block, file.size - cursor) : file.size - cursor)
                result.append(DownloadSpan(url: file.url, size: file.size, start: cursor, end: end))
                if result.count == Self.capacity { return result }
                cursor = end
            }
            cursor = 0
        }
        return result
    }
}

#if !KATER_IOS15
actor DownloadBatch {
    private let session: DownloadSession
    private let window: DownloadWindow
    private var jobs: [PendingDownload] = []
    private var token: String?

    init(files: [DownloadWindow.File], session: DownloadSession) {
        self.session = session
        window = DownloadWindow(files: files)
    }

    deinit { for job in jobs { job.task.cancel() } }

    private func fill(index: Int, offset: Int64, authorization: String) async throws {
        for job in jobs { job.task.cancel() }
        jobs.removeAll()
        token = authorization
        let file = window.files[index]
        var ranges = false
        if file.size - offset > DownloadWindow.block {
            // A host can ignore Range. Never queue dozens of full copies.
            let probe = DownloadSpan(url: file.url, size: file.size, start: offset, end: offset + 1)
            let (bytes, result) = try await HTTP.transferSession.bytes(for: probe.request(authorization: authorization))
            defer { bytes.task.cancel() }
            guard let response = result as? HTTPURLResponse else { throw PlaybackIssue.invalidData }
            try PlaybackIssue.check(response)
            if response.statusCode == 206 {
                _ = try probe.validate(response, length: 1)
                ranges = true
            }
        }
        try Task.checkCancellation()
        jobs = window.spans(from: index, offset: offset, ranges: ranges).map {
            session.schedule($0, authorization: authorization)
        }
    }

    func stream(index: Int, authorization: String, from offset: Int64,
        progress: @Sendable (Int64) async -> Void,
        receive: @Sendable (Data, Int64) async throws -> Void
    ) async throws {
        let file = window.files[index]
        var cursor = offset
        while cursor < file.size {
            try Task.checkCancellation()
            if jobs.first?.span.url != file.url || jobs.first?.span.start != cursor || token != authorization {
                try await fill(index: index, offset: cursor, authorization: authorization)
            }
            let job = jobs.removeFirst()
            let start = cursor
            defer { job.task.cancel() }
            for try await event in job.events {
                try Task.checkCancellation()
                switch event {
                case .progress(let count):
                    if count > cursor { await progress(count) }
                case .finished(let result):
                    guard result.bytes.lowerBound <= cursor, result.bytes.upperBound > cursor
                    else { throw DownloadError.damaged }
                    let handle = try FileHandle(forReadingFrom: result.file)
                    defer { try? handle.close() }
                    try handle.seek(toOffset: UInt64(cursor - result.bytes.lowerBound))
                    while cursor < result.bytes.upperBound {
                        try Task.checkCancellation()
                        let limit = min(2 * 1024 * 1024, result.bytes.upperBound - cursor)
                        guard let data = try handle.read(upToCount: Int(limit)), !data.isEmpty
                        else { throw DownloadError.damaged }
                        cursor += Int64(data.count)
                        try await receive(data, cursor)
                    }
                    await progress(cursor)
                }
            }
            try Task.checkCancellation()
            guard cursor > start else { throw DownloadError.damaged }
        }
    }
}
#endif
