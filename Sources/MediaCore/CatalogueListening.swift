// SPDX-License-Identifier: MPL-2.0
#if !KATER_IOS15 && (KATER_TEST || DEBUG)
import Foundation

/// A queue for a deliberate play, never a request or proof of ownership.
/// DroppedNeedle decodes tr-<recording MBID> and checks the local library
/// before consulting the account's streaming sources. Never pass a release
/// id, remote URL or catalogue bearer token to a player.
public struct CatalogueListening: Sendable {
    public let tracks: [MusicTrack]
    public let index: Int

    public init?(_ hit: MusicCatalogue.Hit, via source: MusicConnection,
                 album: [DroppedNeedle.AlbumSong] = [], at position: Int? = nil) {
        guard source.service == .droppedNeedle, hit.kind == .track, let recording = hit.identity,
              !hit.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }

        func track(_ item: MusicCatalogue.Hit, disc: Int?, number: Int?) -> MusicTrack? {
            guard item.kind == .track, let id = item.identity, !item.title.isEmpty else { return nil }
            let key = MusicID(scope: source.scope, kind: .track, value: "tr-" + id.uuidString.lowercased())
            var song = MusicTrack(id: key, title: item.title, artist: item.artist,
                                  disc: disc, number: number, seconds: item.remoteTrack?.durationSeconds,
                                  musicBrainzID: id)
            song.catalogueOnly = true
            return song
        }

        if let position {
            guard album.indices.contains(position), album[position].hit.identity == recording,
                  album[position].hit.remoteTrack == hit.remoteTrack else { return nil }
            // Preserve occurrence order, including reprises of the same recording.
            // Never replace an unidentified selection with its neighbour.
            let songs = album.enumerated().compactMap { offset, row in
                track(row.hit, disc: row.disc, number: row.position).map { (offset, $0) }
            }
            guard let selected = songs.firstIndex(where: { $0.0 == position }) else { return nil }
            tracks = songs.map(\.1)
            index = selected
        } else {
            guard let song = track(hit, disc: nil, number: nil) else { return nil }
            tracks = [song]
            index = 0
        }
    }

    /// Keep ordinary library identifiers for tracks already available.
    /// No name-only match and no substitution from a different profile.
    public static func recording(_ hit: MusicCatalogue.Hit, in tracks: [MusicTrack],
                                 scope: LibraryScope) -> [MusicTrack] {
        guard hit.kind == .track, let recording = hit.identity else { return [] }
        return tracks.filter {
            $0.id.scope == scope && $0.id.kind == .track && $0.musicBrainzID == recording && $0.catalogueOnly != true
        }
    }

    /// Search returns release groups. Subsonic may return either the group
    /// or the actual release matched by DroppedNeedle's track list.
    public static func matches(_ album: MusicAlbum, group: MusicCatalogue.Hit,
                               songs: [DroppedNeedle.AlbumSong]) -> Bool {
        guard group.kind == .album, let groupID = group.identity, let id = album.releaseID else { return false }
        if id == groupID { return true }
        guard let info = songs.first?.hit.remoteTrack,
              UUID(uuidString: info.releaseGroupMbid) == groupID,
              UUID(uuidString: info.releaseMbid) == id else { return false }
        return songs.allSatisfy {
            $0.hit.remoteTrack?.releaseMbid == info.releaseMbid &&
            $0.hit.remoteTrack?.releaseGroupMbid == info.releaseGroupMbid
        }
    }
}

extension DroppedNeedle.Status {
    /// A time-limited, explicit wait may only lead to playback after the
    /// exact track is found in the library. Unknown POSTs never auto-start.
    public var allowsPlaybackWait: Bool {
        switch self {
        case .pending, .queued, .downloading, .awaitingApproval, .imported, .indexed: true
        case .limited, .rejected, .cancelled, .cancelling, .failed, .incomplete,
             .denied, .uncertain, .checking: false
        }
    }
}
#endif
