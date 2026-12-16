import Foundation

/// A provider implements only the capabilities it can actually offer.
public protocol ServerAuthentication: Sendable {
    func login() async throws -> Account
    func logout() async throws
}

public protocol CatalogueProvider: Sendable {
    func library() async throws -> Shelf
}

public typealias TrackSelection = @Sendable ([Track], [Track]) -> (audio: Int?, captions: Int?, missing: Bool)

public protocol FilmPlayback: Sendable {
    func prepare(
        _ film: Film, audio: Int?, captions: Int?, requireStream: Bool,
        policy: TranscodingPolicy, maxBitrate: Int?, mediaSource: String?,
        preferredSource: String?, enableMPV: Bool, forcedOnly: Bool, preferences: TrackSelection?
    ) async throws -> Ticket
    func endStream(_ ticket: Ticket) async
}

public enum ProgressEvent: Sendable { case play, progress, stop }

protocol ProgressServer: Sendable {
    func watchState(_ item: String) async throws -> WatchState
    func send(_ event: ProgressEvent, record: ProgressRecord, paused: Bool) async throws
}

public struct MediaCollection: Identifiable, Sendable, Codable {
    public let serverID: String
    public let name: String
    let kind: String?
    public private(set) var owner: UUID?
    public var id: String { owner.map { $0.uuidString + "/" + serverID } ?? serverID }

    public init(id: String, name: String, kind: String? = nil) {
        serverID = id
        self.name = name
        self.kind = kind
    }

    public func scoped(to account: Account) -> Self {
        var result = self
        result.owner = account.id
        return result
    }

    // Keep the build 31 cache representation.
    enum CodingKeys: String, CodingKey {
        case serverID = "Id", name = "Name", kind = "CollectionType"
    }
}

extension IPTV: CatalogueProvider {
    public func library() async throws -> Shelf { try await load() }
}

extension Jellyfin: ServerAuthentication, CatalogueProvider, FilmPlayback {}
