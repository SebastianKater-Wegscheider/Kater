import Foundation
import Testing

@testable import MediaCore

@Test func presentationKeepsTheOriginalAndExistingProgress() async throws {
    let source = Film(
        id: "server/1", itemID: "1", title: "The Lake", series: nil, seriesID: nil, episode: nil,
        overview: "Ein See.", position: 121, duration: 7200, imageID: nil, year: 2020)
    let metadata = TitleMetadata(
        genres: [], people: [], rating: nil, year: nil, logo: nil, added: nil, alias: "Der See")
    let defaultMode = MediaLanguage(language: "de_AT")
    #expect(defaultMode.language == "de-AT")
    let local = defaultMode.display(source, metadata: metadata)
    #expect(local.title == "Der See")
    #expect(local.id == source.id && local.position == 121 && local.overview == source.overview)
    #expect(source.title == "The Lake")
    let index = LibraryDiscovery(catalogue: Catalogue([local]), films: [local], metadata: ["1": metadata])
    let originalMatch = try await index.search("The Lake", scope: .movies)
    let translatedMatch = try await index.search("der see", scope: .movies)
    #expect(originalMatch.titles.map(\.name) == ["Der See"])
    #expect(translatedMatch.titles.map(\.name) == ["Der See"])
    let originals = MediaLanguage(language: "de", originalTitles: true)
    #expect(originals.display(source, metadata: metadata).title == "The Lake")
    #expect(defaultMode.display(source, metadata: nil).title == "The Lake")
    #expect(MediaLanguage(language: "de\r\nX-Other: value").language == nil)
}

@Test func episodeAndSeriesNamesAreIndependent() throws {
    let episode = Film(
        id: "server/2", itemID: "2", title: "Der Anfang", series: "Winter", seriesID: "1", episode: "S1 E1",
        overview: "Beschreibung", position: 0, duration: 1500, imageID: nil, year: 2011,
        originalTitle: "The Beginning")
    let show = TitleMetadata(
        genres: [], people: [], rating: nil, year: nil, logo: nil, added: nil,
        alias: "Der Winter", originalTitle: "Wintertime")
    let local = MediaLanguage(language: "de").display(episode, metadata: show)
    #expect(local.title == "Der Anfang" && local.name == "Der Winter")
    let originals = MediaLanguage(originalTitles: true).display(episode, metadata: show)
    #expect(originals.title == "The Beginning" && originals.name == "Wintertime")
    #expect(originals.seriesID == local.seriesID && originals.episode == local.episode)
    let encoded = try JSONEncoder().encode(episode)
    #expect(try JSONDecoder().decode(Film.self, from: encoded) == episode)
    #expect(MediaLanguage.first("   ", nil, "Fallback") == "Fallback")
}

@Test func metadataTrimmingRespectsUnicodeAndFallbacks() {
    #expect(MediaLanguage.first("", nil, "\t\n", " Café 🎬 ", "B") == "Café 🎬")
    #expect(MediaLanguage.first("\u{00a0}Water\u{2029}") == "Water")
    #expect(MediaLanguage.first("🌙  Night") == "🌙  Night")
    #expect(MediaLanguage.first("\n", nil, "") == nil)
}
