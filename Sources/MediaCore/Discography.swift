// SPDX-License-Identifier: MPL-2.0
#if !KATER_IOS15 && (KATER_TEST || DEBUG)
import Foundation

extension DroppedNeedle {
    public struct Discography: Sendable {
        public let albums, singles: [MusicCatalogue.Hit]
        public let nextOffset: Int?
        public let incomplete: Bool
    }

    private struct Releases: Decodable {
        struct Item: Decodable {
            let id: String
            let title, type: String?
            let year: Int?
            let inLibrary, requested: Bool
            let place: MusicCatalogue.Place
        }

        let albums, singles, eps: [Item]
        let offset, limit, returnedCount: Int
        let nextOffset: Int?
        let hasMore, warming: Bool
        let serviceStatus: [String: String]?
    }

    /// The release-group identity is the only link from a discography to
    /// an album. The artist name is displayed, never used as a search term.
    public func releases(by artist: MusicCatalogue.Hit, offset: Int = 0) async throws -> Discography {
        guard artist.kind == .artist, let id = artist.identity, seen.contains(artist),
              (0...Int(Int32.max)).contains(offset) else { throw Failure.invalid }
        let data = try await read(.releases(id), query: ["offset": String(offset), "limit": "48"])
        let page = try Self.decode(Releases.self, data)
        guard page.offset == offset, (1...48).contains(page.limit),
              page.returnedCount == page.albums.count + page.singles.count + page.eps.count,
              page.returnedCount <= page.limit, page.hasMore == (page.nextOffset != nil),
              page.nextOffset.map({ $0 > offset && $0 <= offset + page.limit && page.returnedCount > 0 }) ?? true
        else { throw Failure.invalid }
        var displayed = Set<UUID>()
        var incomplete = page.warming || page.serviceStatus?.isEmpty == false
        func release(_ item: Releases.Item) -> MusicCatalogue.Hit? {
            guard let mbid = UUID(uuidString: item.id),
                  let title = item.title?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !title.isEmpty else { incomplete = true; return nil }
            guard displayed.insert(mbid).inserted else { return nil }
            return MusicCatalogue.Hit(kind: .album, title: title, artist: artist.title, disambiguation: nil,
                                      year: item.year, inLibrary: item.inLibrary, place: item.place,
                                      musicbrainzId: item.id, remoteTrack: nil, typeInfo: item.type,
                                      requested: item.requested, artMissing: nil)
        }
        let albums = page.albums.compactMap(release)
        let singles = (page.eps + page.singles).compactMap(release)
        try Task.checkCancellation()
        remember([artist] + albums + singles)
        return Discography(albums: albums, singles: singles, nextOffset: page.nextOffset, incomplete: incomplete)
    }

    public struct AlbumSong: Sendable {
        public let disc, position: Int
        public let hit: MusicCatalogue.Hit
    }

    private struct Tracklist: Decodable {
        struct Song: Decodable {
            let title: String
            let position, discNumber: Int
            let recordingId: String?
            let length: Int?
        }
        let tracks: [Song]
        let selectedReleaseMbid: String?
        let totalTracks: Int
    }

    /// A tracklist establishes the edition and recording. Availability
    /// requires separate confirmation from the catalogue.
    /// Never reuse an album's membership or a release-track ID for a song.
    public func tracks(on album: MusicCatalogue.Hit) async throws -> [AlbumSong] {
        guard album.kind == .album, let group = album.identity, seen.contains(album) else { throw Failure.invalid }
        let data = try await read(.tracks(group))
        let list = try Self.decode(Tracklist.self, data)
        guard list.tracks.count <= 2000, list.totalTracks >= list.tracks.count else { throw Failure.invalid }
        let edition = list.selectedReleaseMbid.flatMap(UUID.init(uuidString:))
        return list.tracks.compactMap { row in
            guard !row.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            let info = edition.map {
                MusicCatalogue.RemoteTrack(releaseGroupMbid: group.uuidString, releaseMbid: $0.uuidString,
                                           albumTitle: album.title, artistMbid: nil,
                                           durationSeconds: row.length.flatMap { $0 > 0 ? $0 / 1000 : nil })
            }
            let hit = MusicCatalogue.Hit(kind: .track, title: row.title, artist: album.artist,
                                         disambiguation: nil, year: album.year, inLibrary: false, place: .unknown,
                                         musicbrainzId: row.recordingId, remoteTrack: info, typeInfo: nil,
                                         requested: nil, artMissing: nil)
            return AlbumSong(disc: row.discNumber, position: row.position, hit: hit)
        }
    }
}
#endif
