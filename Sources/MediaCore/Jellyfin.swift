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
    public internal(set) var DvProfile: Int?
    public internal(set) var DvBlSignalCompatibilityId: Int?
    public internal(set) var BitDepth: Int?
    public internal(set) var AverageFrameRate: Double?
    public var canCopyAudio: Bool { ["aac", "ac3", "eac3"].contains(Codec?.lowercased() ?? "") }
    public var id: Int { Index }
    public var label: String { DisplayTitle ?? Language ?? "Track \(Index)" }
}

/// Accept only binary subtitle containers. In particular, never pass an
/// error document, playlist, server file path or credential to the decoder.
public struct BitmapSubtitle: Sendable {
    public let data: Data
    public let fileExtension: String

    init(_ data: Data) throws {
        if data.count > 16, data.starts(with: [0x1a, 0x45, 0xdf, 0xa3]) { fileExtension = "mks" }
        else if data.starts(with: [0x50, 0x47]), data.count >= 13 { fileExtension = "sup" }
        else { throw PlaybackIssue.invalidData }
        self.data = data
    }
}

public struct Ticket: Sendable {
    public internal(set) var renderedCaption = false
    public var playbackAnchor: Data? { HTTP.playbackAnchor(for: url) }
    public let item: Film
    public internal(set) var url: URL
    var lease: FileAccess?
    public internal(set) var serverScenes: Scenes?
    public internal(set) var serverMarkers: [MediaSegment]?
    var matchesTimeline: Bool?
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
        guard lease == nil, let video = version?.video, NativeFormats.device.supportsProfile(video),
            ["h264", "hevc"].contains(video.Codec?.lowercased() ?? "") else { return false }
        return audioIndex == nil || audio.contains { $0.id == audioIndex && $0.canCopyAudio }
    }
    public var hasItemTimeline: Bool {
        if let matchesTimeline { return matchesTimeline }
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
    public var rememberedAudio: SavedAudioTrack?
    private let metadataLanguage: String?
    public init(_ account: Account, metadataLanguage: String? = nil) {
        self.account = account
        self.metadataLanguage = metadataLanguage.flatMap(MediaLanguage.validTag)
    }
    private var embyToken: String? {
        account.source == .emby && !account.userID.isEmpty ? account.secret : nil
    }
    var authorization: String {
        let base =
            "MediaBrowser Client=\"Kater\", Device=\"Apple\", DeviceId=\"\(account.id.uuidString)\", Version=\"0.1.0\""
        if account.source == .emby {
            let user = account.userID.isEmpty ? "" : "UserId=\"\(account.userID)\", "
            return "Emby " + user + base.dropFirst("MediaBrowser ".count)
        }
        return account.userID.isEmpty ? base : base + ", Token=\"\(account.secret)\""
    }

    func request(_ path: String, _ query: [String: String] = [:], post: Data? = nil, delete: Bool = false,
        limit: Int = HTTP.pageLimit) async throws
        -> Data
    {
        guard account.source == .jellyfin || account.source == .emby else { throw PlaybackIssue.unsupported }
        let resource = account.source == .emby ? try Emby.resource(path, userID: account.userID) : path
        let base = account.address.appending(path: resource)
        let url = query.isEmpty ? base : try HTTP.query(base, query)
        let language = (post == nil && !delete) ? metadataLanguage : nil
        return try await HTTP.data(url, authorization: authorization, post: post, delete: delete,
            language: language, embyToken: embyToken, limit: limit)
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
        guard account.source == .jellyfin || account.source == .emby, account.source != .emby || Emby.validID(result.User.Id),
            !result.User.Id.isEmpty, !username.isEmpty, !result.AccessToken.isEmpty,
            result.AccessToken.allSatisfy({ $0.isLetter || $0.isNumber || "-_.".contains($0) })
        else { throw PlaybackIssue.rejected }
        return try Account(
            source: account.source, address: account.address.absoluteString, username: username,
            secret: result.AccessToken, userID: result.User.Id, id: account.scope.connectionID,
            profileID: account.profileID, name: account.name)
    }

    public func logout() async throws {
        guard account.source != .plex else { return }
        _ = try await request("Sessions/Logout", post: Data("{}".utf8))
    }

    private struct ResultPage: Decodable {
        let Items: [Item]
        let TotalRecordCount: Int?
    }

    struct Item: Decodable {
        struct Progress: Decodable {
            let PlaybackPositionTicks: Int64?
            let Played: Bool?
            let LastPlayedDate: String?
        }
        let Id: String
        let ExtraType: String?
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
                id: account.mediaID(Id), itemID: Id, title: title ?? "Untitled",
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

    public struct Extra: Identifiable, Sendable {
        public enum Kind: String, CaseIterable, Sendable {
            case trailers = "Trailers"
            case deleted = "Deleted Scenes"
            case behind = "Behind the Scenes"
            case other = "Extras"
        }
        public var id: String { film.id }
        public let film: Film
        public let kind: Kind
    }

    func extraItems(_ features: [Item], trailers: [Item], parent: Film) -> [Extra] {
        var seen = Set([parent.itemID, parent.titleItemID])
        return (trailers + features).enumerated().compactMap { offset, item in
            guard !item.Id.isEmpty, item.Id.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0)
                || (97...122).contains($0) || $0 == 45 || $0 == 95 }),
                seen.insert(item.Id).inserted, !["Audio", "MusicAlbum", "Series", "Season", "Episode"].contains(item.Type ?? "")
            else { return nil }
            let kind: Extra.Kind
            switch offset < trailers.count ? "Trailer" : item.ExtraType ?? item.Type {
            case "Trailer": kind = .trailers
            case "DeletedScene": kind = .deleted
            case "BehindTheScenes": kind = .behind
            default: kind = .other
            }
            // Never reuse a series identity, episode number or resume point
            // from the feature, even if the server copied its metadata.
            let video = item.film(account)
            let film = Film(id: video.id, itemID: video.itemID, title: video.title, series: nil, seriesID: nil,
                episode: nil, overview: video.overview, position: video.position, duration: video.duration,
                imageID: video.imageID, year: video.year)
            return Extra(film: film, kind: kind)
        }
    }

    public func extras(for film: Film) async throws -> [Extra] {
        guard account.owns(film.id) else { throw PlaybackIssue.missing }
        let base = "Items/\(film.titleItemID)/"
        let query = ["userId": account.userID]
        let trailerData = try await request(base + "LocalTrailers", query)
        try Task.checkCancellation()
        let featureData = try await request(base + "SpecialFeatures", query)
        return try extraItems(JSONDecoder().decode([Item].self, from: featureData),
            trailers: JSONDecoder().decode([Item].self, from: trailerData), parent: film)
    }

    public func library() async throws -> Shelf {
        var shelf = Shelf()
        shelf.metadataLanguage = metadataLanguage
        async let metadata = try? titleMetadata()
        async let folders = try? collections()
        async let sets = try? boxSets()
        let fields = "OriginalTitle,Overview,DateCreated"
        var index = 0
        var expected: Int?
        var received = Set<String>()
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
            try Task.checkCancellation()
            if let count = page.TotalRecordCount {
                guard count >= 0, expected == nil || expected == count else { throw PlaybackIssue.invalidData }
                expected = count
            }
            for item in page.Items {
                guard !item.Id.isEmpty, account.source != .emby || Emby.validID(item.Id), received.insert(item.Id).inserted else { throw PlaybackIssue.invalidData }
                shelf.films.append(item.film(account))
            }
            index += page.Items.count
            if let expected {
                guard index <= expected, !page.Items.isEmpty || index == expected else { throw PlaybackIssue.invalidData }
                if index == expected { break }
            } else if page.Items.count < 400 { break }
        } while true
        try await refreshResume(&shelf)
        shelf.metadata = await metadata
        // The metadata page also describes the movie itself. For episodes
        // that page describes the series, so it cannot supply their dates.
        if let titles = shelf.metadata {
            for i in shelf.films.indices where shelf.films[i].added == nil && !shelf.films[i].isEpisode {
                shelf.films[i].added = titles[shelf.films[i].itemID]?.added
            }
        }
        shelf.folders = await folders
        shelf.boxSets = await sets
        return shelf
    }

    @discardableResult
    public func refreshResume(_ shelf: inout Shelf, stopped: String? = nil) async throws -> Bool {
        let data = try await request(
            "UserItems/Resume",
            [
                "userId": account.userID, "mediaTypes": "Video",
                "fields": "OriginalTitle,Overview,DateCreated", "limit": "50",
            ])
        let page = try JSONDecoder().decode(ResultPage.self, from: data)
        if account.source == .emby && page.Items.contains(where: { !Emby.validID($0.Id) }) {
            throw PlaybackIssue.invalidData
        }
        var updates = page.Items.filter { $0.ExtraType == nil && $0.Type != "Trailer" }.map { $0.film(account) }
        // A partial Resume response must not erase the import date from Items.
        let missing = Set(updates.lazy.filter { $0.added == nil }.map(\.id))
        if !missing.isEmpty {
            var dates = [String: String]()
            for film in shelf.films where missing.contains(film.id) { dates[film.id] = film.added }
            for i in updates.indices where updates[i].added == nil { updates[i].added = dates[updates[i].id] }
        }
        let resume = updates.map(\.id)
        // A saved shelf already contains the last complete resume page up
        // front. Do not copy, sort and rewrite it if absolutely nothing moved.
        if stopped == nil, shelf.resumeIDs == resume, updates.elementsEqual(shelf.films.prefix(updates.count)) {
            return false
        }
        let ids = Set(resume)
        if page.Items.count < 50 {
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
        shelf.resumeIDs = resume
        shelf.films = updates + shelf.films.filter { !ids.contains($0.id) }
        return true
    }

    public typealias Collection = MediaCollection

    /// Fetch folder membership only when a viewer chooses a particular server library.
    public func collections() async throws -> [Collection] {
        struct Views: Decodable { let Items: [Collection] }
        let data = try await request("UserViews", ["userId": account.userID])
        return try JSONDecoder().decode(Views.self, from: data).Items.filter {
            ["", "mixed", "movies", "tvshows", "homevideos"].contains($0.kind?.lowercased() ?? "")
        }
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
                    "userId": account.userID, "parentId": collection.serverID, "recursive": "true",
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

    public func image(_ id: String, backdrop: Bool = false, width: Int = 640, logo: Bool = false,
        preload: Bool = false) async throws -> Data {
        let path = logo ? "Logo" : (backdrop ? "Backdrop/0" : "Primary")
        var query = logo ? ["format": "Png"] : ["quality": "85"]
        query["maxWidth"] = String(width)
        if preload {
            guard account.source == .jellyfin else { throw PlaybackIssue.unsupported }
            let url = try HTTP.query(account.address.appending(path: "Items/\(id)/Images/\(path)"), query)
            var request = URLRequest(url: url)
            request.setValue(authorization, forHTTPHeaderField: "Authorization")
            request.allowsCellularAccess = false
            request.allowsExpensiveNetworkAccess = false
            request.allowsConstrainedNetworkAccess = false
            request.networkServiceType = .background
            return try await HTTP.fetch(request, limit: HTTP.artworkLimit, image: true)
        }
        return try await request("Items/\(id)/Images/\(path)", query, limit: HTTP.artworkLimit)
    }

    func previewImage(_ path: String, query: [String: String]) async throws -> Data {
        guard account.source != .plex else { throw PlaybackIssue.unsupported }
        let url = try HTTP.query(account.address.appending(path: path), query)
        return try await HTTP.image(url, authorization: authorization, embyToken: embyToken, limit: HTTP.artworkLimit)
    }

    public func setFavourite(_ id: String, saved: Bool) async throws {
        _ = try await request("UserFavoriteItems/\(id)", ["userId": account.userID],
            post: saved ? Data("{}".utf8) : nil, delete: !saved)
    }

    public func bitmapSubtitle(_ ticket: Ticket) async throws -> BitmapSubtitle {
        guard account.source == .jellyfin, account.owns(ticket.item.id), ticket.engine == .mpv,
              let track = ticket.captions.first(where: { $0.id == ticket.captionIndex }),
              track.IsExternal == true, let format = track.bitmapFormat else { throw PlaybackIssue.unsupported }
        let path = "Videos/\(ticket.item.itemID)/\(ticket.mediaSource)/Subtitles/\(track.id)/Stream.\(format)"
        return try BitmapSubtitle(await request(path, ["copyTimestamps": "true"]))
    }

    public func subtitles(_ ticket: Ticket) async throws -> Captions {
        let path = "Videos/\(ticket.item.itemID)/\(ticket.mediaSource)/Subtitles/\(ticket.captionIndex)/Stream.vtt"
        let data = try await request(path, ["copyTimestamps": "true"])
        let captions = Captions(vtt: String(decoding: data, as: UTF8.self))
        guard !captions.isEmpty else { throw PlaybackIssue.invalidData }
        return captions
    }

    public typealias Event = ProgressEvent
    public func report(_ event: Event, ticket: Ticket, seconds: Double, paused: Bool) async throws {
        let record = try ProgressRecord(ticket: ticket, seconds: seconds, baseline: nil)
        try await send(event, record: record, paused: paused)
    }

    func watchState(_ item: String) async throws -> WatchState {
        if account.source == .emby {
            guard Emby.validID(item) else { throw PlaybackIssue.invalidData }
            let data = try await request("Users/\(account.userID)/Items/\(item)")
            let detail = try JSONDecoder().decode(Emby.UserItem.self, from: data)
            guard detail.Id == item else { throw PlaybackIssue.invalidData }
            return detail.UserData
        }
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
        let path = switch event { case .play: ""; case .progress: "/Progress"; case .stop: "/Stopped" }
        _ = try await request("Sessions/Playing" + path, post: body)
    }
}
