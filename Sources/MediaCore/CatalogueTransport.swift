// SPDX-License-Identifier: MPL-2.0
#if !KATER_IOS15 && (KATER_TEST || DEBUG)
import Foundation
import Synchronization

/// Never reuse a playback URLSession, its password, or a browser cookie.
/// Routes are constructed here from literal paths and typed identifiers.
final class CatalogueTransport: Sendable {
    enum Route: Sendable {
        case start, token, me, albums, artists, search
        case artistImage(UUID), albumImage(UUID), releases(UUID), topAlbums(UUID), tracks(UUID)
        case active, history, askTrack, askAlbum, events

        var path: String {
            switch self {
            case .start: "auth/app-connect/device"
            case .token: "auth/app-connect/token"
            case .me: "me"
            case .albums: "home/popular/albums"
            case .artists: "home/trending/artists"
            case .search: "search"
            case .active: "requests/active"
            case .history: "requests/history"
            case .askTrack: "requests/tracks"
            case .askAlbum: "requests/albums"
            case .events: "events/stream"
            case .releases(let id): "artists/" + id.uuidString.lowercased() + "/releases"
            case .topAlbums(let id): "artists/" + id.uuidString.lowercased() + "/top-albums"
            case .tracks(let id): "albums/" + id.uuidString.lowercased() + "/tracks"
            case .artistImage(let id): "covers/artist/" + id.uuidString.lowercased()
            case .albumImage(let id): "covers/release-group/" + id.uuidString.lowercased()
            }
        }
    }

    let root: URL
    private let reader = MusicReader(checksSubsonicStatus: false)
    private let session, events, covers: URLSession
    private let images = MusicReader(checksSubsonicStatus: false)
    private let closed = Mutex(false)

    init(address: String, configuration: URLSessionConfiguration) throws {
        let api = try OpenSubsonic.address(address, service: .droppedNeedle)
        let base = api.deletingLastPathComponent()
        #if DEBUG && (targetEnvironment(simulator) || os(macOS))
        let loopback = base.host() == "127.0.0.1"
        #else
        let loopback = false
        #endif
        guard base.scheme?.lowercased() == "https" || loopback,
              !api.pathComponents.contains("."), !api.pathComponents.contains("..")
        else { throw DroppedNeedle.Failure.address }
        root = base
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = 18
        configuration.timeoutIntervalForResource = 35
        session = URLSession(configuration: configuration, delegate: reader, delegateQueue: nil)
        // Separate IDs and transfer slots keep a long shelf of images
        // from occupying the search, session and request connections.
        let originalLimit = configuration.httpMaximumConnectionsPerHost
        configuration.httpMaximumConnectionsPerHost = 3
        covers = URLSession(configuration: configuration, delegate: images, delegateQueue: nil)
        configuration.httpMaximumConnectionsPerHost = originalLimit
        configuration.timeoutIntervalForResource = 90
        events = URLSession(configuration: configuration)
    }

    deinit { cancel() }

    func cancel() {
        let wasOpen = closed.withLock { value in
            defer { value = true }
            return !value
        }
        if wasOpen {
            session.invalidateAndCancel()
            events.invalidateAndCancel()
            covers.invalidateAndCancel()
        }
    }

    func check() throws {
        try Task.checkCancellation()
        if closed.withLock({ $0 }) { throw CancellationError() }
    }

    func receive(_ route: Route, bearer: String? = nil, query: [String: String] = [:],
                 form: [String: String]? = nil, image: Bool = false, json: Data? = nil) async throws -> MusicTransport.Reply {
        try check()
        let url = root.appendingPathComponent("api/v3").appendingPathComponent(route.path)
        var request = URLRequest(url: query.isEmpty ? url : try HTTP.query(url, query))
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        request.setValue(image ? "image/*" : "application/json", forHTTPHeaderField: "Accept")
        if let bearer {
            request.setValue("Bearer " + bearer, forHTTPHeaderField: "Authorization")
        }
        switch route {
        case .askAlbum, .askTrack:
            guard let json, bearer != nil, query.isEmpty, form == nil else { throw DroppedNeedle.Failure.invalid }
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = json
        default:
            guard json == nil else { throw DroppedNeedle.Failure.invalid }
        }
        if let form {
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
            let fields = try form.sorted { $0.key < $1.key }.map { name, value in
                guard let escaped = value.addingPercentEncoding(withAllowedCharacters: allowed)
                else { throw DroppedNeedle.Failure.invalid }
                return name + "=" + escaped
            }
            request.httpBody = Data(fields.joined(separator: "&").utf8)
        }
        let task = try closed.withLock { closed in
            guard !closed else { throw CancellationError() }
            return (image ? covers : session).dataTask(with: request)
        }
        do {
            let reply = try await withTaskCancellationHandler {
                try await (image ? images : reader).receive(task, limit: image ? 6_000_000 : 2_000_000, permit: nil)
            } onCancel: { task.cancel() }
            try check()
            guard reply.response.url == request.url, !(300..<400).contains(reply.response.statusCode)
            else { throw DroppedNeedle.Failure.invalid }
            return reply
        } catch {
            try check()
            if let error = error as? DroppedNeedle.Failure { throw error }
            if error is CancellationError || (error as? URLError)?.code == .cancelled { throw CancellationError() }
            if error is MusicLibraryError { throw DroppedNeedle.Failure.invalid }
            // Never propagate an NSError containing the request or query.
            throw DroppedNeedle.Failure.offline
        }
    }
}

extension CatalogueTransport {
    /// Treat a relevant event as a hint only. Skip the data payload,
    /// including any administrative fields. Bound time, line and byte count.
    func waitForChange(_ token: String) async throws {
        try check()
        let url = root.appendingPathComponent("api/v3").appendingPathComponent(Route.events.path)
        var request = URLRequest(url: url)
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        do {
            let (bytes, response) = try await events.bytes(for: request, delegate: reader)
            defer { bytes.task.cancel() }
            guard let http = response as? HTTPURLResponse, http.url == url else { throw DroppedNeedle.Failure.invalid }
            if http.statusCode == 401 { throw DroppedNeedle.Failure.reconnect }
            guard http.statusCode == 200, http.mimeType == "text/event-stream" else { throw DroppedNeedle.Failure.unavailable }
            var line: [UInt8] = []
            var count = 0
            for try await byte in bytes {
                count += 1
                if count > 2_000_000 { break }
                if byte == 10 || byte == 13 {
                    if line.count < 96, line.starts(with: "event:".utf8) {
                        let name = String(decoding: line.dropFirst(6), as: UTF8.self).trimmingCharacters(in: .whitespaces)
                        if ["requests_decided", "request_imported", "library_changed", "activity.changed"].contains(name) {
                            try check()
                            return
                        }
                    }
                    line.removeAll(keepingCapacity: true)
                } else if line.count < 96 {
                    line.append(byte)
                }
            }
            throw DroppedNeedle.Failure.unavailable
        } catch {
            try check()
            if let error = error as? DroppedNeedle.Failure { throw error }
            throw DroppedNeedle.Failure.offline
        }
    }
}

extension DroppedNeedle {
    /// Use only while an authenticated activity view is in the foreground.
    public func waitForActivity() async throws {
        try await transport.waitForChange(session().credential.token)
    }
}
#endif
