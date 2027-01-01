// SPDX-License-Identifier: MPL-2.0
import CryptoKit
import Foundation
#if !KATER_IOS15
import Synchronization
#endif

public enum MusicService: String, Codable, CaseIterable, Sendable, Identifiable {
    public var id: String { rawValue }
    case droppedNeedle, navidrome
}

/// Only use a device app password for DroppedNeedle. The Navidrome
/// compatibility login uses the same protocol with a server password.
public enum MusicCredential: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    case apiKey(String)
    case password(username: String, password: String)

    public var description: String { "MusicCredential(redacted)" }
    public var debugDescription: String { description }

    fileprivate func validate() throws {
        func valid(_ field: String) -> Bool {
            !field.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !field.contains(where: \.isNewline)
        }
        switch self {
        case .apiKey(let key):
            guard valid(key) else { throw MusicLibraryError.invalidRequest }
        case .password(let name, let password):
            guard valid(name), valid(password) else { throw MusicLibraryError.invalidRequest }
        }
    }

    fileprivate func parameters() -> [String: String] {
        switch self {
        case .apiKey(let key):
            return ["apiKey": key]
        case .password(let name, let password):
            // Legacy Subsonic token authentication requires a fresh salt per
            // request. Never fall back to sending the password or reuse a key.
            let salt = UUID().uuidString.replacingOccurrences(of: "-", with: "")
            let digest = Insecure.MD5.hash(data: Data((password + salt).utf8))
            return ["u": name, "s": salt, "t": lowercaseHex(Array(digest))]
        }
    }
}

extension OpenSubsonic {
    public static func address(_ input: String, service: MusicService) throws -> URL {
        guard let url = try? HTTP.address(input), url.query == nil, !url.pathComponents.contains(".."),
              url.scheme?.lowercased() == "https" || url.host() == "127.0.0.1" || url.host() == "::1" || url.host() == "[::1]"
        else { throw MusicLibraryError.invalidRequest }
        guard service == .droppedNeedle else { return url }
        // Some clients display the REST endpoint instead of the service root.
        // Leave an arbitrary proxy prefix (including a bare /rest) intact.
        if url.lastPathComponent == "rest" {
            let parent = url.deletingLastPathComponent()
            if parent.lastPathComponent == "subsonic" { return parent }
        }
        return url.lastPathComponent == "subsonic" ? url : url.appendingPathComponent("subsonic")
    }
}

/// One private session per profile and connection. The only unsigned call
/// discovers login methods. Never follow a redirect with a query credential.
final class MusicTransport: Sendable {
    #if !KATER_IOS15
    let browse = MusicReadCache<String, MusicResults>(seconds: 8, capacity: 12)
    #endif
    private let scope: LibraryScope
    private let root: URL
    private struct Access: Sendable { let credential: MusicCredential? }
    private let access: Mutex<Access?>
    private let session, playback: URLSession
    private let reader = MusicReader()
    private let audio = MusicReader()

    init(scope: LibraryScope, root: URL, credential: MusicCredential?,
         configuration: URLSessionConfiguration = HTTP.privateConfiguration()) throws {
        try credential?.validate()
        self.scope = scope
        self.root = root
        access = Mutex(Access(credential: credential))
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 60
        session = URLSession(configuration: configuration, delegate: reader, delegateQueue: nil)
        // A provider may need to prepare the original before encoding.
        configuration.timeoutIntervalForRequest = 45
        configuration.timeoutIntervalForResource = 6 * 60 * 60
        playback = URLSession(configuration: configuration, delegate: audio, delegateQueue: nil)
    }

    deinit { cancel() }

    func cancel() {
        let wasOpen = access.withLock { current in
            defer { current = nil }
            return current != nil
        }
        if wasOpen {
            session.invalidateAndCancel()
            playback.invalidateAndCancel()
        }
    }

    func check() throws {
        try Task.checkCancellation()
        if access.withLock({ $0 == nil }) { throw CancellationError() }
    }

    /// One request per recording. A transcode can ignore Range, so never
    /// start a second encoder just to probe the length.
    func openAudio(_ input: URLRequest, limit: Int?, suffix: String?, preparing: Bool) async throws -> MusicPipe {
        try check()
        let endpoint = root.appendingPathComponent("rest/stream.view")
        guard let url = input.url, var base = URLComponents(url: url, resolvingAgainstBaseURL: false),
              input.httpMethod == "GET", input.httpBody == nil else { throw MusicLibraryError.invalidRequest }
        base.query = nil
        guard base.url == endpoint else { throw MusicLibraryError.invalidRequest }
        let permit: ReadThrottle.Permit?
        do { permit = try ReadThrottle.shared.begin(url, account: scope.id) }
        catch { throw MusicLibraryError.rateLimited }
        defer { ReadThrottle.shared.finish(permit) }
        let pipe = try access.withLock { current in
            guard let current else { throw CancellationError() }
            guard let credential = current.credential else { throw MusicLibraryError.reauthenticate }
            var request = input
            request.url = try HTTP.query(url, credential.parameters())
            request.setValue(limit == nil ? "audio/*, application/octet-stream" : "audio/mpeg", forHTTPHeaderField: "Accept")
            request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
            request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
            request.setValue("bytes=0-", forHTTPHeaderField: "Range")
            if preparing {
                request.allowsExpensiveNetworkAccess = false
                request.allowsConstrainedNetworkAccess = false
                request.allowsCellularAccess = false
            }
            let task = playback.dataTask(with: request)
            task.priority = preparing ? URLSessionTask.lowPriority : URLSessionTask.highPriority
            let pipe = MusicPipe(task: task, permit: permit, transport: self,
                                 request: input, limit: limit, suffix: suffix, preparing: preparing)
            audio.attach(pipe, to: task)
            return pipe
        }
        do {
            _ = try await pipe.read("", from: 0, count: 1)
            try check()
            return pipe
        } catch {
            pipe.cancel()
            throw error
        }
    }

    func metadata(_ request: URLRequest) async throws -> OpenSubsonic.Reply {
        let reply = try await receive(request, limit: HTTP.pageLimit)
        return .init(status: reply.response.statusCode, data: reply.data)
    }

    struct Reply: Sendable {
        let response: HTTPURLResponse
        let data: Data
    }

    func receive(_ input: URLRequest, limit: Int) async throws -> Reply {
        try check()
        guard let url = input.url, var base = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { throw MusicLibraryError.invalidRequest }
        base.query = nil
        let method = url.lastPathComponent
        guard base.url == root.appendingPathComponent("rest").appendingPathComponent(method)
        else { throw MusicLibraryError.invalidRequest }
        var allowed = input.httpMethod == "GET" && input.httpBody == nil &&
            ["ping.view", "getOpenSubsonicExtensions.view", "getArtists.view", "getArtist.view",
             "getAlbumList2.view", "getAlbum.view", "getPlaylists.view", "getPlaylist.view",
             "search3.view", "getCoverArt.view", "stream.view"].contains(method)
        #if !KATER_IOS15 && (KATER_TEST || DEBUG)
        #if !os(tvOS)
        if ["getUser.view", "getSong.view", "download.view"].contains(method) {
            allowed = input.httpBody == nil && (input.httpMethod == "GET" ||
                (method == "download.view" && input.httpMethod == "HEAD"))
        }
        #endif
        if method == "getStarred2.view" || method == "getLyricsBySongId.view" {
            allowed = input.httpMethod == "GET" && input.httpBody == nil
        } else if ["star.view", "unstar.view", "createPlaylist.view", "updatePlaylist.view"].contains(method) {
            allowed = input.httpMethod == "POST" && url.query == nil && input.httpBody?.isEmpty == false &&
                input.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded"
        }
        #endif
        guard allowed else { throw MusicLibraryError.invalidRequest }
        var request = input
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        let permit: ReadThrottle.Permit?
        do { permit = try ReadThrottle.shared.begin(url, account: scope.id) }
        catch { throw MusicLibraryError.rateLimited }
        defer { ReadThrottle.shared.finish(permit) }
        let task = try access.withLock { current in
            guard let current else { throw CancellationError() }
            if method != "getOpenSubsonicExtensions.view" {
                guard let credential = current.credential else { throw MusicLibraryError.reauthenticate }
                #if !KATER_IOS15 && (KATER_TEST || DEBUG)
                if request.httpMethod == "POST" {
                    let signed = try HTTP.query(url, credential.parameters())
                    guard let query = signed.query(percentEncoded: true), var body = request.httpBody
                    else { throw MusicLibraryError.invalidRequest }
                    body.append(contentsOf: ("&" + query).utf8)
                    request.httpBody = body
                } else {
                    request.url = try HTTP.query(url, credential.parameters())
                }
                #else
                request.url = try HTTP.query(url, credential.parameters())
                #endif
            }
            return session.dataTask(with: request)
        }
        do {
            let reply = try await withTaskCancellationHandler {
                try await reader.receive(task, limit: limit, permit: permit)
            } onCancel: { task.cancel() }
            try check()
            return reply
        } catch {
            try check()
            if let error = error as? MusicLibraryError { throw error }
            if error is CancellationError || (error as? URLError)?.code == .cancelled { throw CancellationError() }
            if (error as? URLError)?.code == .timedOut { throw MusicLibraryError.timeout }
            // URLError and its underlying NSError may include the signed URL.
            throw MusicLibraryError.offline
        }
    }
}

/// One bounded reader per ephemeral session. The catalogue needs the
/// response body on OAuth errors. The library still checks status up front.
final class MusicReader: NSObject, URLSessionDataDelegate {
    private let checksSubsonicStatus: Bool

    init(checksSubsonicStatus: Bool = true) {
        self.checksSubsonicStatus = checksSubsonicStatus
    }

    private struct Body {
        let completion: CheckedContinuation<MusicTransport.Reply, Error>
        let limit: Int
        let permit: ReadThrottle.Permit?
        var response: HTTPURLResponse?
        var data = Data()
    }

    private let bodies = Mutex<[Int: Body]>([:])
    private let streams = Mutex<[Int: MusicPipe]>([:])

    func attach(_ pipe: MusicPipe, to task: URLSessionDataTask) {
        streams.withLock { $0[task.taskIdentifier] = pipe }
        task.resume()
    }

    func receive(_ task: URLSessionDataTask, limit: Int, permit: ReadThrottle.Permit?) async throws -> MusicTransport.Reply {
        try await withCheckedThrowingContinuation { completion in
            let registered = bodies.withLock { pending in
                guard !Task.isCancelled, task.state == .suspended else { return false }
                pending[task.taskIdentifier] = Body(completion: completion, limit: limit, permit: permit)
                return true
            }
            if registered { task.resume() } else { completion.resume(throwing: CancellationError()) }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let trust = challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
        completionHandler(trust ? .performDefaultHandling : .rejectProtectionSpace, nil)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
        let id = dataTask.taskIdentifier
        if let pipe = streams.withLock({ $0[id] }) {
            completionHandler(pipe.start(response) ? .allow : .cancel)
            return
        }
        do {
            try bodies.withLock { pending in
                guard let http = response as? HTTPURLResponse, let body = pending[id], body.response == nil
                else { throw MusicLibraryError.invalidResponse }
                ReadThrottle.shared.observe(http, permit: body.permit)
                if checksSubsonicStatus, http.statusCode != 206 {
                    try OpenSubsonic.checkStatus(http.statusCode, method: http.url?.deletingPathExtension().lastPathComponent ?? "")
                }
                guard http.expectedContentLength <= body.limit else { throw MusicLibraryError.invalidResponse }
                pending[id]?.response = http
            }
            completionHandler(.allow)
        } catch {
            bodies.withLock { $0.removeValue(forKey: id) }?.completion.resume(throwing: error)
            completionHandler(.cancel)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let id = dataTask.taskIdentifier
        if let pipe = streams.withLock({ $0[id] }) {
            pipe.append(data)
            return
        }
        let overflow = bodies.withLock { pending -> Body? in
            guard let count = pending[id]?.data.count, let limit = pending[id]?.limit else { return nil }
            guard data.count <= limit - count else { return pending.removeValue(forKey: id) }
            pending[id]?.data.append(data)
            return nil
        }
        if let overflow {
            dataTask.cancel()
            overflow.completion.resume(throwing: MusicLibraryError.invalidResponse)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let pipe = streams.withLock({ $0.removeValue(forKey: task.taskIdentifier) }) {
            pipe.completed(error)
            return
        }
        guard let body = bodies.withLock({ $0.removeValue(forKey: task.taskIdentifier) }) else { return }
        if let error { body.completion.resume(throwing: error) }
        else if let response = body.response {
            body.completion.resume(returning: .init(response: response, data: body.data))
        } else {
            body.completion.resume(throwing: MusicLibraryError.invalidResponse)
        }
    }
}
