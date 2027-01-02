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

@Test func shelfSuggestionsIncludeUndatedMoviesAndOneEpisodePerSeries() {
    let catalogue = Catalogue((1...12).map { entry("a/movie" + String($0)) } + [
        entry("a/one", episode: "S1 E1"), entry("a/two", episode: "S1 E2")
    ])
    #expect(catalogue.recentlyAdded.isEmpty)
    let suggestions = catalogue.shelfSuggestions(recommendations: []) { _ in true }
    #expect(suggestions.count == 6)
    #expect(suggestions.map(\.id).prefix(2) == ["a/movie1", "a/one"])
    #expect(suggestions.filter(\.isEpisode).count == 1)
    let recommended = catalogue.shelfSuggestions(recommendations: catalogue.shows) { $0.id != "a/movie1" }
    #expect(recommended.first?.id == "a/one")
    #expect(!recommended.contains { $0.id == "a/movie1" })
    #expect(Set(recommended.map(\.id)).count == 6)
    #expect(catalogue.shelfSuggestions(recommendations: []) { _ in false }.isEmpty)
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

@Test func recentAdditionsUsePlayableDatesAcrossHomeAndLibrary() throws {
    let account = try Account(source: .jellyfin, address: "https://example.invalid")
    let json = """
        [
          {"Id":"1","Type":"Episode","SeriesId":"sea","IndexNumber":1,"DateCreated":"2024-01-01T10:00:00Z",
           "UserData":{"PlaybackPositionTicks":900000000,"LastPlayedDate":"2030-01-01T00:00:00Z"}},
          {"Id":"3","Type":"Episode","SeriesId":"sea","IndexNumber":3,"DateCreated":"2025-03-03T10:00:00Z"},
          {"Id":"2","Type":"Episode","SeriesId":"sea","IndexNumber":2,"DateCreated":"2026-03-03T10:00:00.0012000Z"},
          {"Id":"4","Type":"Episode","SeriesId":"lake","IndexNumber":1,"DateCreated":"2026-03-03T10:00:00Z"},
          {"Id":"5","Type":"Movie","ProductionYear":1987,"DateCreated":"2026-03-03T10:00:00.001Z"},
          {"Id":"6","Type":"Movie","ProductionYear":2026,"DateCreated":"2026-03-03T11:00:00+02:00"},
          {"Id":"7","Type":"Movie","PremiereDate":"2027-01-01T00:00:00Z","DateModified":"2027-03-01T00:00:00Z"},
          {"Id":"8","Type":"Episode","SeriesId":"other","IndexNumber":1,"DateCreated":"unknown"}
        ]
        """
    let items = try JSONDecoder().decode([Jellyfin.Item].self, from: Data(json.utf8)).map { $0.film(account) }
    let metadata = TitleMetadata(genres: [], people: [], rating: nil, year: nil, logo: nil,
        added: "2025-12-01T00:00:00Z", alias: nil)
    let catalogue = Catalogue(items)
    #expect(catalogue.recentlyAdded.map(\.itemID) == ["sea", "5", "lake", "6"])
    #expect(catalogue.movies.count == 3 && catalogue.shows.count == 3)
    #expect(catalogue.title(for: items[2])?.suggested.itemID == "1")
    #expect(catalogue.following(items[0])?.itemID == "2")
    for fields in [[:], [account.mediaID("sea"): metadata, account.mediaID("5"): metadata]] {
        let home = LibraryDiscovery(catalogue: catalogue, films: items, metadata: fields, scoped: true)
        #expect(home.shows.map(\.itemID) == ["sea", "lake"])
        #expect(home.movies.map(\.itemID) == ["5", "6"])
        #expect(home.episodes.map(\.itemID) == ["2", "4", "3", "1"])
    }
}

@Test func recentAdditionsKeepIndependentLimitsAndStableTies() {
    let movies = (1...25).map { number in
        var movie = entry("a/movie\(number)")
        movie.added = "2026-01-02"
        return movie
    }
    var earlier = entry("a/1", episode: "S1 E1")
    earlier.added = "2026-01-01"
    var later = entry("b/1", episode: "S1 E1")
    later.added = "2026-01-03"
    let items = [earlier, later] + movies.reversed()
    let catalogue = Catalogue(items)
    let home = LibraryDiscovery(catalogue: catalogue, films: items, scoped: true)
    #expect(catalogue.recentlyAdded.count == 24)
    #expect(home.movies.map(\.artwork) == Array(movies.prefix(18)))
    #expect(home.shows.map(\.artwork) == [later, earlier])
    #expect(home.episodes == [later, earlier])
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

@Test func incompleteServerSegmentDoesNotHideTheIntroAndCredits() throws {
    let payload = Data("""
        {"Items":[{"Type":"Intro","StartTicks":10000000,"EndTicks":50000000},
                  {"Type":"Recap","StartTicks":0},null,
                  {"Type":"Outro","StartTicks":560000000,"EndTicks":600000000}]}
        """.utf8)
    let markers = try Jellyfin.decodeSegments(payload, item: "episode")
    #expect(markers.map(\.kind) == ["Intro", "Outro"])
    #expect(MediaSegment.playbackMarkers(markers, scenes: nil, duration: 60) == markers)
    #expect(throws: DecodingError.self) { try Jellyfin.decodeSegments(Data("{}".utf8), item: "episode") }
}

@Test func namedChaptersRequireBoundariesAndFinalCredits() throws {
    func markers(_ closing: String, extra: Bool) throws -> [MediaSegment] {
        let data = Data("""
            {"Chapters":[{"StartPositionTicks":10000000,"Name":" Vorspann "},
                         {"StartPositionTicks":50000000,"Name":"Die Fähre"},
                         {"StartPositionTicks":540000000,"Name":"\(closing)"}
                         \(extra ? #",{"StartPositionTicks":580000000,"Name":"Nachspiel"}"# : "")]}
            """.utf8)
        let scenes = try Scenes(data: data, item: "episode", source: "file", duration: 60, useChapters: true)
        return MediaSegment.playbackMarkers([], scenes: scenes, duration: 60)
    }
    for title in ["ABSPANN", "Outro"] {
        let both = try markers(title, extra: false)
        #expect(both.contains { $0.kind == "Intro" && $0.end == 5 })
        #expect(both.contains { $0.isFinalCredits(duration: 60) })
        #expect(try markers(title, extra: true).map(\.kind) == ["Intro"])
    }
    #expect(try markers("Vor dem Abspann", extra: false).map(\.kind) == ["Intro"])
}

@Test func jellyfinRejectsRecapsForOtherEpisodes() throws {
    let payload = Data("""
        {"Items":[{"ItemId":"previous","Type":"Recap","StartTicks":0,"EndTicks":50000000},
                  {"ItemId":null,"Type":"Recap","StartTicks":0,"EndTicks":40000000},
                  {"ItemId":"current","Type":"Intro","StartTicks":120000000,"EndTicks":250000000}]}
        """.utf8)
    #expect(try Jellyfin.decodeSegments(payload, item: "current").map(\.kind) == ["Intro"])
    #expect(try Jellyfin.decodeSegments(payload, item: "previous").map(\.kind) == ["Recap"])
}

@Test func olderIntroSkipperUsesSecondsAndCannotInferARecap() throws {
    let payload = Data("""
        {"Introduction":{"EpisodeId":"episode","IntroStart":0.5,"IntroEnd":6.25},
         "Recap":{"EpisodeId":"episode","IntroStart":0,"IntroEnd":0.5},
         "Credits":{"EpisodeId":"episode","IntroStart":52,"IntroEnd":60}}
        """.utf8)
    let markers = try Jellyfin.mergeIntroSkipper(payload, item: "episode", duration: 60,
        missing: ["Intro", "Outro"], existing: [])
    #expect(markers.map(\.kind) == ["Intro", "Outro"])
    #expect(markers.map(\.end) == [6.25, 60])
}

@Test func introSkipperKeepsValidTimingsBesideMalformedRanges() throws {
    func merge(_ json: String) throws -> [MediaSegment] {
        try Jellyfin.mergeIntroSkipper(Data(json.utf8), item: "episode", duration: 60,
            missing: ["Intro", "Outro"], existing: [])
    }

    let intro = try merge("""
        {"Introduction":{"EpisodeId":"episode","Start":1,"End":5},
         "Credits":{"Start":55,"End":60}}
        """)
    #expect(intro == [MediaSegment(kind: "Intro", startTicks: 10_000_000, endTicks: 50_000_000)])

    let credits = try merge("""
        {"Introduction":{"EpisodeId":"episode","Start":"unknown","End":5},
         "Credits":{"EpisodeId":"episode","IntroStart":55,"IntroEnd":60}}
        """)
    #expect(credits == [MediaSegment(kind: "Outro", startTicks: 550_000_000, endTicks: 600_000_000)])
    #expect(try merge(#"{"Introduction":false,"Credits":[]}"#).isEmpty)
    #expect(throws: DecodingError.self) { try merge("[]") }
}

@Test func jellyfinPluginOnlyFillsMissingRangesOnTheSameEpisode() throws {
    let payload = Data("""
        {"Introduction":{"EpisodeId":"12345678-1234-1234-1234-1234567890ab","Start":1.25,"End":7.5},
         "Credits":{"EpisodeId":"12345678-1234-1234-1234-1234567890ab","Start":47,"End":55}}
        """.utf8)
    func merge(_ existing: [MediaSegment] = [], missing: Set<String> = ["Intro", "Outro"],
        item: String = "123456781234123412341234567890AB", duration: Double = 60) throws -> [MediaSegment] {
        try Jellyfin.mergeIntroSkipper(payload, item: item, duration: duration, missing: missing, existing: existing)
    }
    let intro = MediaSegment(kind: "Intro", startTicks: 12_500_000, endTicks: 75_000_000)
    let credits = MediaSegment(kind: "Outro", startTicks: 470_000_000, endTicks: 550_000_000)
    #expect(try merge() == [intro, credits])
    #expect(try merge(missing: ["Intro"]) == [intro])
    #expect(try merge(item: "different").isEmpty)
    #expect(try merge(duration: 5).isEmpty)
    let recap = MediaSegment(kind: "Recap", startTicks: 0, endTicks: 30_000_000)
    let native = MediaSegment(kind: "Outro", startTicks: 540_000_000, endTicks: 600_000_000)
    #expect(try merge([recap, native]) == [recap, native])
    #expect(TVEpisodeAction.resolve(marker: credits, position: 50, duration: 60, hasNext: true, controls: false) == .skip(credits))
}

@Test func introSkipWaitsForPlaybackAndOnlyRunsOnce() {
    let intro = MediaSegment(kind: "Intro", startTicks: 10_000_000, endTicks: 50_000_000)
    var skip = SegmentSkips()
    #expect(skip.automaticTarget(for: intro, at: 0, duration: 60, playing: true, seeking: false) == nil)
    #expect(skip.automaticTarget(for: intro, at: 1, duration: 60, playing: false, seeking: false) == nil)
    #expect(skip.automaticTarget(for: intro, at: 2, duration: 60, playing: true, seeking: true) == nil)
    #expect(skip.automaticTarget(for: intro, at: 3, duration: 60, playing: true, seeking: false) == 5)
    // An imprecise seek or an intentional rewind must not jump again.
    #expect(skip.automaticTarget(for: intro, at: 4.99, duration: 60, playing: true, seeking: false) == nil)
    #expect(skip.automaticTarget(for: intro, at: 1, duration: 60, playing: true, seeking: false) == nil)
    #expect(intro.contains(1, duration: 60))
    var manual = SegmentSkips()
    manual.recordSkip(intro)
    #expect(manual.automaticTarget(for: intro, at: 1, duration: 60, playing: true, seeking: false) == nil)
}

@Test func autoSkipNeverAppliesToPreviewsOrSkipsTheEpisode() {
    var skip = SegmentSkips()
    for kind in ["Preview", "Unknown"] {
        let marker = MediaSegment(kind: kind, startTicks: 0, endTicks: 50_000_000)
        #expect(skip.automaticTarget(for: marker, at: 2, duration: 60, playing: true, seeking: false) == nil)
    }
    let intro = MediaSegment(kind: "Intro", startTicks: 0, endTicks: 50_000_000)
    for duration: Double in [0, 4.9, 5, .nan, .infinity] {
        #expect(skip.automaticTarget(for: intro, at: 2, duration: duration, playing: true, seeking: false) == nil)
    }
    #expect(skip.automaticTarget(for: intro, at: 5, duration: 60, playing: true, seeking: false) == nil)
    #expect(skip.automaticTarget(for: intro, at: 0, duration: 60, playing: true, seeking: false) == 5)
}

@Test func introChaptersNeedAnUnambiguousEndAndMatchingTimeline() throws {
    func chapters(_ name: String, matching: Bool = true) throws -> Scenes {
        let metadata = """
            {"Chapters":[{"StartPositionTicks":200000000,"Name":"Intro"},
                         {"StartPositionTicks":100000000,"Name":"Part One"},
                         {"StartPositionTicks":20000000,"Name":"\(name)"}]}
            """
        return try Scenes(data: Data(metadata.utf8), item: "episode", source: "file", duration: 60, useChapters: matching)
    }
    let expected = MediaSegment(kind: "Intro", startTicks: 20_000_000, endTicks: 100_000_000)
    let scenes = try chapters(" Opening Credits ")
    #expect(MediaSegment.playbackMarkers([], scenes: scenes, duration: 60) == [expected])
    #expect(try MediaSegment.playbackMarkers([], scenes: chapters("INTRO"), duration: 60) == [expected])
    #expect(try MediaSegment.playbackMarkers([], scenes: chapters("Introduction"), duration: 60).isEmpty)
    #expect(try MediaSegment.playbackMarkers([], scenes: chapters("Intro", matching: false), duration: 60).isEmpty)
    #expect(MediaSegment.playbackMarkers([], scenes: nil, duration: 60).isEmpty)
    let explicit = MediaSegment(kind: "Intro", startTicks: 0, endTicks: 15_000_000)
    let recap = MediaSegment(kind: "Recap", startTicks: 0, endTicks: 90_000_000)
    #expect(MediaSegment.playbackMarkers([explicit], scenes: scenes, duration: 60) == [explicit])
    #expect(MediaSegment.playbackMarkers([recap], scenes: scenes, duration: 60) == [recap])
}

@Test func tvEpisodeActionsPreserveGapsAndExtraScenes() {
    func action(_ marker: MediaSegment?, _ time: Double, next: Bool = true, controls: Bool = false) -> TVEpisodeAction? {
        TVEpisodeAction.resolve(marker: marker, position: time, duration: 90, hasNext: next, controls: controls)
    }
    let recap = MediaSegment(kind: "Recap", startTicks: 0, endTicks: 120_000_000)
    let intro = MediaSegment(kind: "Intro", startTicks: 170_000_000, endTicks: 290_000_000)
    let middle = MediaSegment(kind: "Outro", startTicks: 640_000_000, endTicks: 730_000_000)
    let credits = MediaSegment(kind: "Outro", startTicks: 560_000_000, endTicks: 900_000_000)
    #expect(action(recap, 0, next: false) == .skip(recap))
    #expect(action(recap, 12) == nil)
    #expect(action(intro, 15) == nil)
    #expect(action(intro, 17) == .skip(intro))
    #expect(action(middle, 69, controls: true) == .skip(middle))
    #expect(action(middle, 73) == nil)
    #expect(action(credits, 56) == .next(credits))
    #expect(action(credits, 88, next: false) == .skip(credits))
    #expect(action(credits, 88, next: false, controls: true) == .skip(credits))
    #expect(action(credits, 90, controls: true) == nil)
    #expect(action(MediaSegment(kind: "Outro", startTicks: 0, endTicks: 900_000_000), 40) == nil)
}

@Test func tvEpisodeFallbackIsManualAndBounded() {
    func action(_ time: Double, _ controls: Bool, duration: Double = 90, next: Bool = true) -> TVEpisodeAction? {
        TVEpisodeAction.resolve(marker: nil, position: time, duration: duration, hasNext: next, controls: controls)
    }
    #expect(action(59.99, true) == nil)
    #expect(action(60, true) == .next(nil))
    #expect(action(89, false) == nil)
    #expect(action(89, true, next: false) == nil)
    #expect(action(29, true, duration: 30) == nil)
    #expect(action(89, true, duration: .nan) == nil)
}

@Test func autoplayHonoursCreditsBoundariesAndMode() {
    let credits = MediaSegment(kind: "Outro", startTicks: 100_000_000, endTicks: 600_000_000)
    func counts(_ mode: SkipMode, _ position: Double, duration: Double = 60, rate: Double = 1) -> Bool {
        ViewingRun.countsDuringCredits(credits, mode: mode, duration: duration, position: position, rate: rate, seconds: 5)
    }
    #expect(!counts(.automatic, 9.9))
    #expect(counts(.automatic, 10))
    #expect(!counts(.manual, 10))
    #expect(counts(.manual, 55))
    #expect(counts(.manual, 50, rate: 2))
    #expect(!counts(.manual, 51, rate: 0.5))
    #expect(!counts(.off, 59))
    #expect(!counts(.automatic, 58, duration: 61))
    #expect(counts(.automatic, 58, duration: 60.0008))
    #expect(!counts(.automatic, 58, duration: 60.001))
    #expect(!counts(.automatic, 58, duration: 60.002))
    let fractional = MediaSegment(kind: "Outro", startTicks: 150_000_000, endTicks: 640_010_000)
    #expect(fractional.isFinalCredits(duration: 64.0019))
    #expect(!fractional.isFinalCredits(duration: 64.002))
    #expect(TVEpisodeAction.resolve(marker: credits, position: 58, duration: 60.0008, hasNext: true, controls: false) == .next(credits))
    #expect(!counts(.automatic, 60))
    let whole = MediaSegment(kind: "Outro", startTicks: 0, endTicks: 600_000_000)
    #expect(!ViewingRun.countsDuringCredits(
        whole, mode: .automatic, duration: 60, position: 0, rate: 1, seconds: 5))
    var skips = SegmentSkips()
    #expect(skips.automaticTarget(for: whole, at: 0, duration: 60, playing: true, seeking: false) == nil)
}

@Test func fullEpisodeCreditsCannotSkipTheRecordingAtMillisecondPrecision() {
    let whole = MediaSegment(kind: "Outro", startTicks: 0, endTicks: 600_000_000)
    for duration in [60.0, 60.0008] {
        var skips = SegmentSkips()
        #expect(MediaSegment.playbackMarkers([whole], scenes: nil, duration: duration).isEmpty)
        #expect(skips.automaticTarget(for: whole, at: 0, duration: duration, playing: true, seeking: false) == nil)
        #expect(TVEpisodeAction.resolve(
            marker: whole, position: 0, duration: duration, hasNext: false, controls: false) == nil)
    }
    // A real gap after a marker must stay available for the extra scene.
    #expect(!whole.isFinalCredits(duration: 61))
    #expect(TVEpisodeAction.resolve(
        marker: whole, position: 58, duration: 61, hasNext: true, controls: false) == .skip(whole))
}

@Test func countdownSurvivesEndCardAndRespectsSleepAndCheckIn() {
    var run = ViewingRun()
    #expect(run.shouldStop(limit: 0, endOfItem: true))
    #expect(run.shouldStop(limit: 1, endOfItem: false))
    #expect(!run.shouldStop(limit: 0, endOfItem: false))
    for _ in 0..<4 { #expect(run.tick(seconds: 5) == false) }
    #expect(run.remaining == 1)
    #expect(run.tick(seconds: 5) == true)
    run.advance(automatic: true)
    #expect(run.remaining == nil)
    #expect(!run.needsConfirmation(after: 3))
    #expect(run.shouldStop(limit: 2, endOfItem: false))
    run.advance(automatic: true)
    #expect(run.needsConfirmation(after: 3))
    #expect(!run.needsConfirmation(after: 0))
    run.interacted()
    #expect(!run.needsConfirmation(after: 3))
    #expect(run.shouldStop(limit: 3, endOfItem: false))
    run.cancel()
    for _ in 0..<6 { #expect(run.tick(seconds: 5) == false) }
    run.advance(automatic: false)
    #expect(!run.cancelled)
    #expect(run.tick(seconds: 10) == false)
    #expect(run.remaining == 9)
    run.resetClock()
    #expect(run.remaining == nil)
}

@Test func modesMigrateAndSkipsConsumeOnlyTheirOwnMarker() throws {
    let name = "test.kater.modes.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    defaults.set(true, forKey: "playback.skipIntros")
    #expect(SkipMode.mode(for: "Intro", defaults: defaults) == .automatic)
    defaults.set("off", forKey: "playback.introMode")
    defaults.set("automatic", forKey: "playback.recapMode")
    #expect(SkipMode.mode(for: "Intro", defaults: defaults) == .off)
    #expect(SkipMode.mode(for: "Recap", defaults: defaults) == .automatic)
    #expect(SkipMode.mode(for: "Outro", defaults: defaults) == .manual)
    var skips = SegmentSkips()
    for kind in ["Recap", "Intro", "Outro"] {
        let marker = MediaSegment(kind: kind, startTicks: 0, endTicks: 30_000_000)
        #expect(skips.automaticTarget(for: marker, at: 1, duration: 10, playing: true, seeking: false) == 3)
        #expect(skips.automaticTarget(for: marker, at: 2, duration: 10, playing: true, seeking: false) == nil)
    }
}

@Test func queueIsOrderedDistinctAndScopedToTheConnection() {
    let account = UUID()
    let a = entry(account.uuidString + "/1")
    let b = entry(account.uuidString + "/2", episode: "S1 E1")
    let c = entry(account.uuidString + "/3", episode: "S1 E2")
    var queue = PlaybackQueue()
    for film in [a, b, c, a] { queue.add(film) }
    #expect(queue.items == [a, b, c])
    queue.add(c, next: true)
    #expect(queue.items == [c, a, b])
    queue.move(c.id, by: -1)
    #expect(queue.first(for: account) == c)
    #expect(queue.first(for: UUID()) == nil)
    queue.move(a.id, by: 1)
    #expect(queue.items == [c, b, a])
    queue.shuffle()
    #expect(Set(queue.items) == [a, b, c])
    queue.remove(b.id)
    #expect(Set(queue.items) == [a, c])
    queue.clear()
    #expect(queue.items.isEmpty)
}

@Test func resumeRequiresAnOldTimestampAndFinishTimeRespectsSpeed() {
    let now = Date(timeIntervalSince1970: 3600)
    #expect(ViewingRun.resume(at: 120, after: 899) == 120)
    #expect(ViewingRun.resume(at: 120, after: 900) == 110)
    #expect(ViewingRun.resume(at: 120, lastPlayed: nil, now: now) == 120)
    #expect(ViewingRun.resume(at: 120, lastPlayed: "unknown", now: now) == 120)
    #expect(ViewingRun.resume(at: 120, lastPlayed: "1970-01-01T00:45:01Z", now: now) == 120)
    #expect(ViewingRun.resume(at: 120, lastPlayed: "1970-01-01T00:45:00.0000000Z", now: now) == 110)
    #expect(ViewingRun.resume(at: 5, lastPlayed: "1970-01-01T00:20:00Z", now: now) == 0)
    #expect(ViewingRun.secondsLeft(duration: 100, position: 40, rate: 1.5) == 40)
    #expect(ViewingRun.secondsLeft(duration: 100, position: 40, rate: 0) == nil)
    #expect(ViewingRun.secondsLeft(duration: .infinity, position: 40, rate: 1) == nil)
}

@Test func episodeSpoilersAndPrivateViewingChoices() throws {
    var film = entry("a/1", episode: "S1 E1", position: 100)
    film.stillID = "spoiler"
    let fallback = Film(id: "a/2", itemID: "2", title: "Test", series: "Series", seriesID: "tv",
        episode: "S1 E2", overview: "", position: 0, duration: 300, imageID: "2", year: nil)
    #expect(fallback.usesEpisodePoster)
    #expect(!ArtworkKey.images(for: fallback, cinematic: true, hideSpoilers: true).contains { $0.id == "2" })
    #expect(film.unwatchedEpisode)
    #expect(!entry("a/movie").unwatchedEpisode)
    #expect(!ArtworkKey.images(for: film, cinematic: true, hideSpoilers: true).contains { $0.id == "spoiler" })
    var shelf = Shelf()
    shelf.films = [film]
    shelf.dismissedTitles = [film.titleItemID]
    func ticket(_ source: String, _ index: Int) -> Ticket {
        Ticket(item: film, url: URL(fileURLWithPath: "/sample"), session: "", mediaSource: source,
            route: .direct, audio: [], captions: [], audioIndex: nil, captionIndex: index)
    }
    shelf.setSubtitleDelay(-800, for: ticket("A", 3))
    shelf.setSubtitleDelay(500, for: ticket("B", 3))
    var restored = try JSONDecoder().decode(Shelf.self, from: JSONEncoder().encode(shelf))
    #expect(restored.dismissedTitles == ["tv"])
    #expect(restored.films.first?.position == 100)
    #expect(restored.subtitleDelay(for: ticket("A", 3)) == -800)
    #expect(restored.subtitleDelay(for: ticket("A", 4)) == 0)
    #expect(restored.subtitleDelay(for: ticket("B", 3)) == 500)
    restored.setSubtitleDelay(0, for: ticket("A", 3))
    #expect(restored.subtitleDelay(for: ticket("A", 3)) == 0)
    #expect(restored.subtitleDelay(for: ticket("B", 3)) == 500)
    film.setWatched(true)
    #expect(!film.unwatchedEpisode)
    #expect(ArtworkKey.images(for: film, cinematic: true, hideSpoilers: true).contains { $0.id == "spoiler" })
}

@Test func mixedRowsDoNotRepeatEveryEpisodeForASeriesHit() async throws {
    let episodes = [entry("a/Arrival", episode: "S1 E1"), entry("a/River", episode: "S1 E2")]
    let search = LibraryDiscovery(catalogue: Catalogue(episodes), films: episodes)
    let mixed = try await search.search("North Lake", scope: .all, groupSeries: true)
    #expect(mixed.titles.count == 1 && mixed.episodes.isEmpty)
    #expect(try await search.search("arrival", scope: .all, groupSeries: true).episodes == [episodes[0]])
    #expect(try await search.search("S1 E2", scope: .all, groupSeries: true).episodes == [episodes[1]])
    #expect(try await search.search("North Lake", scope: .episodes, groupSeries: true).episodes == episodes)
    #expect(try await search.search("North Lake", scope: .all).episodes == episodes)
}

@Test func compactEpisodeIndexPreservesSourceAndBreaksDateTiesByID() {
    let episodes = (1...25).map { n in
        var item = entry("library/part/\(n)", episode: "S1 E\(n)", seriesID: "🌙/Nacht")
        item.added = "2026-01-02T03:04:05Z"
        return item
    }
    let alternate = entry("other/part/1", episode: "S1 E1", seriesID: "🌙/Nacht")
    let items = [alternate] + episodes.reversed()
    let catalogue = Catalogue(items, nextIDs: [episodes[4].id, alternate.id])
    #expect(catalogue.shows.count == 2)
    #expect(catalogue.nextUp == [episodes[4], alternate])
    #expect(catalogue.title(for: episodes[3])?.artwork.scopedTitleID == "library/🌙/Nacht")
    #expect(catalogue.recentEpisodes.map(\.id) == Array(episodes.map(\.id).sorted().prefix(18)))
}
