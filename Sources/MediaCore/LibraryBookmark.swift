// SPDX-License-Identifier: MPL-2.0
import CryptoKit
import Foundation

/// A local reference must not retain names, provider URLs, artwork or access
/// tokens. Resolve it against this profile's visible shelf before displaying it.
public struct LibraryBookmark: Hashable, Codable, Sendable {
    enum Kind: String, Codable { case video, book, station }
    let kind: Kind
    public let profile: UUID
    let item: Data
    let programme: Data?

    private static func digest(_ values: String...) -> Data {
        var hash = SHA256()
        for value in values {
            hash.update(data: Data("\(value.utf8.count):".utf8))
            hash.update(data: Data(value.utf8))
        }
        return Data(hash.finalize())
    }

    public static func video(_ film: Film, profile: UUID) -> Self {
        Self(kind: .video, profile: profile, item: digest(profile.uuidString, film.id, film.titleItemID), programme: nil)
    }

    public static func book(_ book: Audiobook, library: UUID, profile: UUID) -> Self {
        // A server can reuse a library item ID for a different narration.
        let key = digest(profile.uuidString, library.uuidString, book.id, book.title, book.author ?? "",
                         book.narrator ?? "", String(book.duration))
        return Self(kind: .book, profile: profile, item: key, programme: nil)
    }

    public static func station(_ channel: Channel, show: Programme? = nil, profile: UUID) -> Self {
        let slot = show.map { digest($0.title, String($0.start.timeIntervalSince1970)) }
        return Self(kind: .station, profile: profile, item: digest(profile.uuidString, channel.id), programme: slot)
    }

    public static func read(_ data: Data, profile: UUID) -> [Self] {
        let rows = try? PropertyListDecoder().decode([Self].self, from: data)
        return rows?.filter { $0.profile == profile } ?? []
    }

    public func updating(_ data: Data, saved: Bool) throws -> Data {
        var rows = Self.read(data, profile: profile).filter { $0 != self }
        if saved { rows.insert(self, at: 0) }
        return rows.isEmpty ? Data() : try PropertyListEncoder().encode(rows)
    }

    public enum Match: Sendable {
        case video(Film), book(Audiobook), station(Channel, Programme?)
    }

    /// The caller supplies only the active, authorised library. No follow-up
    /// network calls or title matching are needed to open the saved list.
    public static func resolve(_ rows: [Self], profile: UUID, films: [Film], books: [Audiobook],
                               bookLibrary: UUID?, channels: [Channel]) -> [Self: Match] {
        let wanted = Set(rows.filter { $0.profile == profile })
        var matches: [Self: Match] = [:]
        if wanted.contains(where: { $0.kind == .video }) {
            for film in films {
                let key = video(film, profile: profile)
                if wanted.contains(key) { matches[key] = .video(film) }
            }
        }
        if let bookLibrary, wanted.contains(where: { $0.kind == .book }) {
            for recording in books where !recording.needsFileCheck {
                let key = book(recording, library: bookLibrary, profile: profile)
                if wanted.contains(key) { matches[key] = .book(recording) }
            }
        }
        let stations = Set(wanted.filter { $0.kind == .station }.map(\.item))
        if !stations.isEmpty {
            for channel in channels {
                let key = station(channel, profile: profile)
                guard stations.contains(key.item) else { continue }
                if wanted.contains(key) { matches[key] = .station(channel, nil) }
                for show in channel.programmes {
                    let slot = station(channel, show: show, profile: profile)
                    if wanted.contains(slot) { matches[slot] = .station(channel, show) }
                }
            }
        }
        return matches
    }
}
