import Foundation
import Security
import Synchronization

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

    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 60
        return URLSession(configuration: config, delegate: policy, delegateQueue: nil)
    }()

    // XMLTV can be hundreds of megabytes. Consume the session's temporary
    // download in place and discard it even if parsing fails or is cancelled.
    static func guide(_ url: URL, ids: Set<String>, history: [String: TimeInterval] = [:]) async throws -> Guide.Schedule {
        let (file, response) = try await session.download(from: url)
        defer { try? FileManager.default.removeItem(at: file) }
        try PlaybackIssue.check(response)
        try Task.checkCancellation()
        return try Guide.schedule(file: file, ids: ids, source: url, history: history)
    }

    static func image(_ url: URL, authorization: String? = nil, embyToken: String? = nil, limit: Int = 1_048_576) async throws -> Data {
        var request = URLRequest(url: url)
        if let authorization { request.setValue(authorization, forHTTPHeaderField: "Authorization") }
        if let embyToken { request.setValue(embyToken, forHTTPHeaderField: "X-Emby-Token") }
        let (bytes, response) = try await session.bytes(for: request)
        defer { bytes.task.cancel() }
        try PlaybackIssue.check(response)
        guard response.mimeType?.hasPrefix("image/") == true, response.expectedContentLength <= limit
        else { throw PlaybackIssue.invalidData }
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw PlaybackIssue.invalidData }
            data.append(byte)
        }
        return data
    }

    static func data(_ url: URL, authorization: String? = nil, post: Data? = nil, delete: Bool = false,
        language: String? = nil, embyToken: String? = nil) async throws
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
        do {
            let (data, response) = try await session.data(for: request)
            try PlaybackIssue.check(response)
            return data
        } catch is CancellationError { throw CancellationError() } catch {
            throw error as? PlaybackIssue ?? PlaybackIssue.offline
        }
    }
}

private final class RedirectPolicy: NSObject, URLSessionDownloadDelegate {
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
        guard task.originalRequest?.value(forHTTPHeaderField: "Api-Key") == nil,
            task.originalRequest?.value(forHTTPHeaderField: "trakt-api-key") == nil,
            task.originalRequest?.url?.host() != "api.themoviedb.org",
            task.originalRequest?.value(forHTTPHeaderField: "X-Plex-Token") == nil,
            task.originalRequest?.value(forHTTPHeaderField: "X-Plex-Client-Identifier") == nil,
            let a = task.originalRequest?.url, let b = request.url,
            a.host() == b.host(), a.port == b.port, a.scheme == b.scheme
        else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }
}
