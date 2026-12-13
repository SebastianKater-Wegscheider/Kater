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
