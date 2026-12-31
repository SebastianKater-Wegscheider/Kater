// SPDX-License-Identifier: MPL-2.0
#if !KATER_IOS15 && (KATER_TEST || DEBUG)
import Foundation

extension DroppedNeedle {
    public struct RequestID: Codable, Hashable, Sendable {
        public enum Kind: String, Codable, Sendable { case track, album }
        public let kind: Kind
        public let mbid: UUID

        public init?(_ hit: MusicCatalogue.Hit) {
            guard let id = hit.identity else { return nil }
            switch hit.kind {
            case .artist: return nil
            case .track: kind = .track
            case .album: kind = .album
            }
            mbid = id
        }

        fileprivate init(_ kind: Kind, _ id: UUID) {
            self.kind = kind
            mbid = id
        }

        public var subject: MediaRequest.Subject {
            kind == .track ? .recording(id: mbid.uuidString) : .album(edition: mbid.uuidString)
        }
    }

    public enum Status: String, Codable, Sendable {
        case pending, queued, downloading, cancelling, cancelled, failed, imported, incomplete, rejected
        case awaitingApproval = "awaiting_approval"
        // Local states. A service response may never supply these.
        case checking, uncertain, limited, indexed, denied

        public var decision: MediaRequest.Decision {
            switch self {
            case .pending, .awaitingApproval: .pending
            case .queued, .downloading, .cancelling: .approved
            case .imported, .indexed: .complete
            case .rejected, .denied: .denied
            case .cancelled, .failed, .incomplete: .failed
            case .limited: .limited
            case .checking, .uncertain: .unavailable
            }
        }

        fileprivate var remote: Bool {
            ![.checking, .uncertain, .limited, .indexed, .denied].contains(self)
        }
    }

    /// The caller can persist a small private journal. It never contains an
    /// upstream URL, a token, the name of a requester or a server error.
    public struct Activity: Codable, Sendable, Identifiable, Hashable {
        public let id: RequestID
        public let title, artist: String
        public let version: String?
        public let year: Int?
        /// Unix milliseconds for sorting remote rows with the private journal.
        public let requestedAt: Int64
        public var status: Status

        public var hit: MusicCatalogue.Hit {
            MusicCatalogue.Hit(kind: id.kind == .track ? .track : .album, title: title, artist: artist,
                               disambiguation: version, year: year, inLibrary: false, place: .waiting,
                               musicbrainzId: id.mbid.uuidString, remoteTrack: nil,
                               typeInfo: nil, requested: true, artMissing: nil)
        }
    }

    public struct Confirmation: Identifiable, Sendable {
        public let id: UUID
        public let hit: MusicCatalogue.Hit
        public let activity: Activity
        fileprivate let deadline: Date
    }

    private struct Row: Decodable {
        let requestKind: RequestID.Kind
        let musicbrainzId, artistName, albumTitle: String
        let trackTitle: String?
        let status: Status
        let requestedAt: Int64
        let year: Int?

        var activity: Activity? {
            // The 3.5 API timestamps its rows in whole seconds.
            let (milliseconds, overflow) = requestedAt.multipliedReportingOverflow(by: 1000)
            guard !overflow, requestedAt >= 0, let id = UUID(uuidString: musicbrainzId), status.remote,
                  let title = requestKind == .track ? trackTitle : albumTitle, !title.isEmpty else { return nil }
            return Activity(id: RequestID(requestKind, id), title: title, artist: artistName,
                            version: requestKind == .track ? albumTitle : nil, year: year,
                            requestedAt: milliseconds, status: status)
        }
    }

    private struct Page: Decodable {
        let items: [Row]
    }

    /// Both routes include requests joined by the caller. Never select by
    /// the first requester's display name and never fetch an admin overview.
    public func myRequests(historyPage: Int = 1) async throws -> [Activity] {
        guard (1...10_000).contains(historyPage) else { throw Failure.invalid }
        let current = try session()
        let me = try Self.decode(Profile.self, await read(.me))
        guard current.credential.userID == me.id else { throw Failure.wrongAccount }
        var query = ["page": String(historyPage), "page_size": "100"]
        if me.role == .admin { query["requester"] = "mine" }
        var live: [Row] = []
        if historyPage == 1 {
            let active = try await read(.active, query: ["mine_only": "true"])
            live = try Self.decode(Page.self, active).items
        }
        let history = try Self.decode(Page.self, await read(.history, query: query))
        let rows = live + history.items.sorted { $0.requestedAt > $1.requestedAt }
        var seen = Set<RequestID>()
        let activity = rows.compactMap(\.activity).filter { seen.insert($0.id).inserted }
        remember(activity.map(\.hit))
        return activity
    }

    /// A selection from another account, a partial album and an artist
    /// cannot grant write authority. Preparing or abandoning a sheet is local.
    public func prepare(_ hit: MusicCatalogue.Hit) throws -> Confirmation {
        _ = try session()
        guard seen.contains(hit), hit.requested != true, let id = RequestID(hit), id.subject == hit.candidate, !sent.contains(id),
              let artist = hit.artist, Self.label(artist), Self.label(hit.title)
        else { throw Failure.invalid }
        let row = Activity(id: id, title: hit.title, artist: artist,
                           version: hit.disambiguation ?? hit.remoteTrack?.albumTitle, year: hit.year,
                           requestedAt: Int64(Date().timeIntervalSince1970 * 1000), status: .uncertain)
        let result = Confirmation(id: UUID(), hit: hit, activity: row, deadline: Date().addingTimeInterval(180))
        confirmation = result
        return result
    }

    public func abandon(_ selection: Confirmation) {
        if selection.id == confirmation?.id { confirmation = nil }
    }

    private static func label(_ text: String) -> Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            text.utf8.count <= 1024 && text.rangeOfCharacter(from: .controlCharacters) == nil
    }

    private struct Song: Encodable {
        let recordingMbid, artistName, trackTitle: String
        let releaseGroupMbid, releaseMbid, albumTitle, artistMbid: String?
        let durationSeconds: Int?
    }

    private struct Album: Encodable {
        let musicbrainzId, artist, album: String
        let year: Int?
        let monitorArtist = false
        let autoDownloadArtist = false
    }

    private struct Answer: Decodable {
        let status: Status
        let musicbrainzId: String?
        let success: Bool?
    }

    private func body(_ selection: Confirmation) throws -> Data {
        func mbid(_ raw: String?) -> String? { raw.flatMap(UUID.init(uuidString:))?.uuidString.lowercased() }
        let item = selection.activity
        let key = item.id.mbid.uuidString.lowercased()
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        switch item.id.kind {
        case .track:
            let info = selection.hit.remoteTrack
            let song = Song(recordingMbid: key, artistName: item.artist, trackTitle: item.title,
                            releaseGroupMbid: mbid(info?.releaseGroupMbid), releaseMbid: mbid(info?.releaseMbid),
                            albumTitle: info?.albumTitle.flatMap { Self.label($0) ? $0 : nil },
                            artistMbid: mbid(info?.artistMbid), durationSeconds: info?.durationSeconds.flatMap { $0 > 0 ? $0 : nil })
            return try encoder.encode(song)
        case .album:
            return try encoder.encode(Album(musicbrainzId: key, artist: item.artist, album: item.title, year: item.year))
        }
    }

    /// Only call from the explicit confirmation action. Reserve the identity
    /// before suspension. Never repeat a POST on timeout or after a lost reply.
    public func submit(_ selection: Confirmation) async throws -> Activity {
        let current = try session()
        guard confirmation?.id == selection.id, selection.deadline > Date() else { throw Failure.invalid }
        confirmation = nil
        var item = selection.activity
        let data = try body(selection)
        guard sent.insert(item.id).inserted else { throw Failure.invalid }
        let route: CatalogueTransport.Route = item.id.kind == .track ? .askTrack : .askAlbum
        do {
            let reply = try await transport.receive(route, bearer: current.credential.token, json: data)
            switch reply.response.statusCode {
            case 202:
                guard let answer = try? Self.decode(Answer.self, reply.data), answer.status.remote,
                      answer.success != false else { return item }
                if item.id.kind == .album {
                    guard answer.success == true,
                          answer.musicbrainzId.flatMap(UUID.init(uuidString:)) == item.id.mbid else { return item }
                }
                item.status = answer.status
            case 401: throw Failure.reconnect
            case 400, 403, 404, 422: item.status = .denied
            case 409: item.status = .checking
            case 429: item.status = .limited
            default: break
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch Failure.reconnect {
            throw Failure.reconnect
        } catch {
            // The server might already have accepted the selection.
            item.status = .uncertain
        }
        return item
    }
}
#endif
