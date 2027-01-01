// SPDX-License-Identifier: MPL-2.0
#if !KATER_IOS15 && (KATER_TEST || DEBUG)
import Foundation

/// DroppedNeedle v3.5. One instance for one account lifetime. Cancellation
/// invalidates the whole instance, including any code awaiting approval.
public actor DroppedNeedle {
    public enum Failure: Error, Equatable, Sendable {
        case address, registration, denied, expired, wrongAccount, reconnect
        case unavailable, invalid, offline, limited
    }

    /// Store only in the same device-only keychain record as the connection.
    public struct Credential: Codable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
        let scope: LibraryScope
        let root: URL
        let username, userID, token: String
        let expires: Date?
        public var description: String { "CatalogueCredential(redacted)" }
        public var debugDescription: String { description }
    }

    public struct Approval: Sendable, CustomStringConvertible {
        public let code: String
        public let address: URL
        public let link: URL
        public let deadline: Date
        fileprivate let id: UUID
        public var description: String { "DeviceApproval(redacted)" }
    }

    private struct Grant: Decodable {
        let deviceCode, userCode, verificationUri, verificationUriComplete: String
        let expiresIn, interval: Int
    }

    private struct Token: Decodable {
        let accessToken, tokenType, credentialKind, username: String
        let expiresIn: Int?
    }

    private struct Problem: Decodable { let error: String }

    struct Profile: Decodable, Sendable {
        enum Role: String, Decodable { case user, trusted, admin }
        let id: String
        let username: String?
        let role: Role
    }

    private static let clientID = "cloud.kater.player.test"
    public nonisolated let scope: LibraryScope
    private let username: String
    let transport: CatalogueTransport
    private let pause: @Sendable (Int) async throws -> Void
    private var active: (credential: Credential, profile: Profile)?
    private var pending: (approval: Approval, grant: Grant)?
    private var generation = UUID()
    let pictures = MusicReadCache<String, Data>(seconds: 90, capacity: 12 * 1024 * 1024) { $0.count }
    let pages = MusicReadCache<String, MusicCatalogue>(seconds: 12, capacity: 5) { $0.incomplete ? 0 : 1 }
    var seen = [MusicCatalogue.Hit]()
    var confirmation: Confirmation?
    var sent = Set<RequestID>()

    public init(scope: LibraryScope, address: String, username: String) throws {
        try self.init(scope: scope, address: address, username: username, configuration: HTTP.privateConfiguration(),
                      pause: { try await Task.sleep(for: .seconds($0)) })
    }

    init(scope: LibraryScope, address: String, username: String, configuration: URLSessionConfiguration,
         pause: @escaping @Sendable (Int) async throws -> Void) throws {
        let login = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !login.isEmpty else { throw Failure.wrongAccount }
        self.scope = scope
        self.username = login
        self.pause = pause
        transport = try CatalogueTransport(address: address, configuration: configuration)
    }

    public nonisolated func cancel() { transport.cancel() }

    static func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let value = try? decoder.decode(type, from: data) else { throw Failure.invalid }
        return value
    }

    static func accepted(_ reply: MusicTransport.Reply) throws -> Data {
        switch reply.response.statusCode {
        case 200: return reply.data
        case 401: throw Failure.reconnect
        case 403: throw Failure.denied
        case 404, 405, 501: throw Failure.unavailable
        case 429: throw Failure.limited
        case 500...599: throw Failure.offline
        default: throw Failure.invalid
        }
    }

    private func check(_ attempt: UUID) throws {
        try transport.check()
        guard attempt == generation else { throw CancellationError() }
    }

    /// The server may supply an approval link. Accept only the standard
    /// endpoint under the independently configured HTTPS base and build it locally.
    public func begin() async throws -> Approval {
        guard active == nil else { throw Failure.invalid }
        pending = nil
        let id = UUID()
        generation = id
        let reply = try await transport.receive(.start, form: ["client_id": Self.clientID, "name": "Kater Test"])
        try check(id)
        switch reply.response.statusCode {
        case 400, 401, 403, 409: throw Failure.registration
        default: break
        }
        let grant = try Self.decode(Grant.self, Self.accepted(reply))
        let page = transport.root.appendingPathComponent("connect/device")
        let code = grant.userCode
        guard (1...900).contains(grant.expiresIn), (1...60).contains(grant.interval),
              (1...4096).contains(grant.deviceCode.utf8.count),
              code.wholeMatch(of: /[23456789ABCDEFGHJKLMNPQRSTUVWXYZ]{3}-[23456789ABCDEFGHJKLMNPQRSTUVWXYZ]{3}/) != nil,
              grant.verificationUri == page.absoluteString,
              let link = URL(string: page.absoluteString + "#code=" + code),
              grant.verificationUriComplete == link.absoluteString
        else { throw Failure.address }
        let approval = Approval(code: code, address: page, link: link,
                                deadline: Date().addingTimeInterval(Double(grant.expiresIn)), id: id)
        pending = (approval, grant)
        return approval
    }

    /// RFC 8628 polling. A code is consumed once and may never switch users.
    public func finish(_ approval: Approval) async throws -> Credential {
        guard let pair = pending, pair.approval.id == approval.id else { throw Failure.expired }
        pending = nil
        var interval = max(5, pair.grant.interval)
        let fields = ["grant_type": "urn:ietf:params:oauth:grant-type:device_code",
                      "client_id": Self.clientID, "device_code": pair.grant.deviceCode]
        while Date() < approval.deadline {
            try await pause(interval)
            try check(approval.id)
            guard Date() < approval.deadline else { throw Failure.expired }
            let reply = try await transport.receive(.token, form: fields)
            try check(approval.id)
            if [400, 401, 403].contains(reply.response.statusCode) {
                switch try Self.decode(Problem.self, reply.data).error {
                case "authorization_pending": continue
                case "slow_down": interval += 5; continue
                case "invalid_grant", "expired_token": throw Failure.expired
                case "invalid_client", "unauthorized_client": throw Failure.registration
                case "access_denied": throw Failure.denied
                default: throw Failure.invalid
                }
            }
            let token = try Self.decode(Token.self, Self.accepted(reply))
            guard token.tokenType == "Bearer", token.credentialKind == "device_session",
                  token.expiresIn.map({ $0 > 0 }) ?? true, Self.valid(token.accessToken) else { throw Failure.invalid }
            guard matches(token.username) else { throw Failure.wrongAccount }
            let expires = token.expiresIn.map { Date().addingTimeInterval(Double($0)) }
            let profile = try await identify(token.accessToken, attempt: approval.id)
            let credential = Credential(scope: scope, root: transport.root, username: username,
                                        userID: profile.id, token: token.accessToken, expires: expires)
            active = (credential, profile)
            return credential
        }
        throw Failure.expired
    }

    private static func valid(_ token: String) -> Bool {
        (1...8192).contains(token.utf8.count) && token.utf8.allSatisfy { (33...126).contains($0) }
    }

    private func matches(_ name: String) -> Bool {
        !name.isEmpty && name.caseInsensitiveCompare(username) == .orderedSame
    }

    private func identify(_ bearer: String, attempt: UUID) async throws -> Profile {
        let reply = try await transport.receive(.me, bearer: bearer)
        try check(attempt)
        let profile = try Self.decode(Profile.self, Self.accepted(reply))
        guard !profile.id.isEmpty, let login = profile.username, matches(login) else { throw Failure.wrongAccount }
        return profile
    }

    public func restore(_ credential: Credential) async throws {
        guard active == nil, credential.scope == scope, credential.root == transport.root,
              matches(credential.username), Self.valid(credential.token) else { throw Failure.wrongAccount }
        if let expires = credential.expires, expires <= Date() { throw Failure.reconnect }
        pending = nil
        let attempt = UUID()
        generation = attempt
        let profile = try await identify(credential.token, attempt: attempt)
        guard profile.id == credential.userID else { throw Failure.wrongAccount }
        active = (credential, profile)
    }

    func session() throws -> (credential: Credential, profile: Profile) {
        try transport.check()
        guard let active else { throw Failure.reconnect }
        if let expiry = active.credential.expires, expiry <= Date() { throw Failure.reconnect }
        return active
    }

    func read(_ route: CatalogueTransport.Route, query: [String: String] = [:], image: Bool = false) async throws -> Data {
        let account = try session()
        let reply = try await transport.receive(route, bearer: account.credential.token, query: query, image: image)
        let data = try Self.accepted(reply)
        if image {
            guard reply.response.mimeType?.hasPrefix("image/") == true, !data.isEmpty else { throw Failure.invalid }
        }
        return data
    }
}
#endif
