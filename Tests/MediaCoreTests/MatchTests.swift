import Foundation
import Testing

@testable import MediaCore

private func sampleFilm(_ source: String, _ id: String = "42", episode: Int? = nil) -> Film {
    Film(id: source + "/" + id, itemID: id, title: "North Lake",
        series: episode == nil ? nil : "North Lake", seriesID: episode == nil ? nil : "series",
        episode: episode.map { "S1 E\($0)" }, overview: "", position: 0, duration: 5400, imageID: nil,
        year: 2001, seasonNumber: episode == nil ? nil : 1, episodeNumber: episode)
}

private func identity(_ id: String = "tt1234567", other: String? = nil) -> TitleMetadata {
    var ids = ["Imdb": id]
    ids["Tmdb"] = other
    return TitleMetadata(genres: [], people: [], rating: nil, year: 2001, logo: nil, added: nil, alias: nil,
        providerIDs: ids)
}

@Test func sameTitleIsInsufficientForGrouping() {
    let a = sampleFilm("a"), b = sampleFilm("b"), c = sampleFilm("c"), remake = sampleFilm("d")
    for films in [[a, b, c, remake], [remake, c, b, a], [b, a, remake, c]] {
        let catalogue = Catalogue(films)
        let metadata = [a.id: identity(), b.id: identity(), c.id: identity(), remake.id: identity("tt7654321")]
        let index = TitleMatches(catalogue: catalogue, metadata: metadata)
        #expect(index.hasLinkedTitles)
        #expect(index.unique(catalogue.movies).count == 2)
        #expect(index.versions(of: a).map(\.id) == [a.id, b.id, c.id])
        #expect(index.versions(of: remake).map(\.id) == [remake.id])
        let manual = UUID()
        let corrected = TitleMatches(catalogue: catalogue, metadata: metadata,
            corrections: [a.id: .separate, c.id: .group(manual), remake.id: .group(manual)])
        #expect(corrected.versions(of: a).map(\.id) == [a.id])
        #expect(corrected.versions(of: c).map(\.id) == [c.id, remake.id])
        let conflict = TitleMatches(catalogue: catalogue,
            metadata: [a.id: identity(other: "44"), b.id: identity(other: "45"), c.id: identity("invalid")])
        #expect(!conflict.hasLinkedTitles)
        #expect(conflict.unique(catalogue.movies).count == 4)
    }
}

@Test func unambiguousEpisodeRequiredForPlayback() {
    let a = sampleFilm("a", episode: 1), b = sampleFilm("b", episode: 1), movie = sampleFilm("c")
    let next = sampleFilm("b", "43", episode: 2), duplicate = sampleFilm("b", "44", episode: 1)
    let metadata = [a.scopedTitleID: identity(), b.scopedTitleID: identity(), movie.id: identity()]
    for films in [[a, b, next, movie], [movie, next, b, a]] {
        let catalogue = Catalogue(films)
        let index = TitleMatches(catalogue: catalogue, metadata: metadata)
        #expect(index.versions(of: a).map(\.id) == [a.id, b.id])
        #expect(index.versions(of: next).map(\.id) == [next.id])
        #expect(index.versions(of: movie).map(\.id) == [movie.id])
        #expect(catalogue.following(b)?.id == next.id)
        let ambiguous = TitleMatches(catalogue: Catalogue(films + [duplicate]), metadata: metadata)
        #expect(ambiguous.versions(of: a).map(\.id) == [a.id])
    }
}

@Test func followedShowsSurviveRemovalAndRescan() throws {
    let a = sampleFilm("a", episode: 1), b = sampleFilm("a", "43", episode: 2)
    var follow = EpisodeFollow(series: "series", films: [a])
    #expect(follow.discover(series: "series", films: [b, a, b]) == 1)
    let data = try JSONEncoder().encode(follow)
    var restored = try JSONDecoder().decode(EpisodeFollow.self, from: data)
    #expect(restored.id == follow.id)
    #expect(restored.discover(series: "series", films: []) == 0)
    #expect(restored.discover(series: "series", films: [a, b]) == 0)
}

@Test func remindersRespectReschedulesRepeatsAndCancellations() {
    let now = Date()
    func game(_ minutes: Double) -> Programme {
        Programme(title: "Cup Final", start: now.addingTimeInterval(minutes * 60),
            end: now.addingTimeInterval(minutes * 60 + 7200))
    }
    let reminder = ProgrammeReminder(channel: "A", show: game(45))
    let moved = reminder.updated(in: [game(75)], now: now)
    #expect(moved?.id == reminder.id)
    #expect(moved?.matches(channel: "A", show: game(75)) == true)
    #expect(moved?.matches(channel: "B", show: game(75)) == false)
    #expect(reminder.updated(in: [game(65), game(90)], now: now) == nil)
    #expect(reminder.updated(in: [game(-2)], now: now) == nil)
    var shelf = Shelf()
    shelf.reminders = [reminder]
    shelf.guideFailed = true
    #expect(shelf.refreshReminders(now: now).isEmpty)
    shelf.guideFailed = false
    #expect(shelf.refreshReminders(now: now) == [reminder.id])
    #expect(shelf.reminders == [])
}

@Test func localCollectionsSurviveGapsAndReordering() throws {
    var first = sampleFilm("a", "1"), sequel = sampleFilm("a", "2")
    first.title = "Lake House"
    sequel.title = "Lake House II"
    let films = Catalogue([sequel, first]).movies
    let manual = LibraryGroup(name: "Reverse", series: false, order: ["2", "1"])
    let restored = try JSONDecoder().decode(LibraryGroup.self, from: JSONEncoder().encode(manual))
    #expect(restored.members(in: Catalogue([first]).movies, metadata: [:]).map(\.itemID) == ["1"])
    #expect(restored.members(in: films, metadata: [:]).map(\.itemID) == ["2", "1"])
    #expect(LibraryGroup.franchises(in: films).first?.order == ["1", "2"])
    var filter = LibraryFilter()
    filter.status = .unwatched
    let smart = LibraryGroup(name: "Unseen", series: false, rule: filter)
    #expect(smart.members(in: films, metadata: [:]).count == 2)
    first.setWatched(true)
    #expect(smart.members(in: Catalogue([first, sequel]).movies, metadata: [:]).map(\.itemID) == ["2"])
}

@Test func bonusFeaturesNeverReuseTheParent() throws {
    let account = try Account(source: .jellyfin, address: "https://example.test", username: "A", secret: "test")
    let server = Jellyfin(account)
    var parent = sampleFilm(account.id.uuidString)
    parent.position = 1122
    let features = try JSONDecoder().decode([Jellyfin.Item].self, from: Data("""
        [{"Id":"42","Name":"Feature"},{"Id":"43","ExtraType":"BehindTheScenes","SeriesId":"42"},
         {"Id":"44","ExtraType":"DeletedScene"},{"Id":"45","Name":"Trailer"},{"Id":"46","ExtraType":"Interview"},
         {"Id":"../42"},{"Id":"47","Type":"Episode"}]
        """.utf8))
    let extras = server.extraItems(features, trailers: [features[3]], parent: parent)
    #expect(extras.map(\.kind) == [.trailers, .behind, .deleted, .other])
    #expect(extras.map(\.film.itemID) == ["45", "43", "44", "46"])
    #expect(extras.allSatisfy { !$0.film.isEpisode && $0.film.id != parent.id && $0.film.position == 0 })
    #expect(parent.position == 1122)
}

@Test func communityMarkersAreManualAndRespectLocalData() async throws {
    let source = try #require(CommunityMarkers(ids: ["Imdb": "tt0903747", "Tvdb": "71663"],
        season: 1, episode: 1, duration: 1800, kinds: ["Intro", "Outro"]))
    let request = try #require(try source.request(.theIntroDB))
    #expect(request.host() == "api.theintrodb.org")
    #expect(request.query()?.contains("duration_ms=1800000") == true)
    #expect(!(request.query()?.contains("imdb") ?? true))
    #expect(try source.request(.introDB)?.query()?.contains("duration_ms") == false)
    let row = Data("""
        {"type":"tv","tvdb_id":71663,"season":1,"episode":1,
         "intro":[{"start_ms":null,"end_ms":60000}],"credits":[{"start_ms":1750000,"end_ms":null}]}
        """.utf8)
    let markers = try source.parse(row, from: .theIntroDB, existing: [])
    #expect(markers.map(\.end) == [60, 1800])
    #expect(markers.allSatisfy { $0.community })
    var state = SegmentSkips()
    let opening = try #require(markers.first)
    #expect(state.automaticTarget(for: opening, at: 5, duration: 1800, playing: true, seeking: false) == nil)
    let local = MediaSegment(kind: "Intro", startTicks: 0, endTicks: 450_000_000)
    #expect(try source.parse(row, from: .theIntroDB, existing: [local]).first == local)
    let different = try #require(CommunityMarkers(ids: ["Tvdb": "71663"], season: 1, episode: 2,
        duration: 1800, kinds: ["Intro"]))
    #expect(try different.parse(row, from: .theIntroDB, existing: []).isEmpty)
    let wrong = Data("""
        {"imdb_id":"tt0903747","media_type":"tv","is_movie":false,"season":1,"episode":1,
         "intro":{"start_ms":-10,"end_ms":60000,"confidence":1},
         "outro":{"start_ms":2000,"end_ms":5500000,"confidence":1}}
        """.utf8)
    #expect(try source.parse(wrong, from: .introDB, existing: []).isEmpty)
    let valid = Data("""
        {"imdb_id":"tt0903747","media_type":"tv","is_movie":false,"season":1,"episode":1,
         "intro":{"start_ms":30000,"end_ms":90000,"confidence":0.95}}
        """.utf8)
    #expect(try source.parse(valid, from: .introDB, existing: []).first?.end == 90)
    #expect(await source.supplement([local], introDB: false, theIntroDB: false) == [local])
    #expect(CommunityMarkers(ids: ["Imdb":"file:///private"], season: 1, episode: 1,
        duration: 1800, kinds: ["Intro"]) == nil)
}

@Test func responseOrderDoesNotChangeHomeSearchOrEpisodeSelection() async throws {
    var a = sampleFilm("a", "1", episode: 1)
    var b = sampleFilm("b", "1", episode: 1)
    let nextA = sampleFilm("a", "2", episode: 2), nextB = sampleFilm("b", "2", episode: 2)
    a.setWatched(true)
    b.setWatched(true)
    a.added = "2026-03-01"
    b.added = "2026-03-01"
    a.lastPlayed = "2026-03-02"
    b.lastPlayed = "2026-03-02"
    let manual = UUID()
    for items in [[a, b, nextA, nextB], [nextB, nextA, b, a], [b, nextB, a, nextA]] {
        let home = Catalogue(items)
        let search = try await LibraryDiscovery(catalogue: home, films: items, scoped: true).search("North Lake", scope: .all)
        #expect(home.following(a)?.id == nextA.id)
        #expect(home.nextUp.map(\.id) == [nextA.id, nextB.id])
        #expect(home.recentlyAdded.map(\.suggested.id) == [nextA.id, nextB.id])
        #expect(search.titles.map(\.suggested.id) == [nextA.id, nextB.id])
        let grouped = TitleMatches(catalogue: home, corrections: [a.scopedTitleID: .group(manual), b.scopedTitleID: .group(manual)])
        #expect(grouped.unique(search.titles).map(\.suggested.id) == [nextA.id])
    }
}

@Test func replayRequiresAnAdvertisedWindowAndSameOrigin() throws {
    let source = IPTV(try Account(source: .playlist, address: "https://example.test/tv.m3u"))
    let data = Data("""
    #EXTM3U
    #EXTINF:-1 tvg-id="1" catchup="append" catchup-days="2" catchup-source="?utc={utc}&length={duration}",One
    https://example.test/live/one.m3u8?channel=1
    #EXTINF:-1 tvg-id="2",Two
    https://example.test/live/two.m3u8
    #EXTINF:-1 tvg-id="3" catchup="default" catchup-days="1" catchup-source="https://other.example.test/{utc}",Three
    https://example.test/live/three.m3u8
    """.utf8)
    var stations = try source.parse(data).channels
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let show = Programme(title: "Earlier", start: now.addingTimeInterval(-3600), end: now.addingTimeInterval(-1800))
    let live = Programme(title: "Current", start: now.addingTimeInterval(-1800), end: now.addingTimeInterval(1800))
    for index in stations.indices { stations[index].programmes = [show, live] }
    let one = stations[0]
    #expect(one.replay(show, now: now)?.url.query == "channel=1&utc=1799996400&length=1800")
    #expect(one.replay(live, now: now)?.replayTitle == live.title)
    #expect(one.replay(show, now: now.addingTimeInterval(2 * 86400)) == nil)
    #expect(one.replay(live, now: now.addingTimeInterval(-3600)) == nil)
    #expect(stations[1].replay(show, now: now) == nil)
    #expect(stations[2].replay(show, now: now) == nil)
}
