import Foundation
import Security
#if !KATER_IOS15
import Synchronization
#endif

enum HTTP {
    static func address(_ string: String) throws -> URL {
        let input = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: input), let host = url.host(), !host.isEmpty,
            ["http", "https"].contains(url.scheme?.lowercased()), url.user == nil,
            url.password == nil, url.fragment == nil
        else { throw PlaybackIssue.invalidAddress }
        return url
    }

    static func query(_ url: URL, _ values: [String: String]) throws -> URL {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw PlaybackIssue.invalidAddress
        }
        let items = values.map { URLQueryItem(name: $0.key, value: $0.value) }
        parts.queryItems = (parts.queryItems ?? []) + items
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let result = parts.url else { throw PlaybackIssue.invalidAddress }
        return result
    }

    private static let policy = RedirectPolicy()

    static func playbackAnchor(for url: URL) -> Data? {
        guard url.scheme?.lowercased() == "https", let host = url.host() else { return nil }
        return policy.anchors.withLock { $0[host.lowercased()]?[url.port ?? 443] }
    }

    static func privateConfiguration() -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        return config
    }

    static let session: URLSession = {
        let config = privateConfiguration()
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 60
        return URLSession(configuration: config, delegate: policy, delegateQueue: nil)
    }()

    // A socket can outlive the one-minute resource limit on ordinary API requests.
    static let libraryEvents: URLSession = {
        let config = privateConfiguration()
        config.timeoutIntervalForRequest = 30
        return URLSession(configuration: config, delegate: RedirectPolicy(), delegateQueue: nil)
    }()

    // Keep the idle timeout for stalled connections. A healthy multi-GB
    // transfer can take far longer than the one-minute API request budget.
    static let transferSession: URLSession = {
        let config = privateConfiguration()
        config.timeoutIntervalForRequest = 15
        return URLSession(configuration: config, delegate: RedirectPolicy(), delegateQueue: nil)
    }()

    // XMLTV can take minutes on a healthy mobile connection. Limit idle
    // periods separately from the whole download. Keep the delegate's
    // byte ceiling, redirect checks and per-session task IDs isolated.
    static let guideSession: URLSession = {
        let config = privateConfiguration()
        config.timeoutIntervalForRequest = 45
        config.timeoutIntervalForResource = 15 * 60
        return URLSession(configuration: config, delegate: RedirectPolicy(), delegateQueue: nil)
    }()

    // XMLTV can be hundreds of megabytes. Consume the session's temporary
    // download in place and discard it even if parsing fails or is cancelled.
    static func guide(_ url: URL, ids: Set<String>, history: [String: TimeInterval] = [:]) async throws -> Guide.Schedule {
        let permit = try ReadThrottle.shared.begin(url)
        defer { ReadThrottle.shared.finish(permit) }
        let (file, response) = try await guideSession.download(from: url)
        defer { try? FileManager.default.removeItem(at: file) }
        ReadThrottle.shared.observe(response, permit: permit)
        try PlaybackIssue.check(response)
        try Task.checkCancellation()
        return try Guide.schedule(file: file, ids: ids, source: url, history: history)
    }

    static func image(_ url: URL, authorization: String? = nil, embyToken: String? = nil, limit: Int = 1_048_576) async throws -> Data {
        var request = URLRequest(url: url)
        if let authorization { request.setValue(authorization, forHTTPHeaderField: "Authorization") }
        if let embyToken { request.setValue(embyToken, forHTTPHeaderField: "X-Emby-Token") }
        return try await fetch(request, limit: limit, image: true)
    }

    static let pageLimit = 16 * 1024 * 1024
    static let artworkLimit = 8 * 1024 * 1024

    // Collect only finite responses. Streaming video and file-backed XMLTV
    // downloads use separate URLSession APIs with their own limits.
    static func fetch(_ request: URLRequest, limit: Int = pageLimit, image: Bool = false) async throws -> Data {
        do {
            return try await CatalogueReads.recoveringInterruption(request, image: image) {
                try await receive(request, limit: limit, image: image)
            }
        } catch {
            try Task.checkCancellation()
            if error is CancellationError { throw error }
            throw error as? PlaybackIssue ?? PlaybackIssue.offline
        }
    }

    // Playback ranges share the session's redirect and trust policy, but
    // have their own retry budget and must not wait on catalogue requests.
    static func readRange(_ request: URLRequest, offset: Int64, count: Int) async throws -> Data {
        do {
            return try await receive(request, limit: count, image: false, rangeOffset: offset)
        } catch {
            try Task.checkCancellation()
            throw error
        }
    }

    private static func receive(_ request: URLRequest, limit: Int, image: Bool, rangeOffset: Int64? = nil) async throws -> Data {
        try Task.checkCancellation()
        let permit = try rangeOffset == nil && request.httpMethod == "GET" ? ReadThrottle.shared.begin(request.url) : nil
        defer { ReadThrottle.shared.finish(permit) }
        let task = session.dataTask(with: request)
        let data = try await withTaskCancellationHandler {
            try await policy.receive(task, limit: limit, image: image, permit: permit, rangeOffset: rangeOffset)
        } onCancel: {
            task.cancel()
        }
        try Task.checkCancellation()
        return data
    }

    static func data(_ url: URL, authorization: String? = nil, post: Data? = nil, delete: Bool = false,
        language: String? = nil, embyToken: String? = nil, limit: Int = pageLimit) async throws
        -> Data
    {
        var request = URLRequest(url: url)
        if let authorization { request.setValue(authorization, forHTTPHeaderField: "Authorization") }
        if let embyToken { request.setValue(embyToken, forHTTPHeaderField: "X-Emby-Token") }
        if let language { request.setValue(language, forHTTPHeaderField: "Accept-Language") }
        if delete {
            request.httpMethod = "DELETE"
        } else if let post {
            request.httpMethod = "POST"
            request.httpBody = post
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return try await fetch(request, limit: limit)
    }
}

private final class RedirectPolicy: NSObject, URLSessionDownloadDelegate, URLSessionDataDelegate {
    private struct Body {
        let limit: Int
        let image: Bool
        let completion: CheckedContinuation<Data, Error>
        let permit: ReadThrottle.Permit?
        let rangeOffset: Int64?
        var data = Data()
        var accepted = false
        var skip: Int64 = 0
        var partialLength: Int?

        // False means an unsatisfiable range at or past EOF. Ignore any
        // response body, which may be an HTML error page.
        mutating func accept(_ response: URLResponse) throws -> Bool {
            guard !accepted else { throw PlaybackIssue.invalidData }
            if let offset = rangeOffset {
                guard let http = response as? HTTPURLResponse else { throw PlaybackIssue.invalidData }
                if http.statusCode == 416, let range = http.value(forHTTPHeaderField: "Content-Range"),
                    range.hasPrefix("bytes */"), let length = Int64(range.dropFirst(8)), length >= 0, offset >= length {
                    return false
                }
                try PlaybackIssue.check(http)
                switch http.statusCode {
                case 206:
                    partialLength = Int(try HTTPFileSource.partialEnd(http, offset: offset, count: limit) - offset)
                case 200:
                    // The server ignored Range. Discard the prefix as it
                    // arrives and cancel as soon as the requested block fits.
                    skip = offset
                default: throw PlaybackIssue.invalidData
                }
                data.reserveCapacity(partialLength ?? limit)
            } else {
                ReadThrottle.shared.observe(response, permit: permit)
                try PlaybackIssue.check(response)
                guard response.expectedContentLength <= limit, !image || response.mimeType?.hasPrefix("image/") == true
                else { throw PlaybackIssue.invalidData }
            }
            accepted = true
            return true
        }

        mutating func append(_ chunk: Data) throws -> Bool {
            let discard = Int(min(skip, Int64(chunk.count)))
            skip -= Int64(discard)
            let bytes = chunk.dropFirst(discard)
            let remaining = (partialLength ?? limit) - data.count
            if rangeOffset != nil && partialLength == nil {
                data.append(bytes.prefix(remaining))
                return data.count == limit
            }
            guard bytes.count <= remaining else { throw PlaybackIssue.invalidData }
            data.append(bytes)
            return false
        }
    }

    private let bodies = Mutex<[Int: Body]>([:])

    func receive(_ task: URLSessionDataTask, limit: Int, image: Bool, permit: ReadThrottle.Permit?,
                 rangeOffset: Int64?) async throws -> Data {
        let id = task.taskIdentifier
        return try await withCheckedThrowingContinuation { completion in
            // Cancellation can arrive before registration. Check while holding
            // the same lock as didComplete so a callback cannot be lost.
            let registered = bodies.withLock { pending in
                guard !Task.isCancelled else { return false }
                pending[id] = Body(limit: limit, image: image, completion: completion, permit: permit, rangeOffset: rangeOffset)
                return true
            }
            if registered { task.resume() } else { completion.resume(throwing: CancellationError()) }
        }
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        let id = dataTask.taskIdentifier
        do {
            let eof = try bodies.withLock { pending -> Body? in
                guard try pending[id]?.accept(response) == false else { return nil }
                return pending.removeValue(forKey: id)
            }
            eof?.completion.resume(returning: Data())
            completionHandler(eof == nil ? .allow : .cancel)
        } catch {
            let body = bodies.withLock { $0.removeValue(forKey: id) }
            body?.completion.resume(throwing: error)
            completionHandler(.cancel)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let id = dataTask.taskIdentifier
        do {
            let complete = try bodies.withLock { pending -> Body? in
                guard try pending[id]?.append(data) == true else { return nil }
                return pending.removeValue(forKey: id)
            }
            if let complete {
                dataTask.cancel()
                complete.completion.resume(returning: complete.data)
            }
        } catch {
            let body = bodies.withLock { $0.removeValue(forKey: id) }
            dataTask.cancel()
            body?.completion.resume(throwing: error)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let id = task.taskIdentifier
        guard let body = bodies.withLock({ $0.removeValue(forKey: id) }) else { return }
        if let error { body.completion.resume(throwing: error) }
        else if body.accepted, body.partialLength == nil || body.data.count == body.partialLength {
            body.completion.resume(returning: body.data)
        }
        else { body.completion.resume(throwing: PlaybackIssue.invalidData) }
    }

    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
    ) {
        if max(totalBytesWritten, totalBytesExpectedToWrite) > Guide.downloadLimit { downloadTask.cancel() }
    }

    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL
    ) {
        // The async download API delivers the file directly to guide(_:ids:).
    }

    // The bundled GnuTLS has no access to the iOS trust store. Keep only the
    // system-validated root for this origin, in memory, for direct playback.
    // URLSession still applies its normal server authentication and ATS rules.
    let anchors = Mutex<[String: [Int: Data]]>([:])

    func urlSession(
        _ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        defer { completionHandler(.performDefaultHandling, nil) }
        let space = challenge.protectionSpace
        guard space.authenticationMethod == NSURLAuthenticationMethodServerTrust,
            let trust = space.serverTrust, SecTrustEvaluateWithError(trust, nil),
            let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
            let root = chain.last
        else { return }
        let data = SecCertificateCopyData(root) as Data
        anchors.withLock { $0[space.host.lowercased(), default: [:]][space.port] = data }
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        guard !(task is URLSessionWebSocketTask),
            task.originalRequest?.value(forHTTPHeaderField: "Api-Key") == nil,
            task.originalRequest?.value(forHTTPHeaderField: "trakt-api-key") == nil,
            task.originalRequest?.url?.host() != "api.themoviedb.org",
            task.originalRequest?.value(forHTTPHeaderField: "X-Plex-Token") == nil,
            task.originalRequest?.value(forHTTPHeaderField: "X-Plex-Client-Identifier") == nil,
            let a = task.originalRequest?.url, let b = request.url,
            b.user == nil, b.password == nil, a.host() == b.host(), a.port == b.port, a.scheme == b.scheme
        else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }
}
