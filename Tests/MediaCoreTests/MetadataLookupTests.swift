import Foundation
@testable import MediaCore
import Testing

private actor MetadataFixture {
    var searches = 0
    func send(_ request: URLRequest) throws -> Data {
        searches += 1
        let url = try #require(request.url)
        #expect(url.scheme == "https" && url.host() == "api.themoviedb.org")
        #expect(request.httpMethod == "GET" && request.httpBody == nil)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer fixture-token")
        #expect(!url.absoluteString.contains("fixture-token") && !url.absoluteString.contains("Private"))
        let values = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(Set(values.map(\.name)) == Set(["language", "include_adult", "query"]))
        #expect(values.first { $0.name == "query" }?.value == "A + B & C")
        #expect(values.first { $0.name == "language" }?.value == "fr-FR")
        #expect(values.first { $0.name == "include_adult" }?.value == "false")
        if url.path == "/3/search/tv" {
            return Data(#"{"results":[{"id":10,"name":"Series","first_air_date":"2011-03-12"}]}"#.utf8)
        }
        #expect(url.path == "/3/search/movie")
        return Data(#"""
        {"results":[
          {"id":11,"title":"First","release_date":"2019-01-02","vote_average":7.4,"vote_count":3},
          {"id":11,"title":"Duplicate"},
          {"id":12,"title":"Second","release_date":"2001-02-03","overview":"Stored offline","vote_count":0,"vote_average":0},
          {"id":13,"title":"Filtered","adult":true}]}
        """#.utf8)
    }
}

@Test func tmdbFolderOptInReviewAndOfflinePrecedence() async throws {
    let root = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
    let folder = root.appending(component: "Private")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try Data("one".utf8).write(to: root.appending(component: "Film.mp4"))
    try Data("two".utf8).write(to: folder.appending(component: "Private.S01E01.mkv"))
    let source = try LocalFileSource(root: root)
    var index = try await FileIndex().rebuilding(from: source)
    let film = try #require(index.videos.first { $0.series == nil })
    let other = try #require(index.videos.first { $0.series != nil })
    let fixture = MetadataFixture()
    let client = try TMDB(token: "fixture-token") { try await fixture.send($0) }
    func run(_ video: FileIndex.Video, _ current: FileIndex, name: String = "A + B & C") async throws -> [TMDB.Match] {
        try await client.search(video, in: current, query: name, language: "fr-FR", kind: video.series == nil ? .movie : .tv)
    }
    await #expect(throws: PlaybackIssue.rejected) { try await run(film, index) }
    index.permitLookup(true, folder: film.folder)
    await #expect(throws: PlaybackIssue.rejected) { try await run(other, index) }
    await #expect(throws: PlaybackIssue.invalidData) { try await run(film, index, name: "/Private/video.mp4") }
    #expect(await fixture.searches == 0)
    let hits = try await run(film, index)
    #expect(index.choices[film.id]?.match == nil)
    try #require(hits.map(\.id) == [11, 12])
    #expect(hits[0].rating?.source == .tmdb && hits[0].rating?.value == 7.4 && hits[1].rating == nil)
    index.choices[film.id, default: .init()].match = hits[1]
    index.permitLookup(false, folder: film.folder)
    let data = try PropertyListEncoder().encode(index)
    var offline = try await PropertyListDecoder().decode(FileIndex.self, from: data).rebuilding(from: source)
    let saved = try #require(offline.choices[film.id])
    #expect(film.displayTitle(saved) == "Second" && saved.match?.overview == "Stored offline")
    offline.choices[film.id]?.correctedTitle = "Hand-picked"
    #expect(film.displayTitle(try #require(offline.choices[film.id])) == "Hand-picked")
    await #expect(throws: PlaybackIssue.rejected) { try await run(film, offline) }
    offline.permitLookup(true, folder: other.folder)
    let series = try await run(other, offline)
    #expect(series.first?.title == "Series" && series.first?.year == 2011)
    try Data(#"<movie><title>From file</title><uniqueid type="tmdb">14</uniqueid></movie>"#.utf8)
        .write(to: root.appending(component: "Film.nfo"))
    let rebuilt = try await offline.rebuilding(from: source)
    let updated = try #require(rebuilt.videos.first { $0.id == film.id })
    #expect(!rebuilt.allowsIdentification(updated) && updated.title == "From file" && rebuilt.choices[film.id]?.match == nil)
    #expect(await fixture.searches == 2)
}

@Test func namedRatingsValidateScaleAndRetainLibraryScore() async throws {
    let root = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try Data("film".utf8).write(to: root.appending(component: "Film.mkv"))
    try Data(#"""
    <movie><ratings>
      <rating name="imdb" max="10"><value>7.1</value></rating>
      <rating name="tmdb" max="10"><value>8</value></rating>
      <rating name="tomatometerallcritics" max="100"><value>87</value></rating>
      <rating name="imdb" max="10"><value>1.5</value></rating>
      <rating name="tomatometerallaudience" max="10"><value>99</value></rating>
      <rating name="unknown" max="10"><value>9</value></rating>
    </ratings></movie>
    """#.utf8).write(to: root.appending(component: "Film.nfo"))
    let index = try await FileIndex().rebuilding(from: LocalFileSource(root: root))
    let scores = try #require(index.videos.first?.ratings)
    #expect(scores.map(\.source) == [.imdb, .tmdb, .critics])
    #expect(scores.map(\.scale) == [10, 10, 100])
    #expect(scores.map(\.value) == [7.1, 8, 87])
    #expect(LibraryScore.plex("imdb://image.rating", value: 7, audience: true)?.source == .imdb)
    #expect(LibraryScore.plex("rottentomatoes://image.rating.ripe", value: 8.1, audience: false)?.source == .critics)
    #expect(LibraryScore.plex("https://untrusted.example", value: 2, audience: false) == nil)
    #expect(LibraryScore.library(7.4)?.source == .library)
    #expect(LibraryScore.library(.nan) == nil && LibraryScore.library(12) == nil)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["PLAYER_STORAGE_FIXTURES"] == "1"))
func tmdbDeviceCredentialCanBeRemoved() async throws {
    let vault = Vault(service: "cloud.kater.player.check-" + UUID().uuidString)
    try await vault.saveTMDBToken("fixture")
    #expect(try await vault.tmdbToken() == "fixture")
    try await vault.saveTMDBToken("replacement")
    #expect(try await vault.tmdbToken() == "replacement")
    #expect(try await vault.connectionIDs().isEmpty)
    try await vault.saveTMDBToken(nil)
    #expect(try await vault.tmdbToken() == nil)
}

@Test func tmdbCacheAgeSurvivesEditsAndRoundTrips() throws {
    let now = Date()
    let end = now.addingTimeInterval(180 * 86400)
    let hit = TMDB.Match(id: 1, kind: .movie, title: "Test", year: nil, overview: nil,
                         language: "en", rating: nil, fetchedAt: now)
    #expect(hit.valid(at: end.addingTimeInterval(-1)))
    #expect(!hit.valid(at: end))
    #expect(!hit.valid(at: now.addingTimeInterval(-1)))
    var index = FileIndex()
    index.choices["id", default: .init()].match = hit
    index.choices["id"]?.seconds = 87
    index.choices["id"]?.favourite = true
    index.choices["id"]?.correctedTitle = "My edit"
    let bytes = try PropertyListEncoder().encode(index)
    var copy = try PropertyListDecoder().decode(FileIndex.self, from: bytes)
    #expect(copy.choices["id"]?.match?.fetchedAt == now)
    let expired = copy.removeTMDBMatches(at: end)
    #expect(expired)
    #expect(!copy.hasTMDBMatches)
    let repeated = copy.removeTMDBMatches(at: now)
    #expect(!repeated)
    #expect(copy.choices["id"]?.correctedTitle == "My edit")
    #expect(copy.choices["id"]?.seconds == 87 && copy.choices["id"]?.favourite == true)
    let cleared = index.removeTMDBMatches(all: true)
    #expect(cleared)
    #expect(!index.hasTMDBMatches)
}

@Test func tmdbLegacyMatchesAreNotRenewedOnUpgrade() throws {
    let data = Data(#"{"favourite":true,"seconds":84,"match":{"id":12,"title":"Legacy","kind":"movie","language":"en"}}"#.utf8)
    let choice = try JSONDecoder().decode(FileIndex.Choices.self, from: data)
    #expect(choice.match == nil && choice.favourite && choice.seconds == 84)
    let encoded = try JSONEncoder().encode(choice)
    #expect(!String(decoding: encoded, as: UTF8.self).contains("Legacy"))
    var index = FileIndex()
    index.choices["old"] = choice
    let removedLegacy = index.removeTMDBMatches()
    #expect(removedLegacy)
    let removedAgain = index.removeTMDBMatches()
    #expect(!removedAgain)
}
