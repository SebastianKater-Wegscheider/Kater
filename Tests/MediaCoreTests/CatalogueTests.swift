import Foundation
import Testing

@testable import MediaCore

private func entry(
    _ id: String, episode: String? = nil, seriesID: String? = "tv", played: Bool? = nil, position: Double = 0
) -> Film {
    Film(
        id: id, itemID: String(id.split(separator: "/").last!), title: id, series: episode == nil ? nil : "North Lake",
        seriesID: episode == nil ? nil : seriesID, episode: episode, overview: "", position: position,
        duration: 5400, imageID: nil, year: 2026, played: played)
}

@Test func catalogueGroupsEpisodesAndPreservesLegacyNumbering() throws {
    let second = entry("a/2", episode: "S1 E2")
    let index = Catalogue([
        entry("a/10", episode: "S1 E10"), entry("a/special", episode: "S0 E1"), entry("a/20", episode: "S10 E1"),
        second, entry("a/3", episode: "S2 E1"), second, entry("a/movie"),
    ])
    #expect(index.movies.map(\.id) == ["a/movie"])
    #expect(index.movies.first?.detail == "2026 · 1h 30m")
    #expect(index.shows.count == 1)
    let show = try #require(index.shows.first)
    #expect(index[show.id]?.detail == "3 seasons")
    #expect(show.seasons.map(\.id) == [1, 2, 10, 0])
    #expect(show.seasons.last?.name == "Specials")
    #expect(show.seasons.first?.episodes.map(\.episodeIndex) == [2, 10])
    #expect(show.suggested == second)
}

@Test func cataloguePrefersMostRecentProgressThenNextUnwatched() throws {
    let first = entry("a/1", episode: "S1 E1", played: true)
    let second = entry("a/2", episode: "S1 E2")
    let third = entry("a/3", episode: "S2 E1", position: 72)
    let fourth = entry("a/4", episode: "S3 E1", position: 15)
    let partial = Catalogue([first, second, third, fourth], resumeIDs: ["a/4", "a/3"])
    #expect(partial.shows.first?.suggested == fourth)
    #expect(partial.shows.first?.startingSeason == 3)
    #expect(Catalogue([first, second]).shows.first?.suggested == second)
    #expect(Catalogue([first]).shows.first?.finished == true)
}

@Test func catalogueKeepsSameNamedSeriesAndAccountsDistinct() {
    let index = Catalogue([
        entry("a/1", episode: "S1 E1"), entry("b/1", episode: "S1 E1"),
        entry("a/2", episode: "S1 E1", seriesID: "remake"),
        entry("a/3", episode: "S1 E1", seriesID: nil), entry("a/4", episode: "S1 E2", seriesID: nil),
    ])
    #expect(index.shows.count == 4)
    #expect(index.shows.map { $0.seasons[0].episodes.count }.sorted() == [1, 1, 1, 2])
}

@Test func nextEpisodeFollowsThisEpisodeAndStopsAtFinale() {
    let first = entry("a/1", episode: "S1 E1", played: true)
    let second = entry("a/2", episode: "S1 E2", played: true)
    let next = entry("a/3", episode: "S2 E1")
    let extra = entry("a/extra", episode: "S0 E1")
    let index = Catalogue([extra, next, second, first])
    #expect(index.following(first) == second)
    #expect(index.following(second) == next)
    #expect(index.following(next) == nil)
    #expect(index.following(extra) == nil)
    #expect(index.following(entry("b/1", episode: "S1 E1")) == nil)
    #expect(index.nextUp == [next])
    #expect(Catalogue([extra, first, second]).shows.first?.suggested == first)
}

@Test func homeShowsAnActiveSeriesOnlyOnceAndHonoursServerOrder() {
    var first = entry("a/1", episode: "S1 E1", played: true)
    first.added = "2026-01-02"
    var second = entry("a/2", episode: "S1 E2")
    second.added = "2026-01-05"
    var movie = entry("a/3")
    movie.added = "2026-01-03"
    let film = entry("a/4", episode: "S3 E1", seriesID: "other")
    let items = [movie, first, second, film]
    let index = Catalogue(items, nextIDs: [film.id, second.id, second.id])
    #expect(index.nextUp == [film, second])
    #expect(index.recentlyAdded.map(\.itemID) == ["tv", "3"])
    second.position = 45
    #expect(Catalogue([first, second], nextIDs: [second.id]).nextUp.isEmpty)
}

@Test func skipMarkersRespectBoundsAndIgnoreUnknownKinds() throws {
    let json = Data(
        #"[{"Type":"Intro","StartTicks":10000000,"EndTicks":50000000},{"Type":"Unknown","StartTicks":0,"EndTicks":30000000},{"Type":"Preview","StartTicks":0,"EndTicks":30000000},{"Type":"Recap","StartTicks":0,"EndTicks":30000000}]"#
            .utf8)
    let marks = try JSONDecoder().decode([MediaSegment].self, from: json)
    #expect(!marks[0].contains(0.9, duration: 20))
    #expect(marks[0].contains(1, duration: 20))
    #expect(!marks[0].contains(5, duration: 20))
    #expect(!marks[0].contains(3, duration: 3))
    #expect(!marks[1].contains(2, duration: 20))
    #expect(marks[2].contains(2, duration: 20))
    #expect(marks[3].contains(2, duration: 20))
}
