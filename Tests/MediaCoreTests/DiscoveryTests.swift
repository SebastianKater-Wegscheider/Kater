import Foundation
import Testing

@testable import MediaCore

private func movie(_ id: String, played: Bool = false) -> Film {
    Film(
        id: "a/" + id, itemID: id, title: id, series: nil, seriesID: nil, episode: nil,
        overview: "", position: 0, duration: 7200, imageID: nil, year: 2011, played: played)
}

@Test func discoverGenresPeopleAndAlternatives() async throws {
    let list = [movie("Lake", played: true), movie("Mountains"), movie("Coast"), movie("Arena")]
    let nature = TitleMetadata(
        genres: ["Nature"], people: ["Éva Example"], rating: 8.2, year: 2024, logo: "abc", added: "2026", alias: "Berge"
    )
    let index = Catalogue(list)
    let search = LibraryDiscovery(
        catalogue: index, films: list,
        metadata: ["Lake": nature, "Mountains": nature, "Coast": nature], saved: ["Coast"])
    #expect(search.recommendations.map(\.itemID) == ["Mountains"])
    #expect(search.genres == ["Nature"])
    let people = try await search.search("eva", scope: .people)
    #expect(people.people.first?.titles.count == 3 && people.titles.isEmpty)
    let german = try await search.search("Berge", scope: .movies)
    #expect(german.titles.count == 3)
    let series = try await search.search("Berge", scope: .series)
    #expect(series.titles.isEmpty)
    let film = try #require(index.title(for: list[0]))
    var filter = LibraryFilter()
    filter.year = 2024
    filter.genre = "Nature"
    filter.rating = 8
    filter.status = .watched
    #expect(filter.includes(film, metadata: nature))
    filter.rating = 9
    #expect(!filter.includes(film, metadata: nature))
    filter.rating = 7
    filter.status = .unwatched
    #expect(!filter.includes(film, metadata: nature))
    #expect(!filter.includes(film, metadata: nil))
}

@Test func stationSearchPreservesProviderAndFavouriteOrder() async throws {
    let account = try Account(source: .playlist, address: "https://example.invalid/list.m3u")
    let now = Date()
    var stations = try IPTV(account).parse(
        Data(
            """
            #EXTINF:-1 group-title="West",Zürich
            /1.ts
            #EXTINF:-1 group-title="East",City
            /2.ts
            #EXTINF:-1 group-title="West",News
            /3.ts
            """.utf8)
    ).channels
    stations[0].programmes = [
        Programme(title: "Expired", start: now.addingTimeInterval(-120), end: now),
        Programme(
            title: "Evening", start: now.addingTimeInterval(3600), end: now.addingTimeInterval(7200), subtitle: "Résumé"
        ),
    ]
    let index = StationIndex(stations)
    let favourites = Set([stations[2].id, stations[0].id, "absent"])
    #expect(index.stations(group: "West", favourites: favourites) == [stations[0], stations[2]])
    #expect(index.stations(group: "East", favourites: favourites).isEmpty)
    #expect(index["absent"] == nil)
    #expect(try await index.search("Zurich", now: now).first?.nameMatch == true)
    #expect(try await index.search("expired", now: now).isEmpty)
    #expect(try await index.search("resume", now: now).first?.shows.first?.title == "Evening")
    #expect(try await index.search("resume", in: [stations[1]], now: now).isEmpty)
    #expect(try await index.search("resume", now: now, programmes: false).isEmpty)
    #expect(ChannelOrder([stations[2], stations[1]]).ordered(in: index) == [stations[2], stations[1]])
}

@Test func liveSearchUsesChannelAndGroupTokensWithinTheSelectedList() async throws {
    let account = try Account(source: .playlist, address: "https://example.invalid/list.m3u")
    let channels = try IPTV(account).parse(Data("""
        #EXTM3U
        #EXTINF:-1 group-title="AT • Sport",Sport-News HD
        /1.ts
        #EXTINF:-1 group-title="Österreich | HEVC",Sport • News
        /2.ts
        #EXTINF:-1 group-title="AT • Sport",SPORT | NEWS (HEVC)
        /3.ts
        """.utf8)).channels
    let index = StationIndex(channels)
    #expect(index.count(in: "") == 3)
    #expect(index.count(in: "AT • Sport") == 2)
    #expect(index.count(in: "missing") == 0)
    #expect(index.matchingGroups("osterreich hevc") == ["Österreich | HEVC"])
    let matches = try await index.findChannels("hevc NEWS sport")
    #expect(matches == [channels[1], channels[2]])
    #expect(try await index.findChannels("sportnews", in: Array(matches.reversed())) == Array(matches.reversed()))
    let favourites = index.stations(group: "AT • Sport", favourites: [channels[1].id, channels[2].id])
    #expect(try await index.findChannels("HEVC", in: favourites) == [channels[2]])
    #expect(try await index.findChannels("  ", in: favourites) == favourites)
    #expect(try await index.findChannels("news", in: []).isEmpty)
    #expect(ChannelOrder(matches).neighbour(of: channels[2].id, forward: true) == channels[1].id)
}

@Test func seriesFilterKeepsPartlyWatchedSeasonSeparate() throws {
    let episodes = (1...3).map { n in
        Film(
            id: "a/\(n)", itemID: "\(n)", title: "Island \(n)", series: "Series", seriesID: "s", episode: "S1 E\(n)",
            overview: "", position: 0, duration: 600, imageID: nil, year: 2021, played: n == 1)
    }
    let show = try #require(Catalogue(episodes).shows.first)
    var filter = LibraryFilter()
    filter.status = .started
    #expect(filter.includes(show, metadata: nil))
    filter.status = .unwatched
    #expect(!filter.includes(show, metadata: nil))
    filter.status = .watched
    #expect(!filter.includes(show, metadata: nil))
}

@Test func searchScopesRespectTheSelectedSource() {
    for source in Source.allCases {
        #expect(SearchScope.all.accepts(source))
        for scope in [SearchScope.movies, .series, .episodes, .people] {
            #expect(scope.accepts(source) == source.isMediaServer)
        }
        for scope in [SearchScope.channels, .programmes] {
            #expect(scope.accepts(source) != source.isMediaServer)
        }
    }
}
