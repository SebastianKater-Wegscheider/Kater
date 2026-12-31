// SPDX-License-Identifier: MPL-2.0
#if !KATER_IOS15 && (KATER_TEST || DEBUG)
import Foundation

/// A personal account is paired explicitly. Its session never doubles as a
/// Jellyfin or Audiobookshelf login. Only the opaque handle leaves the vault.
public enum RequestService: String, Codable, Hashable, Sendable, CaseIterable {
    case seerr = "Seerr", books = "ReadMeABook"
}

public struct RequestPair: Codable, Hashable, Sendable, Identifiable {
    public let id: UUID
    public let service: RequestService
    public let profile: UUID
    public let library: UUID
    public let root: URL
    public let userID: String
    public let name: String
}

public enum RequestFailure: Error, Equatable, Sendable {
    case address, expired, forbidden, quota, duplicate, unavailable, invalid, uncertain, changed, missing
}

public struct RequestTitle: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable { case movie, tv, audiobook }
    public struct Season: Codable, Hashable, Identifiable, Sendable {
        public let id: Int
        public let count: Int
        public let held: Bool
    }
    public let kind: Kind
    public let externalID: String
    public let title: String
    public let year: String?
    public let author: String?
    public let narrator: String?
    public let language: String?
    public let abridged: Bool?
    public let minutes: Int?
    public let seasons: [Season]
    public let held: Bool
    public var id: String { kind.rawValue + "/" + externalID }
    public var service: RequestService { kind == .audiobook ? .books : .seerr }

    init(kind: Kind, externalID: String, title: String, year: String? = nil, author: String? = nil,
         narrator: String? = nil, language: String? = nil, abridged: Bool? = nil, minutes: Int? = nil,
         seasons: [Season] = [], held: Bool = false) {
        self.kind = kind
        self.externalID = externalID
        self.title = title
        self.year = year
        self.author = author
        self.narrator = narrator
        self.language = language
        self.abridged = abridged
        self.minutes = minutes
        self.seasons = seasons
        self.held = held
    }

    var reliable: Bool {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        if kind == .audiobook {
            return Self.asin(externalID) && author?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        }
        guard let id = Int(externalID), id > 0 else { return false }
        return String(id) == externalID
    }

    static func asin(_ value: String) -> Bool {
        value.utf8.count == 10 && value.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) }
    }
}

public struct PersonalRequest: Codable, Hashable, Sendable, Identifiable {
    public enum State: String, Codable, Sendable {
        case pending, approved, upcoming, processing, complete, denied, failed, cancelled, uncertain, unknown
        public var active: Bool { self != .denied && self != .failed && self != .cancelled }
    }
    public let id: String
    public let item: RequestTitle
    public let seasons: Set<Int>
    public let state: State
    public let libraryAsin: String?

    func preserving(_ requested: RequestTitle?) -> PersonalRequest {
        guard let requested, requested.kind == .audiobook, item.kind == .audiobook else { return self }
        return PersonalRequest(id: id, item: requested, seasons: [], state: state,
                               libraryAsin: libraryAsin ?? (requested.id != item.id ? item.externalID : nil))
    }

    func overlaps(_ item: RequestTitle, seasons: Set<Int>) -> Bool {
        guard self.item.id == item.id, state.active else { return false }
        return item.kind != .tv || self.seasons.isEmpty || !self.seasons.isDisjoint(with: seasons)
    }
}

public struct RequestReview: Sendable, Identifiable {
    public let id: UUID
    public let account: UUID
    public let item: RequestTitle
    public let seasons: Set<Int>
    public let remaining: Int?
}

/// Stored only in the profile's protected account slot.
struct RequestSession: Codable, Sendable {
    let pair: RequestPair
    let secret: String
    var pending: [PersonalRequest]
    /// The provider may replace its displayed metadata when a recording
    /// arrives. Keep the listener's confirmed edition with this login only.
    var editions: [String: RequestTitle]?
}

public actor PersonalCatalogue {
    typealias Failure = RequestFailure
    public nonisolated let pair: RequestPair
    let transport: RequestTransport
    var confirmation: RequestReview?
    var submitting = false
    var active = true
    let vault: Vault
    var generation = UUID()

    init(session: RequestSession, vault: Vault, transport: RequestTransport) {
        self.pair = session.pair
        self.transport = transport
        self.vault = vault
    }

    public func end() {
        active = false
        generation = UUID()
        confirmation = nil
        transport.close()
    }

    public struct SignIn: Sendable {
        let session: RequestSession
        public var pair: RequestPair { session.pair }
    }

    public static func signIn(service: RequestService, address: String, username: String, secret: String,
                              profile: UUID, library: UUID) async throws -> SignIn {
        let transport = try RequestTransport(service: service, address: address)
        defer { transport.close() }
        let auth = try await transport.login(username: username, secret: secret)
        let pair = RequestPair(id: UUID(), service: service, profile: profile, library: library,
                               root: transport.root, userID: auth.user.id, name: auth.user.name)
        return SignIn(session: RequestSession(pair: pair, secret: auth.secret, pending: []))
    }

    public func search(_ term: String, page: Int = 1) async throws -> [RequestTitle] {
        let query = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard active, !query.isEmpty, query.count <= 256, (1...100).contains(page) else { throw Failure.invalid }
        _ = try await owner()
        let items: [RequestTitle]
        switch pair.service {
        case .books:
            let result: BookResults = try await transport.get("audiobooks/search", ["q": query, "page": String(page)])
            items = result.results.compactMap { $0.item }
        case .seerr:
            let result: VideoResults = try await transport.get("search", ["query": query, "page": String(page)])
            items = result.results.compactMap { $0.item() }
        }
        try check()
        var ids = Set<String>()
        return items.filter { ids.insert($0.id).inserted }
    }

    public func detail(_ hit: RequestTitle) async throws -> RequestTitle {
        try check()
        guard hit.service == pair.service, hit.reliable else { throw Failure.invalid }
        if pair.service == .books { return hit }
        try await vault.verifyRequestPair(pair)
        let result: Video = try await transport.get(hit.id)
        try check()
        guard let item = result.item(hit.kind), hit.id == item.id else { throw Failure.invalid }
        return item
    }

    func check() throws {
        try Task.checkCancellation()
        guard active else { throw Failure.changed }
    }
}
#endif
