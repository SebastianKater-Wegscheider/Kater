import Foundation

/// Full title metadata is loaded only when opening a movie or series.
public struct TitleInfo: Decodable, Sendable {
    public struct Person: Identifiable, Decodable, Sendable {
        public let id: String
        public let name: String
        public let role: String?
        public let kind: String?
        public let image: String?
        private enum CodingKeys: String, CodingKey {
            case id = "Id"
            case name = "Name"
            case role = "Role"
            case kind = "Type"
            case image = "PrimaryImageTag"
        }
    }
    public let overview: String?
    public let genres: [String]?
    public let year: Int?
    public let rating: String?
    public let score: Double?
    public internal(set) var ratings: [LibraryScore]? = nil
    public let people: [Person]?
    public let backdrops: [String]?
    private enum CodingKeys: String, CodingKey {
        case overview = "Overview"
        case genres = "Genres"
        case year = "ProductionYear"
        case rating = "OfficialRating"
        case score = "CommunityRating"
        case people = "People"
        case backdrops = "BackdropImageTags"
    }
}

public struct MediaSegment: Decodable, Equatable, Sendable {
    public let kind: String
    let startTicks: Int64
    let endTicks: Int64
    public internal(set) var community = false
    public var end: Double { Double(endTicks) / 10_000_000 }
    private enum CodingKeys: String, CodingKey {
        case kind = "Type"
        case startTicks = "StartTicks"
        case endTicks = "EndTicks"
    }
    func valid(duration: Double) -> Bool {
        ["Intro", "Outro", "Recap", "Preview"].contains(kind) && startTicks >= 0 && endTicks > startTicks
            && duration.isFinite && duration > 0 && (kind == "Intro" ? end < duration : end <= duration + 1)
            && !(kind == "Outro" && startTicks == 0 && reachesEnd(of: duration))
    }

    public func contains(_ seconds: Double, duration: Double) -> Bool {
        valid(duration: duration) && seconds >= Double(startTicks) / 10_000_000 && seconds < end
    }

    /// Some providers truncate the runtime to whole milliseconds when closing an open-ended outro.
    private func reachesEnd(of duration: Double) -> Bool {
        if end >= duration { return true }
        guard endTicks.isMultiple(of: 10_000) else { return false }
        // Compute the next whole millisecond before conversion to avoid rounding the boundary up.
        return duration < Double(endTicks / 10_000 + 1) / 1_000
    }

    public func isFinalCredits(duration: Double) -> Bool {
        kind == "Outro" && startTicks > 0 && valid(duration: duration) && reachesEnd(of: duration)
    }

    /// Jellyfin segments take precedence over chapters, including when a recap overlaps an intro.
    public static func playbackMarkers(_ segments: [Self], scenes: Scenes?, duration: Double) -> [Self] {
        var valid = segments.filter { $0.valid(duration: duration) }
        guard let chapters = scenes?.chapters else { return valid }
        if !valid.contains(where: { $0.kind == "Outro" }), let last = chapters.last,
           let name = last.name?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           ["credits", "closing credits", "end credits", "outro", "abspann"].contains(name),
           last.seconds >= duration * 0.65, duration - last.seconds <= 900,
           let start = Int64(exactly: (last.seconds * 1e7).rounded()), let end = Int64(exactly: (duration * 1e7).rounded()),
           !valid.contains(where: { $0.endTicks > start }) {
            let outro = Self(kind: "Outro", startTicks: start, endTicks: end)
            if outro.valid(duration: duration) { valid.append(outro) }
        }
        guard !valid.contains(where: { $0.kind == "Intro" }) else { return valid }
        for (chapter, next) in zip(chapters, chapters.dropFirst()) {
            guard let name = chapter.name?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                ["intro", "opening credits", "vorspann"].contains(name),
                let start = Int64(exactly: (chapter.seconds * 10_000_000).rounded()),
                let end = Int64(exactly: (next.seconds * 10_000_000).rounded()),
                !valid.contains(where: { $0.startTicks < end && $0.endTicks > start })
            else { continue }
            let intro = Self(kind: "Intro", startTicks: start, endTicks: end)
            if intro.valid(duration: duration) { return valid + [intro] }
        }
        return valid
    }
}

/// Consume the automatic jump before seeking. A failed seek or a rewind must not trigger a loop.
public struct SegmentSkips: Sendable {
    private var consumed: [MediaSegment] = []

    public init() {}

    public mutating func recordSkip(_ marker: MediaSegment) {
        if !consumed.contains(marker) { consumed.append(marker) }
    }

    public mutating func automaticTarget(
        for marker: MediaSegment, at position: Double, duration: Double, playing: Bool, seeking: Bool
    ) -> Double? {
        guard playing, !seeking, !marker.community, marker.kind != "Preview", !consumed.contains(marker),
            marker.contains(position, duration: duration),
            marker.end < duration || (marker.kind == "Outro" && marker.startTicks > 0)
        else { return nil }
        recordSkip(marker)
        return min(marker.end, duration)
    }
}

extension Jellyfin {
    private struct ListPage: Decodable {
        struct Entry: Decodable {
            let id: String
            enum CodingKeys: String, CodingKey { case id = "Id" }
        }
        let items: [Entry]
        let count: Int?
        enum CodingKeys: String, CodingKey {
            case items = "Items"
            case count = "TotalRecordCount"
        }
    }
    private func list(_ path: String, _ query: [String: String]) async throws -> ListPage {
        let data = try await request(
            path, query.merging(["userId": account.userID, "enableImages": "false"]) { a, _ in a })
        return try JSONDecoder().decode(ListPage.self, from: data)
    }

    public func titleInfo(_ id: String) async throws -> TitleInfo {
        let data = try await request("Items/\(id)", ["userId": account.userID])
        return try JSONDecoder().decode(TitleInfo.self, from: data)
    }

    public func similar(to id: String) async throws -> [String] {
        let page = try await list("Items/\(id)/Similar", ["limit": "14"])
        return page.items.map(\.id).filter { $0 != id }
    }

    public func nextEpisodes() async throws -> [String] {
        let page = try await list(
            "Shows/NextUp",
            [
                "limit": "32", "enableResumable": "false", "enableRewatching": "false", "enableUserData": "false",
            ])
        return page.items.map { account.mediaID($0.id) }
    }

    public func savedTitles() async throws -> Set<String> {
        var ids = Set<String>()
        while true {
            try Task.checkCancellation()
            let page = try await list(
                "Items",
                [
                    "includeItemTypes": "Movie,Series", "filters": "IsFavorite", "recursive": "true",
                    "startIndex": String(ids.count), "limit": "250", "enableUserData": "false",
                ])
            let old = ids.count
            ids.formUnion(page.items.map(\.id))
            if page.items.isEmpty || ids.count >= (page.count ?? ids.count) { return ids }
            guard ids.count > old else { throw PlaybackIssue.invalidData }
        }
    }

    private static func sameItem(_ a: String, _ b: String) -> Bool {
        guard !a.isEmpty else { return false }
        if a == b { return true }
        // Jellyfin serializes the same GUID with and without separators.
        let key = a.replacingOccurrences(of: "-", with: "")
        guard key.count == 32, key.allSatisfy(\.isHexDigit) else { return false }
        return key.lowercased() == b.replacingOccurrences(of: "-", with: "").lowercased()
    }

    static func decodeSegments(_ data: Data, item: String) throws -> [MediaSegment] {
        // A provider can return an incomplete entry alongside usable timings.
        // Never invent an endpoint for that entry or discard its neighbours.
        struct Entry: Decodable {
            let itemID: String?
            let marker: MediaSegment?
            enum CodingKeys: String, CodingKey { case itemID = "ItemId" }
            init(from decoder: Decoder) {
                guard let fields = try? decoder.container(keyedBy: CodingKeys.self) else {
                    itemID = nil
                    marker = nil
                    return
                }
                itemID = fields.contains(.itemID) ? (try? fields.decode(String.self, forKey: .itemID)) ?? "" : nil
                marker = try? MediaSegment(from: decoder)
            }
        }
        struct Page: Decodable { let Items: [Entry] }
        return try JSONDecoder().decode(Page.self, from: data).Items.compactMap { entry in
            if let id = entry.itemID, !sameItem(id, item) { return nil }
            return entry.marker
        }
    }

    /// Intro Skipper on Jellyfin 10.10 and 10.11 also publishes per-episode
    /// timestamps in seconds. Use only missing ranges from the connected server.
    public func introSkipperMarkers(
        for ticket: Ticket, missing: Set<String>, existing: [MediaSegment]
    ) async throws -> [MediaSegment] {
        let film = ticket.item
        guard account.source == .jellyfin, film.isEpisode, ticket.hasItemTimeline,
            !missing.isEmpty, !ticket.url.isFileURL, !Task.isCancelled else { return existing }
        let data = try await request("Episode/\(film.itemID)/IntroSkipperSegments", limit: 32_768)
        return try Self.mergeIntroSkipper(data, item: film.itemID, duration: film.duration,
            missing: missing, existing: existing)
    }

    static func mergeIntroSkipper(
        _ data: Data, item: String, duration: Double, missing: Set<String>, existing: [MediaSegment]
    ) throws -> [MediaSegment] {
        struct Range: Decodable {
            let EpisodeId: String
            let Start, End, IntroStart, IntroEnd: Double?

            var seconds: (Double, Double)? {
                if let Start, let End { return (Start, End) }
                if let IntroStart, let IntroEnd { return (IntroStart, IntroEnd) }
                return nil
            }
        }
        struct Response: Decodable {
            let Introduction, Credits: Range?
            enum CodingKeys: String, CodingKey { case Introduction, Credits }
            init(from decoder: Decoder) throws {
                let fields = try decoder.container(keyedBy: CodingKeys.self)
                // A malformed range should not discard a valid timing for the other action.
                Introduction = try? fields.decode(Range.self, forKey: .Introduction)
                Credits = try? fields.decode(Range.self, forKey: .Credits)
            }
        }
        let result = try JSONDecoder().decode(Response.self, from: data)
        var markers = existing
        for (kind, range) in [("Intro", result.Introduction), ("Outro", result.Credits)] {
            guard missing.contains(kind), let range,
                sameItem(range.EpisodeId, item), let (from, to) = range.seconds,
                let start = Int64(exactly: (from * 1e7).rounded()),
                let end = Int64(exactly: (to * 1e7).rounded()),
                kind != "Outro" || start > 0,
                !markers.contains(where: { $0.kind == kind || ($0.startTicks < end && $0.endTicks > start) })
            else { continue }
            let marker = MediaSegment(kind: kind, startTicks: start, endTicks: end)
            if marker.valid(duration: duration) { markers.append(marker) }
        }
        return markers
    }

    public func segments(for id: String) async throws -> [MediaSegment] {
        // Jellyfin 12 rejects comma-separated segment types. playbackMarkers already filters unsupported kinds.
        let data = try await request("MediaSegments/\(id)")
        return try Self.decodeSegments(data, item: id)
    }
}
