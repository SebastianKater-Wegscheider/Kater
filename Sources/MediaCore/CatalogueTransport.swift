// SPDX-License-Identifier: MPL-2.0
#if !KATER_IOS15 && (KATER_TEST || DEBUG)
import Foundation
import Synchronization

/// Never reuse a playback URLSession, its password, or a browser cookie.
/// Routes are constructed here from literal paths and typed identifiers.
final class CatalogueTransport: Sendable {
    enum Route {
        case start, token, me, albums, artists, search
        case artistImage(UUID), albumImage(UUID)

        var path: String {
            switch self {
            case .start: "auth/app-connect/device"
            case .token: "auth/app-connect/token"
            case .me: "me"
            case .albums: "home/popular/albums"
            case .artists: "home/trending/artists"
            case .search: "search"
            case .artistImage(let id): "covers/artist/" + id.uuidString.lowercased()
            case .albumImage(let id): "covers/release-group/" + id.uuidString.lowercased()
            }
        }
    }

    let root: URL
    private let reader = MusicReader(checksSubsonicStatus: false)
    private let session: URLSession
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
    }

    deinit { cancel() }

    func cancel() {
        let wasOpen = closed.withLock { value in
            defer { value = true }
            return !value
        }
        if wasOpen { session.invalidateAndCancel() }
    }

    func check() throws {
        try Task.checkCancellation()
        if closed.withLock({ $0 }) { throw CancellationError() }
    }

    func receive(_ route: Route, bearer: String? = nil, query: [String: String] = [:],
                 form: [String: String]? = nil, image: Bool = false) async throws -> MusicTransport.Reply {
        try check()
        let url = root.appendingPathComponent("api/v3").appendingPathComponent(route.path)
        var request = URLRequest(url: query.isEmpty ? url : try HTTP.query(url, query))
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        request.setValue(image ? "image/*" : "application/json", forHTTPHeaderField: "Accept")
        if let bearer {
            request.setValue("Bearer " + bearer, forHTTPHeaderField: "Authorization")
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
            return session.dataTask(with: request)
        }
        do {
            let reply = try await withTaskCancellationHandler {
                try await reader.receive(task, limit: image ? 6_000_000 : 2_000_000, permit: nil)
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
#endif
