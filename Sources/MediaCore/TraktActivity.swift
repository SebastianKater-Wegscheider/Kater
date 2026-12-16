import Foundation

struct TraktTransfer: Codable, Sendable, Identifiable {
    enum Action: Codable, Sendable, Equatable {
        case start, pause, stop, rate(Int), removeRating
        var rating: Bool {
            switch self {
            case .rate, .removeRating: true
            default: false
            }
        }
    }
    var id = UUID()
    var play: UUID?
    let title: TraktTitle
    let action: Action
    var progress = 0.0
    var created = Date()
    var number: Int?
    var attempted: Date?
    var historical = false
    var needsReview: Bool?
    var complete: Bool { action == .stop && progress >= 80 }
}

extension TraktClient {
    private struct IDs: Codable {
        var trakt: Int?
        var imdb: String?
        var tmdb: Int?
        var tvdb: Int?

        func matches(_ expected: [String: String], provider: String) -> Bool {
            let received = ["imdb": imdb, "tmdb": tmdb.map(String.init), "tvdb": tvdb.map(String.init)]
                .compactMapValues { $0 }
            return received[provider] == expected[provider] &&
                expected.allSatisfy { received[$0.key] == nil || received[$0.key] == $0.value }
        }
    }
    private struct Media: Decodable {
        let ids: IDs
        let title: String?
        let season, number: Int?
    }

    func resolve(_ title: TraktTitle, account: TraktAccount) async throws -> Int {
        struct Match: Decodable {
            let type: String
            let movie, show: Media?
        }
        guard let provider = ["imdb", "tmdb", "tvdb"].first(where: { title.ids[$0] != nil }),
              let id = title.ids[provider], TitleMatches.identifiers(title.ids) == title.ids else { throw TraktIssue.notFound }
        let result = try await api("search/\(provider)/\(id)?type=\(title.lookupType)", account)
        let choices = try JSONDecoder().decode([Match].self, from: result.data).filter { $0.type == title.lookupType }
        guard choices.count == 1, let media = title.episode == nil ? choices[0].movie : choices[0].show,
              media.ids.matches(title.ids, provider: provider), let number = media.ids.trakt, number > 0
        else { throw TraktIssue.notFound }
        guard let season = title.season, let episode = title.episode else { return number }
        let reply = try await api("shows/\(number)/seasons/\(season)/episodes/\(episode)", account)
        let match = try JSONDecoder().decode(Media.self, from: reply.data)
        guard match.season == season, match.number == episode,
              let episodeID = match.ids.trakt, episodeID > 0 else { throw TraktIssue.notFound }
        return episodeID
    }

    func list(_ list: TraktList, account: TraktAccount, filter: String = "", page: Int = 1) async throws -> [TraktActivity] {
        struct Row: Decodable {
            let type: String
            let movie, show, episode: Media?
            let watched_at, paused_at, rated_at: String?
            let progress: Double?
            let rating: Int?
        }
        let reply = try await api("sync/\(list.endpoint)\(filter)?page=\(page)&limit=50", account)
        let rows = try JSONDecoder().decode([Row].self, from: reply.data)
        return rows.enumerated().compactMap { index, row in
            let media: Media?
            switch row.type {
            case "episode": media = row.episode
            case "movie": media = row.movie
            case "show": media = row.show
            default: return nil
            }
            guard let number = media?.ids.trakt, number > 0 else { return nil }
            var name = String((media?.title ?? "Trakt #\(number)").prefix(200))
            if row.type == "episode", let s = media?.season, let e = media?.number {
                name = String((row.show?.title ?? "").prefix(160)) + " S\(s) E\(e) · " + name
            }
            let date = (row.watched_at ?? row.paused_at ?? row.rated_at).flatMap {
                (try? Date($0, strategy: .iso8601)) ?? (try? Date($0, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
            }
            return TraktActivity(id: index, title: name, date: date, progress: row.progress.flatMap {
                (0...100).contains($0) ? $0 : nil
            }, rating: row.rating.flatMap { (1...10).contains($0) ? $0 : nil }, kind: row.type, number: number)
        }
    }

    // A transfer written to disk as attempted might have succeeded before
    // a crash or lost acknowledgement. Only a read can clear that state.
    func confirmed(_ item: TraktTransfer, account: TraktAccount) async throws -> Bool {
        guard let number = item.number, let attempt = item.attempted else { return false }
        let kind = item.title.kind
        let type = "/" + kind + "s"
        let list: TraktList = item.action.rating ? .ratings : (item.complete ? .history : .playback)
        let filter = item.complete ? type + "/\(number)" : type
        let rows = try await self.list(list, account: account, filter: filter)
        return rows.contains { row in
            guard row.kind == kind, row.number == number else { return false }
            switch item.action {
            case .rate(let value): return row.rating == value
            case .removeRating, .start: return false
            case .stop where item.complete:
                guard let date = row.date else { return false }
                return abs(date.timeIntervalSince(item.historical ? item.created : attempt)) <= (item.historical ? 1 : 90)
            default:
                guard let date = row.date, let progress = row.progress else { return false }
                return abs(progress - item.progress) < 0.1 && date >= attempt.addingTimeInterval(-2)
            }
        }
    }

    func publish(_ item: TraktTransfer, account: TraktAccount) async throws {
        struct Selection: Encodable {
            let ids: IDs
            var rating: Int?
            var rated_at, watched_at: String?
        }
        struct Counts: Decodable { let added, updated, deleted: [String: Int]? }
        struct Scrobble: Encodable {
            let movie, episode: Selection?
            let progress: Double
        }
        struct Receipt: Decodable {
            let action: String
            let movie, episode: Media?
        }
        guard let number = item.number, number > 0 else { throw TraktIssue.notFound }
        var selection = Selection(ids: IDs(trakt: number))
        let type = item.title.kind + "s"
        if item.action.rating || item.historical {
            let path: String
            switch item.action {
            case .rate(let value) where (1...10).contains(value):
                path = "sync/ratings"
                selection.rating = value
                selection.rated_at = item.created.ISO8601Format()
            case .removeRating: path = "sync/ratings/remove"
            case .stop where item.complete:
                path = "sync/history"
                selection.watched_at = item.created.ISO8601Format()
            default: throw TraktIssue.invalid
            }
            let body = try JSONEncoder().encode([type: [selection]])
            let response = try await api(path, account, body: body)
            let counts = try JSONDecoder().decode(Counts.self, from: response.data)
            guard counts.added?[type] == 1 || counts.updated?[type] == 1 || counts.deleted?[type] == 1 else {
                throw TraktIssue.notFound
            }
            return
        }
        let film = type == "movies"
        let object = Scrobble(movie: film ? selection : nil, episode: film ? nil : selection, progress: item.progress)
        let verb = item.action == .start ? "start" : (item.action == .pause ? "pause" : "stop")
        let result = try await api("scrobble/" + verb, account, body: JSONEncoder().encode(object))
        if result.status == 409 && item.complete { return }
        let receipt = try JSONDecoder().decode(Receipt.self, from: result.data)
        let allowed = verb == "stop" ? ["pause", "stop", "scrobble"] : [verb]
        guard (film ? receipt.movie : receipt.episode)?.ids.trakt == number, allowed.contains(receipt.action)
        else { throw TraktIssue.invalid }
    }
}
