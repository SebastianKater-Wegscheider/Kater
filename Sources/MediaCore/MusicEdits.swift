// SPDX-License-Identifier: MPL-2.0
#if !KATER_IOS15 && (KATER_TEST || DEBUG)
import Foundation

public enum MusicEditFailure: Error, Equatable, Sendable {
    case unavailable, readOnly, changed, uncertain, inProgress
}

/// A provider's count is never used as an index. Pair the ordered IDs with
/// the revision and owner that the user actually inspected.
public struct MusicListSnapshot: Sendable, Identifiable {
    public let id: MusicID
    public let name: String
    public let tracks: [MusicTrack]
    public let count: Int?
    let owner: String?
    let revision: String?
    let readOnly: Bool?

    public var complete: Bool { count == tracks.count }
    public var editable: Bool {
        complete && readOnly == false && owner?.isEmpty == false && revision?.isEmpty == false
    }

    func matches(_ other: Self) -> Bool {
        id == other.id && revision == other.revision && owner == other.owner && name == other.name &&
            tracks.map(\.id) == other.tracks.map(\.id)
    }
}

/// One writer per connected library. No request, membership, playlist import,
/// media deletion or play-reporting endpoints are reachable through this API.
public actor MusicEdits {
    public enum Edit: Sendable {
        case append(MusicID)
        case remove(MusicOccurrence.ID)
        case move(MusicOccurrence.ID, to: Int)
    }

    private let client: OpenSubsonic
    private var sending = false
    private var supportsForms: Bool?

    public init(client: OpenSubsonic) { self.client = client }

    public func available() async throws -> Bool {
        if let supportsForms { return supportsForms }
        let enabled = try await client.extensions().contains { $0.name == "formPost" && $0.versions.contains(1) }
        if enabled { supportsForms = true }
        return enabled
    }

    public func list(_ id: MusicID) async throws -> MusicListSnapshot {
        try await client.playlistSnapshot(id)
    }

    private func checkSong(_ song: MusicID) throws {
        guard song.scope == client.scope, song.kind == .track else { throw MusicLibraryError.invalidRequest }
    }

    private func begin() throws {
        guard !sending else { throw MusicEditFailure.inProgress }
        sending = true
    }

    private func send(_ change: OpenSubsonic.Change) async throws -> MusicID? {
        try Task.checkCancellation()
        do {
            return try await client.post(change)
        } catch let error as MusicLibraryError {
            switch error {
            case .forbidden, .reauthenticate, .rateLimited, .invalidRequest, .missing: throw error
            default: throw MusicEditFailure.uncertain
            }
        }
    }

    public func favourite(_ song: MusicID, value: Bool) async throws -> [MusicTrack] {
        try checkSong(song)
        try begin()
        defer { sending = false }
        guard try await available() else { throw MusicEditFailure.unavailable }
        let current = try await client.favouriteSongs()
        guard current.contains(where: { $0.id == song }) != value else { return current }
        _ = try await send(.favourite(song, value))
        guard let refreshed = try? await client.favouriteSongs(),
              refreshed.contains(where: { $0.id == song }) == value else { throw MusicEditFailure.uncertain }
        return refreshed
    }

    public func create(_ input: String, with song: MusicID) async throws -> MusicListSnapshot {
        try checkSong(song)
        let name = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.utf8.count <= 256, name.rangeOfCharacter(from: .controlCharacters) == nil
        else { throw MusicLibraryError.invalidRequest }
        try begin()
        defer { sending = false }
        guard try await available() else { throw MusicEditFailure.unavailable }
        guard let id = try await send(.create(name, song)), let saved = try? await list(id),
              saved.tracks.map(\.id) == [song] else { throw MusicEditFailure.uncertain }
        return saved
    }

    public func apply(_ edit: Edit, to viewed: MusicListSnapshot) async throws -> MusicListSnapshot {
        guard viewed.id.scope == client.scope else { throw MusicLibraryError.invalidRequest }
        guard viewed.editable else { throw MusicEditFailure.readOnly }
        try begin()
        defer { sending = false }
        var expected = viewed.tracks.map(\.id)
        func position(_ entry: MusicOccurrence.ID) throws -> Int {
            guard entry.playlist == viewed.id, expected.indices.contains(entry.index)
            else { throw MusicLibraryError.invalidRequest }
            return entry.index
        }
        let request: OpenSubsonic.Change
        switch edit {
        case .append(let song):
            try checkSong(song)
            expected.append(song)
            request = .append(viewed.id, song)
        case .remove(let entry):
            let index = try position(entry)
            expected.remove(at: index)
            request = .remove(viewed.id, index)
        case .move(let entry, let target):
            let source = try position(entry)
            guard expected.indices.contains(target), abs(target - source) == 1
            else { throw MusicLibraryError.invalidRequest }
            expected.swapAt(source, target)
            request = .order(viewed.id, expected)
        }
        guard try await available() else { throw MusicEditFailure.unavailable }
        let current = try await list(viewed.id)
        guard current.editable else { throw MusicEditFailure.readOnly }
        guard viewed.matches(current) else { throw MusicEditFailure.changed }
        _ = try await send(request)
        guard let result = try? await list(viewed.id), result.complete, result.tracks.map(\.id) == expected
        else { throw MusicEditFailure.uncertain }
        return result
    }
}
#endif
