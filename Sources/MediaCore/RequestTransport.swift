// SPDX-License-Identifier: MPL-2.0
#if !KATER_IOS15 && (KATER_TEST || DEBUG)
import Foundation

/// Bounded, redirect-free transport. One private cookie jar per Seerr session.
/// Neither passwords nor service tokens are sent to a playback server.
actor RequestTransport {
    typealias Failure = RequestFailure
    struct User: Equatable, Sendable {
        let id: String
        let name: String
        let permissions: Int
        func permits(_ kind: RequestTitle.Kind) -> Bool {
            if kind == .audiobook { return true }
            return permissions & (2 | 32 | (kind == .movie ? 262144 : 524288)) != 0
        }
    }
    private struct SeerrUser: Decodable {
        let id: Int
        let displayName, username, email: String?
        let permissions: Int?
        var user: User {
            User(id: String(id), name: displayName ?? username ?? email ?? String(id), permissions: permissions ?? 0)
        }
    }
    private struct BookUser: Decodable {
        struct Identity: Decodable { let id: String; let username: String? }
        let user: Identity
    }
    private struct Login: Encodable { let email: String; let password: String }
    private let service: RequestService
    nonisolated let root: URL
    private let reader = MusicReader(checksSubsonicStatus: false)
    private let session: URLSession
    private var cookies: [String: String] = [:]
    private var bearer: String?

    init(service: RequestService, address: String, secret: String? = nil,
         configuration: URLSessionConfiguration = HTTP.privateConfiguration()) throws {
        guard let url = try? HTTP.address(address), url.query == nil,
              url.scheme?.lowercased() == "https" || ["127.0.0.1", "localhost", "[::1]"].contains(url.host()),
              !url.pathComponents.contains("..") else { throw Failure.address }
        root = url
        self.service = service
        if let secret {
            guard Self.valid(secret) else { throw Failure.expired }
            if service == .books { bearer = secret }
            else { cookies["connect.sid"] = secret }
        }
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 35
        session = URLSession(configuration: configuration, delegate: reader, delegateQueue: nil)
    }

    nonisolated func close() { session.invalidateAndCancel() }
    deinit { session.invalidateAndCancel() }

    private static func valid(_ secret: String) -> Bool {
        !secret.isEmpty && secret.utf8.count < 8192 &&
        secret.utf8.allSatisfy { (33...126).contains($0) && $0 != 59 && $0 != 44 }
    }

    func login(username: String, secret: String) async throws -> (user: User, secret: String) {
        switch service {
        case .books:
            let value = secret.trimmingCharacters(in: .whitespacesAndNewlines)
            guard value.hasPrefix("rmab_"), Self.valid(value) else { throw Failure.expired }
            bearer = value
            return (try await owner(), value)
        case .seerr:
            let email = username.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !email.isEmpty, !secret.isEmpty else { throw Failure.expired }
            // Populate CSRF cookies before signing in, including on installations
            // that require a token even for the login request.
            struct Status: Decodable { let version: String? }
            let _: Status = try await get("status")
            let reply: SeerrUser = try await post("auth/local", Login(email: email, password: secret))
            let user = try await owner()
            guard user.id == String(reply.id), let cookie = cookies["connect.sid"] else { throw Failure.expired }
            return (user, cookie)
        }
    }

    func owner() async throws -> User {
        switch service {
        case .books:
            let record: BookUser = try await get("auth/me")
            guard !record.user.id.isEmpty else { throw Failure.expired }
            return User(id: record.user.id, name: record.user.username ?? record.user.id, permissions: 0)
        case .seerr:
            let record: SeerrUser = try await get("auth/me")
            guard record.id > 0 else { throw Failure.expired }
            return record.user
        }
    }

    func get<T: Decodable & Sendable>(_ path: String, _ query: [String: String] = [:]) async throws -> T {
        try await exchange(path, query: query, body: nil)
    }

    func post<T: Decodable & Sendable>(_ path: String, _ input: some Encodable & Sendable) async throws -> T {
        try await exchange(path, query: [:], body: JSONEncoder().encode(input))
    }

    private func exchange<T: Decodable>(_ path: String, query: [String: String], body: Data?) async throws -> T {
        try Task.checkCancellation()
        guard path.split(separator: "/").allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else { throw Failure.invalid }
        let base = root.appending(path: service == .books ? "api" : "api/v1")
        let url = try HTTP.query(base.appending(path: path), query)
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if service == .books {
            guard let bearer else { throw Failure.expired }
            request.setValue("Bearer " + bearer, forHTTPHeaderField: "Authorization")
        } else {
            if !cookies.isEmpty {
                request.setValue(cookies.map { $0.key + "=" + $0.value }.joined(separator: "; "), forHTTPHeaderField: "Cookie")
            }
            if body != nil, let token = cookies["XSRF-TOKEN"] {
                request.setValue(token, forHTTPHeaderField: "X-XSRF-TOKEN")
            }
        }
        let task = session.dataTask(with: request)
        let reply: MusicTransport.Reply
        do {
            reply = try await withTaskCancellationHandler {
                try await reader.receive(task, limit: 4 * 1024 * 1024, permit: nil)
            } onCancel: { task.cancel() }
        } catch {
            try Task.checkCancellation()
            throw Failure.unavailable
        }
        try Task.checkCancellation()
        guard reply.response.url == request.url else { throw Failure.invalid }
        switch reply.response.statusCode {
        case 200...299: break
        case 401: throw Failure.expired
        case 403: throw Failure.forbidden
        case 404: throw Failure.missing
        case 409: throw Failure.duplicate
        case 429: throw Failure.quota
        default: throw Failure.unavailable
        }
        if service == .seerr, let fields = reply.response.allHeaderFields as? [String: String] {
            for cookie in HTTPCookie.cookies(withResponseHeaderFields: fields, for: url)
                where ["connect.sid", "_csrf", "XSRF-TOKEN"].contains(cookie.name) && Self.valid(cookie.value) {
                cookies[cookie.name] = cookie.value
            }
        }
        do { return try JSONDecoder().decode(T.self, from: reply.data) }
        catch { throw Failure.invalid }
    }
}
#endif
