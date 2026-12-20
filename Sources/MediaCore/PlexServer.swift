import Foundation

/// A single Plex Media Server and Home identity. All keys are local rating
/// keys. Never follow links or metadata URLs supplied by a server.
public struct PlexServer: CatalogueProvider, ProgressServer {
    let account: Account
    private let send: PlexPairing.Send

    public init(_ account: Account) { self.init(account, send: PlexPairing.fetch) }
    init(_ account: Account, send: @escaping PlexPairing.Send) {
        self.account = account
        self.send = send
    }

    private static func valid(_ id: String) -> Bool {
        (1...20).contains(id.utf8.count) && id.utf8.allSatisfy { (48...57).contains($0) }
    }

    private func request(_ path: String, _ query: [String: String] = [:]) throws -> URLRequest {
        guard account.source == .plex, let link = account.plexLink, Self.valid(account.userID),
              account.address.scheme == "https" || account.address.host() == "127.0.0.1"
        else { throw PlaybackIssue.rejected }
        let base = account.address.appending(path: path)
        return try PlexPairing.request(query.isEmpty ? base : HTTP.query(base, query), device: link.device, token: account.secret)
    }

    private struct Reply: Decodable {
        struct Section: Decodable { let key, title, type: String }
        struct Hub: Decodable { let hubIdentifier: String?; let Metadata: [Item]? }
        struct Page: Decodable {
            let size, totalSize, offset: Int?
            let Directory: [Section]?
            let Hub: [Hub]?
            let Metadata: [Item]?
        }
        let MediaContainer: Page
    }

    private struct Item: Decodable {
        struct Tag: Decodable { let tag: String }
        struct Identifier: Decodable { let id: String }
        let ratingKey, type, title: String
        let grandparentRatingKey, grandparentTitle, originalTitle, summary, contentRating: String?
        let year, parentIndex, index, viewCount, addedAt, lastViewedAt: Int?
        let duration, viewOffset: Int64?
        let thumb, art, grandparentThumb: String?
        let rating, audienceRating: Double?
        let ratingImage, audienceRatingImage: String?
        let Genre, Role: [Tag]?
        let Guid: [Identifier]?
        let Media: [Version]?
        struct Offset: Decodable {
            let type, tag, title: String?
            let startTimeOffset, endTimeOffset: Int64?
        }
        let Chapter, Marker: [Offset]?

        private func date(_ epoch: Int?) -> String? {
            guard let epoch, (1...253402300799).contains(epoch) else { return nil }
            return Date(timeIntervalSince1970: Double(epoch)).ISO8601Format()
        }

        func watchState() throws -> WatchState {
            let ms = viewOffset ?? 0
            guard (0...1_000_000_000_000).contains(ms), (viewCount ?? 0) >= 0 else { throw PlaybackIssue.invalidData }
            return WatchState(PlaybackPositionTicks: ms * 10_000, LastPlayedDate: date(lastViewedAt),
                              PlayCount: viewCount ?? 0, Played: ms == 0 && (viewCount ?? 0) > 0)
        }

        func film(_ account: Account) throws -> Film {
            let show = type == "episode"
            if show {
                guard let id = grandparentRatingKey, PlexServer.valid(id), grandparentTitle != nil else { throw PlaybackIssue.invalidData }
            }
            let state = try watchState()
            var episode: String?
            if show, let season = parentIndex, let index { episode = "S\(season) E\(index)" }
            let image = show && grandparentThumb != nil ? grandparentRatingKey : (thumb == nil ? nil : ratingKey)
            return Film(id: account.mediaID(ratingKey), itemID: ratingKey, title: title,
                        series: show ? grandparentTitle : nil, seriesID: show ? grandparentRatingKey : nil,
                        episode: episode, overview: summary ?? "", position: state.seconds,
                        duration: Double(max(0, duration ?? 0)) / 1000, imageID: image, year: year,
                        seasonNumber: show ? parentIndex : nil, episodeNumber: show ? index : nil,
                        stillID: show && thumb != nil ? ratingKey : nil, played: state.Played,
                        added: date(addedAt), lastPlayed: state.LastPlayedDate, backdropID: art == nil ? nil : ratingKey,
                        imageTag: show ? grandparentThumb : thumb, stillTag: thumb, backdropTag: art, originalTitle: originalTitle)
        }

        var metadata: TitleMetadata {
            var ids = [String: String]()
            for guid in Guid ?? [] {
                let fields = guid.id.components(separatedBy: "://")
                guard fields.count == 2, ["imdb", "tvdb", "tmdb"].contains(fields[0]) else { continue }
                ids[fields[0]] = fields[1]
            }
            return TitleMetadata(genres: Genre?.map(\.tag) ?? [], people: Role?.map(\.tag) ?? [],
                                 rating: rating ?? audienceRating, year: year, logo: nil, added: date(addedAt),
                                 alias: nil, originalTitle: originalTitle, providerIDs: ids)
        }
    }

    private func page(_ path: String, _ query: [String: String] = [:]) async throws -> Reply.Page {
        let data = try await send(request(path, query))
        return try JSONDecoder().decode(Reply.self, from: data).MediaContainer
    }

    private func item(_ id: String, playback: Bool = false) async throws -> Item {
        guard Self.valid(id) else { throw PlaybackIssue.invalidData }
        let options = playback ? ["includeMarkers": "1", "includeChapters": "1"] : ["includeGuids": "1"]
        let result = try await page("library/metadata/\(id)", options)
        guard result.Metadata?.count == 1, let row = result.Metadata?.first, row.ratingKey == id else { throw PlaybackIssue.missing }
        return row
    }

    public func titleInfo(_ id: String) async throws -> TitleInfo {
        let row = try await item(id)
        var info = TitleInfo(overview: row.summary, genres: row.Genre?.map(\.tag), year: row.year, rating: row.contentRating,
                         score: row.rating ?? row.audienceRating, people: nil, backdrops: row.art == nil ? nil : [id])
        let primary = LibraryScore.plex(row.ratingImage, value: row.rating, audience: false)
        let audience = LibraryScore.plex(row.audienceRatingImage, value: row.audienceRating, audience: true)
        info.ratings = [primary ?? LibraryScore.library(row.rating), audience].compactMap { $0 }
        return info
    }

    public func library() async throws -> Shelf {
        let listing = try await page("library/sections")
        guard let sections = listing.Directory, sections.contains(where: { ["movie", "show"].contains($0.type) })
        else { throw PlaybackIssue.rejected }
        var shelf = Shelf()
        var membership = [String: Set<String>]()
        var metadata = [String: TitleMetadata]()
        var folders = [MediaCollection]()
        var seen = Set<String>()
        for section in sections where ["movie", "show"].contains(section.type) {
            guard Self.valid(section.key), membership[section.key] == nil else { throw PlaybackIssue.invalidData }
            folders.append(MediaCollection(id: section.key, name: section.title, kind: section.type))
            var members = Set<String>()
            // Fetch series identifiers independently. An episode's IMDb ID
            // cannot establish that two entire shows are the same.
            for kind in section.type == "show" ? ["show", "episode"] : ["movie"] {
                let type = kind == "show" ? "2" : kind == "episode" ? "4" : "1"
                var offset = 0
                var expected: Int?
                repeat {
                    try Task.checkCancellation()
                    let result = try await page("library/sections/\(section.key)/all", [
                        "type": type, "includeGuids": "1", "X-Plex-Container-Start": String(offset),
                        "X-Plex-Container-Size": "200",
                    ])
                    let rows = result.Metadata ?? []
                    guard result.size == rows.count, result.offset == nil || result.offset == offset,
                          expected == nil || expected == result.totalSize else { throw PlaybackIssue.invalidData }
                    expected = result.totalSize
                    for row in rows {
                        guard row.type == kind, Self.valid(row.ratingKey), seen.insert(row.ratingKey).inserted
                        else { throw PlaybackIssue.invalidData }
                        members.insert(row.ratingKey)
                        if kind != "episode" { metadata[row.ratingKey] = row.metadata }
                        if kind != "show" { shelf.films.append(try row.film(account)) }
                    }
                    offset += rows.count
                    if let expected {
                        guard offset <= expected, !rows.isEmpty || offset == expected else { throw PlaybackIssue.invalidData }
                        if offset == expected { break }
                    } else if rows.count < 200 { break }
                } while true
            }
            membership[section.key] = members
        }
        shelf.savedTitles = []
        shelf.folders = folders
        shelf.membership = membership
        shelf.metadata = metadata
        shelf.sortPlexResume()
        return shelf
    }

    /// nil requests a full sync. The result uses scoped IDs so two Plex Home
    /// users with the same rating keys cannot update each other's shelves.
    public func resumeChanges(for shelf: Shelf, stopped: String? = nil, now: Date = .now) async throws
        -> [String: WatchState]?
    {
        guard account.source == .plex, shelf.accessRevoked != true, !shelf.films.isEmpty else { return nil }
        if let stopped {
            guard Self.valid(stopped) else { return nil }
            let id = account.mediaID(stopped)
            guard shelf.films.contains(where: { $0.id == id }) else { return nil }
            do { return [id: try await watchState(stopped)] }
            catch PlaybackIssue.missing { return nil }
        }

        guard (0..<14_400).contains(now.timeIntervalSince(shelf.updated)) else { return nil }
        let hubs: [Reply.Hub]
        do {
            let response = try await page("hubs", ["identifier": "home.continue,home.ondeck", "count": "50"])
            guard let all = response.Hub else { return nil }
            hubs = all.filter { ["home.continue", "home.ondeck"].contains($0.hubIdentifier ?? "") }
            guard !hubs.isEmpty else { return nil }
        } catch PlaybackIssue.missing { return nil }
        catch is DecodingError { return nil }

        var changes = [String: WatchState]()
        for hub in hubs.prefix(2) {
            for row in (hub.Metadata ?? []).prefix(50) where row.type == "movie" || row.type == "episode" {
                guard Self.valid(row.ratingKey) else { throw PlaybackIssue.invalidData }
                // A next-up suggestion without progress is not a watch-state record.
                guard row.viewOffset != nil || row.viewCount != nil else { continue }
                let id = account.mediaID(row.ratingKey)
                let state = try row.watchState()
                if changes[id] == nil || state.seconds > 0 { changes[id] = state }
            }
        }
        // A missing entry may have finished, or simply fallen off a short
        // server feed. Verify only a bounded number and leave the rest intact.
        var checked = 0
        for id in shelf.resumeIDs where changes[id] == nil && account.owns(id) {
            let item = String(id.dropFirst(account.id.uuidString.count + 1))
            guard Self.valid(item) else { continue }
            try Task.checkCancellation()
            do { changes[id] = try await watchState(item) }
            catch PlaybackIssue.missing { return nil }
            checked += 1
            if checked == 3 { break }
        }
        return changes
    }

    func image(_ id: String, backdrop: Bool, width: Int) async throws -> Data {
        guard Self.valid(id) else { throw PlaybackIssue.invalidData }
        let path = "/library/metadata/\(id)/" + (backdrop ? "art" : "thumb")
        let size = min(max(width, 64), 1920)
        var query = try request("photo/:/transcode", ["url": path, "width": String(size), "height": String(size * 2),
                                                     "minSize": "0", "upscale": "0"])
        query.setValue("image/*", forHTTPHeaderField: "Accept")
        let data = try await send(query)
        guard data.count <= 8 * 1024 * 1024 else { throw PlaybackIssue.invalidData }
        return data
    }

    func watchState(_ item: String) async throws -> WatchState {
        try await self.item(item).watchState()
    }

    public func mark(_ film: Film, played: Bool) async throws {
        guard film.id == account.mediaID(film.itemID), Self.valid(film.itemID) else { throw PlaybackIssue.rejected }
        let action = played ? ":/scrobble" : ":/unscrobble"
        _ = try await send(request(action, ["key": film.itemID, "identifier": "com.plexapp.plugins.library"]))
    }

    func send(_ event: ProgressEvent, record: ProgressRecord, paused: Bool) async throws {
        guard Self.valid(record.item), UUID(uuidString: record.session) != nil, record.ticks >= 0 else {
            throw PlaybackIssue.invalidData
        }
        var values = ["key": "/library/metadata/\(record.item)", "ratingKey": record.item,
                      "state": event == .stop ? "stopped" : paused ? "paused" : "playing",
                      "time": String(record.ticks / 10_000), "identifier": "com.plexapp.plugins.library"]
        if let length = record.durationMS { values["duration"] = String(length) }
        var report = try request(":/timeline", values)
        report.setValue(record.session, forHTTPHeaderField: "X-Plex-Session-Identifier")
        _ = try await send(report)
    }
}

extension PlexServer {
    private struct Version: Decodable {
        let id: Int
        let container, videoResolution: String?
        let duration, bitrate: Int64?
        let Part: [Resource]?
    }

    private struct Resource: Decodable {
        let key, container: String?
        let size, duration: Int64?
        let Stream: [Stream]?

        var path: String? {
            guard let key else { return nil }
            let parts = key.split(separator: "/", omittingEmptySubsequences: false)
            guard parts.count == 6, parts[0].isEmpty, parts[1] == "library", parts[2] == "parts",
                  PlexServer.valid(String(parts[3])), PlexServer.valid(String(parts[4])),
                  parts[5].hasPrefix("file."), MPVFormats.containers.contains(String(parts[5].dropFirst(5)).lowercased())
            else { return nil }
            return String(key.dropFirst())
        }
    }

    private struct Flag: Decodable {
        let value: Bool
        init(from decoder: Decoder) throws {
            let field = try decoder.singleValueContainer()
            if let flag = try? field.decode(Bool.self) { value = flag }
            else { value = try field.decode(Int.self) == 1 }
        }
    }

    private struct Stream: Decodable {
        let streamType: Int
        let index, width, height, channels, bitDepth: Int?
        let codec, languageTag, languageCode, displayTitle, title, profile, key: String?
        let selected, forced, hearingImpaired: Flag?
        var track: Track? {
            guard (1...3).contains(streamType), let index, index >= 0, key == nil else { return nil }
            let type = ["Video", "Audio", "Subtitle"][streamType - 1]
            let text = ["srt", "subrip", "vtt", "webvtt", "mov_text", "ass", "ssa"].contains(codec ?? "")
            return Track(Index: index, Type: type, Language: languageTag ?? languageCode, DisplayTitle: displayTitle,
                         IsOriginal: nil, IsForced: forced?.value, IsDefault: selected?.value,
                         IsHearingImpaired: hearingImpaired?.value, IsTextSubtitleStream: streamType == 3 ? text : nil,
                         Codec: codec, Title: title, IsExternal: false, Width: width, Height: height,
                         Channels: channels, Profile: profile, BitDepth: bitDepth)
        }
    }

    func prepare(_ film: Film, audio: Int?, captions: Int?, mediaSource: String?, preferredSource: String?,
                 enableMPV: Bool, forcedOnly: Bool, preferences: TrackSelection?, maxBitrate: Int? = nil) async throws -> Ticket {
        guard film.id == account.mediaID(film.itemID) else { throw PlaybackIssue.rejected }
        let row = try await item(film.itemID, playback: true)
        var sources = [Jellyfin.Response.Stream]()
        var files = [String: Resource]()
        for version in row.Media ?? [] {
            let id = String(version.id)
            guard files[id] == nil, version.id > 0 else { throw PlaybackIssue.invalidData }
            // Stacked files need a continuous seek map. Never silently play part one.
            guard version.Part?.count == 1, let part = version.Part?.first, part.path != nil,
                  let container = part.container ?? version.container else { continue }
            let tracks = part.Stream?.compactMap(\.track) ?? []
            guard Set(tracks.map(\.id)).count == tracks.count else { throw PlaybackIssue.invalidData }
            let duration = part.duration ?? version.duration ?? row.duration ?? 0
            let rate = version.bitrate ?? 0
            guard (0...1_000_000_000_000).contains(duration), (0...1_000_000_000).contains(rate) else {
                throw PlaybackIssue.invalidData
            }
            files[id] = part
            sources.append(.init(Id: id, Name: version.videoResolution, Container: container,
                                 RunTimeTicks: duration * 10_000, SupportsDirectPlay: true,
                                 Bitrate: rate > 0 ? Int(rate * 1000) : nil, TranscodingUrl: nil,
                                 DefaultAudioStreamIndex: tracks.first { $0.Type == "Audio" && $0.IsDefault == true }?.id,
                                 DefaultSubtitleStreamIndex: tracks.first { $0.Type == "Subtitle" && $0.IsDefault == true }?.id,
                                 MediaStreams: tracks))
        }
        guard !sources.isEmpty else { throw PlaybackIssue.unsupported }
        let info = Jellyfin.Response(MediaSources: sources, PlaySessionId: UUID().uuidString)
        var ticket = try Jellyfin(account).resolve(film, info: info, audio: audio, captions: captions,
            requireStream: false, policy: .directOnly, limit: maxBitrate, mediaSource: mediaSource,
            preferredSource: preferredSource, enableMPV: enableMPV, forcedOnly: forcedOnly, preferences: preferences)
        guard ticket.direct, let file = files[ticket.mediaSource], let path = file.path else { throw PlaybackIssue.missing }
        let duration = ticket.item.duration
        let timeline = row.Media?.count == 1 || (row.duration != nil && row.Media?.allSatisfy {
            ($0.Part?.first?.duration ?? $0.duration) == row.duration
        } == true)
        ticket.matchesTimeline = timeline
        let chapters = (timeline ? row.Chapter ?? [] : []).enumerated().compactMap { index, value -> Scenes.Chapter? in
            guard let start = value.startTimeOffset else { return nil }
            return .init(id: index, name: MediaLanguage.first(value.tag, value.title), seconds: Double(start) / 1000, image: false)
        }
        ticket.serverScenes = Scenes(chapters: chapters, item: film.itemID, source: ticket.mediaSource, duration: duration)
        ticket.serverMarkers = (timeline ? row.Marker ?? [] : []).compactMap { value in
            guard let type = value.type, let kind = ["intro": "Intro", "credits": "Outro", "recap": "Recap"][type],
                  let start = value.startTimeOffset, let end = value.endTimeOffset,
                  start >= 0, start < end, end <= 1_000_000_000_000 else { return nil }
            let segment = MediaSegment(kind: kind, startTicks: start * 10_000, endTicks: end * 10_000)
            return segment.valid(duration: duration) ? segment : nil
        }
        var upstream = try request(path)
        upstream.setValue("*/*", forHTTPHeaderField: "Accept")
        let source = try HTTPFileSource(plex: upstream)
        let length: Int64?
        if let size = file.size, size > 0 { length = size } else { length = try await source.info("").size }
        guard let length, length > 0 else { throw PlaybackIssue.missing }
        let relay = FileRelay()
        ticket.url = try await relay.start(source: source, path: "", size: length, filename: path)
        ticket.lease = FileAccess(streaming: ticket.url, relay: relay)
        try Task.checkCancellation()
        return ticket
    }
}

extension Shelf {
    /// Full sync can be the fallback for an unsupported progress feed.
    /// Keep pending edits only for titles the server still lists for this user.
    public mutating func keepPlexProgress(from previous: Shelf, protecting pending: Set<String>) {
        guard !pending.isEmpty else { return }
        var local = [String: Film]()
        for film in previous.films where pending.contains(film.itemID) { local[film.id] = film }
        guard !local.isEmpty else { return }
        for index in films.indices {
            guard let film = local[films[index].id] else { continue }
            films[index].position = film.position
            films[index].played = film.played
            films[index].lastPlayed = film.lastPlayed
        }
        sortPlexResume()
    }

    fileprivate mutating func sortPlexResume() {
        resumeIDs = films.filter(\.hasProgress)
            .sorted { ($0.lastPlayed ?? "") > ($1.lastPlayed ?? "") }.map(\.id)
    }

    /// Merge into the current shelf after the account revision check, keeping
    /// any progress still being reported or awaiting conflict resolution.
    public mutating func applyPlexResume(_ changes: [String: WatchState], protecting pending: Set<String>) -> Bool {
        var changed = false
        for index in films.indices {
            let film = films[index]
            guard let state = changes[film.id], !pending.contains(film.itemID),
                film.position != state.seconds || film.played != state.Played || film.lastPlayed != state.LastPlayedDate
            else { continue }
            films[index].position = state.seconds
            films[index].played = state.Played
            films[index].lastPlayed = state.LastPlayedDate
            changed = true
        }
        if changed { sortPlexResume() }
        return changed
    }
}
