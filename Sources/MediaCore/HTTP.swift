import Foundation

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

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 60
        return URLSession(configuration: config, delegate: RedirectPolicy(), delegateQueue: nil)
    }()

    static func image(_ url: URL) async throws -> Data {
        let limit = 1_048_576
        let (bytes, response) = try await session.bytes(from: url)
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
        language: String? = nil) async throws
        -> Data
    {
        var request = URLRequest(url: url)
        if let authorization { request.setValue(authorization, forHTTPHeaderField: "Authorization") }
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

private final class RedirectPolicy: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        guard let a = task.originalRequest?.url, let b = request.url,
            a.host() == b.host(), a.port == b.port, a.scheme == b.scheme
        else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }
}
