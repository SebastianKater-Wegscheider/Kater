import Foundation

/// Lookups send a provider ID, episode coordinates and (for TheIntroDB) runtime.
/// A duration filter cannot establish that two edits have the same timeline.
/// Community timestamps are consequently offered as manual actions only.
public struct CommunityMarkers: Sendable {
    enum Provider { case introDB, theIntroDB }

    private let imdb: String?
    private let tvdb: Int?
    private let season: Int
    private let episode: Int
    private let duration: Double
    private let kinds: Set<String>

    public init?(ticket: Ticket, ids: [String: String], kinds: Set<String>) {
        let film = ticket.item
        guard !ticket.url.isFileURL, ticket.mediaSource == film.itemID, ticket.hasItemTimeline,
            ticket.versions.count == 1, let length = ticket.version?.duration, abs(length - film.duration) <= 1,
            film.isEpisode, film.seriesID != nil, let season = film.seasonNumber, let episode = film.episodeNumber
        else { return nil }
        self.init(ids: ids, season: season, episode: episode, duration: length, kinds: kinds)
    }

    init?(ids: [String: String], season: Int, episode: Int, duration: Double, kinds: Set<String>) {
        guard (1...9999).contains(season), (1...99999).contains(episode),
            (180...43200).contains(duration), !kinds.isEmpty else { return nil }
        let raw = ids.first { $0.key.lowercased() == "imdb" }?.value ?? ""
        imdb = raw.hasPrefix("tt") && (9...14).contains(raw.count) && raw.dropFirst(2).allSatisfy({ $0.isASCII && $0.isNumber })
            && (Int(raw.dropFirst(2)) ?? 0) > 0 ? raw : nil
        let number = ids.first { $0.key.lowercased() == "tvdb" }.flatMap { Int($0.value) } ?? 0
        tvdb = number > 0 ? number : nil
        guard imdb != nil || tvdb != nil else { return nil }
        self.season = season
        self.episode = episode
        self.duration = duration
        self.kinds = kinds.intersection(["Intro", "Outro"])
    }

    func request(_ provider: Provider) throws -> URL? {
        var query = ["season": String(season), "episode": String(episode)]
        switch provider {
        case .introDB:
            guard let imdb else { return nil }
            query["imdb_id"] = imdb
            return try HTTP.query(URL(string: "https://api.introdb.app/segments")!, query)
        case .theIntroDB:
            guard let tvdb else { return nil }
            query["tvdb_id"] = String(tvdb)
            query["duration_ms"] = String(Int((duration * 1000).rounded()))
            return try HTTP.query(URL(string: "https://api.theintrodb.org/v4/media")!, query)
        }
    }

    private struct Span: Decodable {
        let start_ms: Int?
        let end_ms: Int?
        let confidence: Double?
    }
    private struct IntroRecord: Decodable {
        let imdb_id, media_type: String
        let is_movie: Bool
        let season, episode: Int
        let intro, outro: Span?
        let no_intro, no_outro: Bool?
    }
    private struct TVRecord: Decodable {
        let tvdb_id, season, episode: Int
        let type: String
        let intro, credits: [Span]?
    }

    func parse(_ data: Data, from provider: Provider, existing: [MediaSegment]) throws -> [MediaSegment] {
        var result = existing
        func add(_ span: Span?, _ kind: String) {
            guard kinds.contains(kind), !result.contains(where: { $0.kind == kind }), let span,
                provider != .introDB || (0.8...1).contains(span.confidence ?? 0) else { return }
            let start = span.start_ms.map { Double($0) / 1000 } ?? (kind == "Intro" ? 0 : -1)
            let end = span.end_ms.map { Double($0) / 1000 } ?? (kind == "Outro" ? duration : -1)
            guard start >= 0, end <= duration, end - start >= 3 else { return }
            if kind == "Intro" {
                guard start <= min(900, duration / 3), end - start <= 240, end < duration * 0.6 else { return }
            } else {
                guard start >= duration * 0.65, duration - start <= 900 else { return }
            }
            var marker = MediaSegment(kind: kind, startTicks: Int64((start * 1e7).rounded()),
                endTicks: Int64((end * 1e7).rounded()))
            guard marker.valid(duration: duration),
                !result.contains(where: { $0.startTicks < marker.endTicks && $0.endTicks > marker.startTicks }) else { return }
            marker.community = true
            result.append(marker)
        }
        switch provider {
        case .introDB:
            let row = try JSONDecoder().decode(IntroRecord.self, from: data)
            guard row.imdb_id == imdb, row.media_type == "tv", !row.is_movie,
                row.season == season, row.episode == episode else { return existing }
            if row.no_intro != true { add(row.intro, "Intro") }
            if row.no_outro != true { add(row.outro, "Outro") }
        case .theIntroDB:
            let row = try JSONDecoder().decode(TVRecord.self, from: data)
            guard row.tvdb_id == tvdb, row.type == "tv",
                row.season == season, row.episode == episode else { return existing }
            if row.intro?.count == 1 { add(row.intro?.first, "Intro") }
            if row.credits?.count == 1 { add(row.credits?.first, "Outro") }
        }
        return result
    }

    public func supplement(_ existing: [MediaSegment], introDB: Bool, theIntroDB: Bool) async -> [MediaSegment] {
        var result = existing
        for provider in [Provider.theIntroDB, .introDB] {
            guard !Task.isCancelled, !kinds.isSubset(of: Set(result.map(\.kind))) else { break }
            guard (provider == .introDB ? introDB : theIntroDB), let url = try? request(provider) else { continue }
            do {
                let (bytes, response) = try await HTTP.session.bytes(for: URLRequest(url: url, timeoutInterval: 4))
                defer { bytes.task.cancel() }
                try PlaybackIssue.check(response)
                var data = Data()
                for try await byte in bytes {
                    guard data.count < 65536 else { throw PlaybackIssue.invalidData }
                    data.append(byte)
                }
                result = try parse(data, from: provider, existing: result)
            } catch { continue }
        }
        return result
    }
}
