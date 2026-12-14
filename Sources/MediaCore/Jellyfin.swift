import Foundation

public struct Track: Codable, Hashable, Identifiable, Sendable {
    public let Index: Int
    public let `Type`: String
    public let Language: String?
    public let DisplayTitle: String?
    public let IsOriginal: Bool?
    public let IsForced: Bool?
    public let IsDefault: Bool?
    public let IsHearingImpaired: Bool?
    public let IsTextSubtitleStream: Bool?
    public internal(set) var Codec: String?
    public internal(set) var IsCommentary: Bool?
    public internal(set) var IsVisualImpaired: Bool?
    public internal(set) var Title: String?
    public internal(set) var PixelFormat: String?
    public internal(set) var IsExternal: Bool?
    public internal(set) var Width: Int?
    public internal(set) var Height: Int?
    public internal(set) var Channels: Int?
    public internal(set) var Profile: String?
    public internal(set) var VideoRangeType: String?
    public internal(set) var BitDepth: Int?
    public internal(set) var AverageFrameRate: Double?
    public var canCopyAudio: Bool { ["aac", "ac3", "eac3"].contains(Codec?.lowercased() ?? "") }
    public var id: Int { Index }
    public var label: String { DisplayTitle ?? Language ?? "Track \(Index)" }
}

public struct Ticket: Sendable {
    public var playbackAnchor: Data? { HTTP.playbackAnchor(for: url) }
    public let item: Film
    public let url: URL
    public let session: String
    public let mediaSource: String
    public let route: PlaybackReport.Route
    public var direct: Bool { route == .direct }
    public let audio: [Track]
    public let captions: [Track]
    public internal(set) var audioIndex: Int?
    public internal(set) var captionIndex: Int
    public internal(set) var missingPreference = false

    public internal(set) var versions: [PlaybackVersion] = []
    public internal(set) var directAudioCodecs: Set<String> = []
    public internal(set) var engine: PlaybackEngine = .avPlayer
    public internal(set) var supportsMPV = false
    public var version: PlaybackVersion? { versions.first { $0.id == mediaSource } }
    public var canRepackage: Bool {
        guard let video = version?.video, NativeFormats.device.supportsProfile(video),
            ["h264", "hevc"].contains(video.Codec?.lowercased() ?? "") else { return false }
        return audioIndex == nil || audio.contains { $0.id == audioIndex && $0.canCopyAudio }
    }
    public var hasItemTimeline: Bool {
        if mediaSource == item.itemID { return true }
        guard let primary = versions.first(where: { $0.id == item.itemID }), let version else {
            return versions.count == 1
        }
        return version.sameTimeline(as: primary)
    }

    public func playsOriginalAudio(_ track: Track) -> Bool {
        let codec = track.Codec?.lowercased() ?? ""
        return track.canCopyAudio || (direct && directAudioCodecs.contains(codec))
            || (supportsMPV && MPVFormats.audio.contains(codec))
    }

    public func usingMPV() throws -> Ticket {
        guard direct, supportsMPV else { throw PlaybackIssue.unsupported }
        var result = self
        result.engine = .mpv
        result.directAudioCodecs = MPVFormats.audio
        for i in versions.indices where versions[i].id == mediaSource { result.versions[i].engine = .mpv }
        return result
    }

    public func withVersions(_ versions: [PlaybackVersion]) -> Ticket {
        var updated = self
        updated.versions = versions.map { $0.id == mediaSource ? version ?? $0 : $0 }
        return updated
    }

    public func selecting(audio: Int?, captions: Int) -> Ticket {
        var next = self
        next.audioIndex = audio
        next.captionIndex = captions
        return next
    }
    public var selection: TrackPreference {
        TrackPreference(audio: audio.first { $0.id == audioIndex }, subtitle: captions.first { $0.id == captionIndex })
    }
    public var method: String { direct ? "DirectPlay" : (route == .remux ? "DirectStream" : "Transcode") }
}

public struct Jellyfin: Sendable, ProgressServer {
    public let account: Account
    private let metadataLanguage: String?
    public init(_ account: Account, metadataLanguage: String? = nil) {
        self.account = account
        self.metadataLanguage = metadataLanguage.flatMap(MediaLanguage.validTag)
    }
    private var authorization: String {
        let base =
            "MediaBrowser Client=\"Kater\", Device=\"Apple\", DeviceId=\"\(account.id.uuidString)\", Version=\"0.1.0\""
        return account.userID.isEmpty ? base : base + ", Token=\"\(account.secret)\""
    }

    func request(_ path: String, _ query: [String: String] = [:], post: Data? = nil, delete: Bool = false) async throws
        -> Data
    {
        let base = account.address.appending(path: path)
        let url = query.isEmpty ? base : try HTTP.query(base, query)
        let language = (post == nil && !delete) ? metadataLanguage : nil
        return try await HTTP.data(url, authorization: authorization, post: post, delete: delete, language: language)
    }

    public func login() async throws -> Account {
        let body = try JSONEncoder().encode(["Username": account.username, "Pw": account.secret])
        let data = try await request("Users/AuthenticateByName", post: body)
        return try authenticatedAccount(data)
    }

    func authenticatedAccount(_ data: Data) throws -> Account {
        struct Auth: Decodable {
            struct UserInfo: Decodable {
                let Id: String
                let Name: String?
            }
            let User: UserInfo
            let AccessToken: String
        }
        guard let result = try? JSONDecoder().decode(Auth.self, from: data) else { throw PlaybackIssue.invalidData }
        let username = result.User.Name ?? account.username
        guard !result.User.Id.isEmpty, !username.isEmpty, !result.AccessToken.isEmpty,
            result.AccessToken.allSatisfy({ $0.isLetter || $0.isNumber || "-_.".contains($0) })
        else { throw PlaybackIssue.rejected }
        return try Account(
            source: .jellyfin, address: account.address.absoluteString, username: username,
            secret: result.AccessToken, userID: result.User.Id, id: account.id)
    }

    public func logout() async throws {
        _ = try await request("Sessions/Logout", post: Data("{}".utf8))
    }

    private struct ResultPage: Decodable {
        let Items: [Item]
        let TotalRecordCount: Int?
    }

    private struct Item: Decodable {
        struct Progress: Decodable {
            let PlaybackPositionTicks: Int64?
            let Played: Bool?
            let LastPlayedDate: String?
        }
        let Id: String
        let Name, OriginalTitle, SeriesName, Overview, SeriesId, SeriesPrimaryImageTag, `Type`: String?
        let ImageTags: [String: String]?
        let DateCreated, ParentBackdropItemId: String?
        let BackdropImageTags, ParentBackdropImageTags: [String]?
        let IndexNumber, ParentIndexNumber, ProductionYear: Int?
        let RunTimeTicks: Int64?
        let UserData: Progress?

        func film(_ account: Account) -> Film {
            let title = MediaLanguage.first(Name, OriginalTitle)
            let episodic = self.Type == "Episode" || SeriesId != nil || SeriesName != nil
            let episode = episodic ? IndexNumber.map { "S\(ParentIndexNumber ?? 1) E\($0)" } ?? "Episode" : nil
            let image = SeriesPrimaryImageTag != nil ? SeriesId : (ImageTags?["Primary"] != nil ? Id : nil)
            return Film(
                id: account.id.uuidString + "/" + Id, itemID: Id, title: title ?? "Untitled",
                series: SeriesName, seriesID: SeriesId, episode: episode, overview: Overview ?? "",
                position: Double(UserData?.PlaybackPositionTicks ?? 0) / 10_000_000,
                duration: Double(RunTimeTicks ?? 0) / 10_000_000, imageID: image, year: ProductionYear,
                seasonNumber: episodic ? ParentIndexNumber : nil, episodeNumber: episodic ? IndexNumber : nil,
                stillID: episodic && ImageTags?["Primary"] != nil ? Id : nil, played: UserData?.Played,
                added: DateCreated, lastPlayed: UserData?.LastPlayedDate,
                backdropID: ParentBackdropItemId ?? (BackdropImageTags?.isEmpty == false ? Id : nil),
                imageTag: SeriesPrimaryImageTag ?? ImageTags?["Primary"],
                stillTag: episodic ? ImageTags?["Primary"] : nil,
                backdropTag: ParentBackdropItemId != nil ? ParentBackdropImageTags?.first : BackdropImageTags?.first,
                originalTitle: MediaLanguage.first(OriginalTitle))
        }
    }

    public func library() async throws -> Shelf {
        var shelf = Shelf()
        async let metadata = try? titleMetadata()
        async let folders = try? collections()
        async let sets = try? boxSets()
        let fields = "OriginalTitle,Overview,DateCreated"
        var index = 0
        repeat {
            try Task.checkCancellation()
            let data = try await request(
                "Items",
                [
                    "userId": account.userID, "recursive": "true", "includeItemTypes": "Movie,Episode",
                    "sortBy": "SortName", "sortOrder": "Ascending", "fields": fields, "enableUserData": "true",
                    "startIndex": String(index), "limit": "400",
                ])
            let page = try JSONDecoder().decode(ResultPage.self, from: data)
            shelf.films += page.Items.map { $0.film(account) }
            index += page.Items.count
            if page.Items.isEmpty || index >= (page.TotalRecordCount ?? index) { break }
        } while true
        try await refreshResume(&shelf)
        shelf.metadata = await metadata
        shelf.folders = await folders
        shelf.boxSets = await sets
        return shelf
    }

    public func refreshResume(_ shelf: inout Shelf, stopped: String? = nil) async throws {
        let data = try await request(
            "UserItems/Resume",
            [
                "userId": account.userID, "mediaTypes": "Video",
                "fields": "OriginalTitle,Overview,DateCreated", "limit": "50",
            ])
        let page = try JSONDecoder().decode(ResultPage.self, from: data)
        let updates = page.Items.map { $0.film(account) }
        let ids = Set(updates.map(\.id))
        if updates.count < 50 {
            let removed = Set(shelf.resumeIDs).subtracting(ids)
            for index in shelf.films.indices where removed.contains(shelf.films[index].id) {
                shelf.films[index].position = 0
            }
        }
        // Completed episodes disappear from Resume. Consult their actual watched
        // flag before deciding which episode to suggest next.
        if let stopped, let index = shelf.films.firstIndex(where: { $0.itemID == stopped }),
            !ids.contains(shelf.films[index].id), let state = try? await watchState(stopped)
        {
            shelf.films[index].played = state.Played
            shelf.films[index].position = state.seconds
        }
        shelf.resumeIDs = updates.map(\.id)
        shelf.films = updates + shelf.films.filter { !ids.contains($0.id) }
    }

    public struct Collection: Identifiable, Sendable, Codable {
        public let id: String
        public let name: String
        private let kind: String?
        enum CodingKeys: String, CodingKey {
            case id = "Id"
            case name = "Name"
            case kind = "CollectionType"
        }
        fileprivate var videos: Bool {
            ["", "mixed", "movies", "tvshows", "homevideos"].contains(kind?.lowercased() ?? "")
        }
    }

    /// Fetch folder membership only when a viewer chooses a particular server library.
    public func collections() async throws -> [Collection] {
        struct Views: Decodable { let Items: [Collection] }
        let data = try await request("UserViews", ["userId": account.userID])
        return try JSONDecoder().decode(Views.self, from: data).Items.filter(\.videos)
    }

    public func members(of collection: Collection) async throws -> Set<String> {
        struct Member: Decodable { let Id: String }
        struct Page: Decodable {
            let Items: [Member]
            let TotalRecordCount: Int?
        }
        var ids = Set<String>()
        var offset = 0
        repeat {
            try Task.checkCancellation()
            let data = try await request(
                "Items",
                [
                    "userId": account.userID, "parentId": collection.id, "recursive": "true",
                    "includeItemTypes": "Movie,Episode,Series", "enableImages": "false", "enableUserData": "false",
                    "startIndex": String(offset), "limit": "400",
                ])
            let page = try JSONDecoder().decode(Page.self, from: data)
            let previous = ids.count
            ids.formUnion(page.Items.map(\.Id))
            offset += page.Items.count
            if page.Items.isEmpty || offset >= (page.TotalRecordCount ?? offset) { break }
            guard ids.count > previous else { throw PlaybackIssue.invalidData }
        } while true
        return ids
    }

    public func image(_ id: String, backdrop: Bool = false, width: Int = 640, logo: Bool = false) async throws -> Data {
        if logo { return try await request("Items/\(id)/Images/Logo", ["maxWidth": String(width), "format": "Png"]) }
        let path = backdrop ? "Backdrop/0" : "Primary"
        return try await request("Items/\(id)/Images/\(path)", ["maxWidth": String(width), "quality": "85"])
    }

    func previewImage(_ path: String, query: [String: String]) async throws -> Data {
        let url = try HTTP.query(account.address.appending(path: path), query)
        return try await HTTP.image(url, authorization: authorization, limit: 8 * 1024 * 1024)
    }

    public func setFavourite(_ id: String, saved: Bool) async throws {
        let url = try HTTP.query(account.address.appending(path: "UserFavoriteItems/\(id)"), ["userId": account.userID])
        _ = try await HTTP.data(url, authorization: authorization, post: saved ? Data("{}".utf8) : nil, delete: !saved)
    }

    public func subtitles(_ ticket: Ticket) async throws -> Captions {
        let path = "Videos/\(ticket.item.itemID)/\(ticket.mediaSource)/Subtitles/\(ticket.captionIndex)/Stream.vtt"
        let data = try await request(path, ["copyTimestamps": "true"])
        let captions = Captions(vtt: String(decoding: data, as: UTF8.self))
        guard !captions.isEmpty else { throw PlaybackIssue.invalidData }
        return captions
    }

    public enum Event: String, Sendable {
        case play = ""
        case progress = "/Progress"
        case stop = "/Stopped"
    }
    public func report(_ event: Event, ticket: Ticket, seconds: Double, paused: Bool) async throws {
        let record = try ProgressRecord(ticket: ticket, seconds: seconds, baseline: nil)
        try await send(event, record: record, paused: paused)
    }

    func watchState(_ item: String) async throws -> WatchState {
        let data = try await request("UserItems/\(item)/UserData", ["userId": account.userID])
        return try JSONDecoder().decode(WatchState.self, from: data)
    }

    func send(_ event: Event, record: ProgressRecord, paused: Bool) async throws {
        var values: [String: Any] = [
            "ItemId": record.item, "MediaSourceId": record.mediaSource,
            "PlaySessionId": record.session, "PositionTicks": record.ticks,
            "IsPaused": paused, "CanSeek": true, "PlayMethod": record.method,
            "SubtitleStreamIndex": record.captions,
        ]
        if let audio = record.audio { values["AudioStreamIndex"] = audio }
        let body = try JSONSerialization.data(withJSONObject: values)
        _ = try await request("Sessions/Playing" + event.rawValue, post: body)
    }
}
