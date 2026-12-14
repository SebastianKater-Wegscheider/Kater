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
    public var end: Double { Double(endTicks) / 10_000_000 }
    private enum CodingKeys: String, CodingKey {
        case kind = "Type"
        case startTicks = "StartTicks"
        case endTicks = "EndTicks"
    }
    public func contains(_ seconds: Double, duration: Double) -> Bool {
        guard ["Intro", "Outro", "Recap", "Preview"].contains(kind), startTicks >= 0, endTicks > startTicks,
            duration.isFinite, duration > 0, end <= duration + 1
        else { return false }
        return seconds >= Double(startTicks) / 10_000_000 && seconds < end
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
        return page.items.map { account.id.uuidString + "/" + $0.id }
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
        let data = try await request("MediaSegments/\(id)", ["includeSegmentTypes": "Intro,Outro,Recap,Preview"])
        return try JSONDecoder().decode(Page.self, from: data).items
    }
}
