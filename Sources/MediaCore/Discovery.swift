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
           ["credits", "closing credits", "end credits"].contains(last.name?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""),
           last.seconds >= duration * 0.65, duration - last.seconds <= 900,
           let start = Int64(exactly: (last.seconds * 1e7).rounded()), let end = Int64(exactly: (duration * 1e7).rounded()),
           !valid.contains(where: { $0.endTicks > start }) {
            let outro = Self(kind: "Outro", startTicks: start, endTicks: end)
            if outro.valid(duration: duration) { valid.append(outro) }
        }
        guard !valid.contains(where: { $0.kind == "Intro" }) else { return valid }
        for (chapter, next) in zip(chapters, chapters.dropFirst()) {
            guard let name = chapter.name?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                name == "intro" || name == "opening credits",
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

    public func segments(for id: String) async throws -> [MediaSegment] {
        struct Page: Decodable {
            let items: [MediaSegment]
            enum CodingKeys: String, CodingKey { case items = "Items" }
        }
        // Jellyfin 12 rejects comma-separated segment types. playbackMarkers already filters unsupported kinds.
        let data = try await request("MediaSegments/\(id)")
        return try JSONDecoder().decode(Page.self, from: data).items
    }
}
