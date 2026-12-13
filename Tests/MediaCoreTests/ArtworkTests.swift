import Foundation
import ImageIO
import Testing

@testable import MediaCore

private actor ImageSource {
    var count = 0

    func read(_ key: ArtworkKey) async throws -> Data {
        count += 1
        if key.backdrop { throw PlaybackIssue.missing }
        try await Task.sleep(for: .milliseconds(50))
        return try Data(contentsOf: Self.url)
    }

    static let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appending(path: "Config/Mobile.xcassets/AppIcon.appiconset/Icon.png")
}

@Test @MainActor func artworkCoalescesDecodesAndInvalidates() async throws {
    let source = ImageSource()
    let store = ArtworkStore { try await source.read($0) }
    let poster = ArtworkKey("movie", tag: "v1", width: 120)
    let missing = ArtworkKey("movie", tag: "missing", backdrop: true)
    async let first = store.image([missing, poster])
    async let second = store.image([missing, poster])
    let (a, b) = await (first, second)
    let result = try #require(a)
    #expect(result.width <= 180)
    #expect(result === b)
    #expect(store.cached(poster) === result)
    let reused = await store.image([missing, poster])
    #expect(reused === result)
    #expect(await source.count == 2)
    let changed = ArtworkKey("movie", tag: "v2", width: 120)
    #expect(store.cached(changed) == nil)
    _ = await store.image([changed])
    #expect(await source.count == 3)
    store.close()
    #expect(store.cached(poster) == nil)
    let afterClose = await store.image([poster])
    #expect(afterClose == nil)
}

@Test @MainActor func artworkRestoreAvoidsNetwork() async throws {
    let source = ImageSource()
    let data = try Data(contentsOf: ImageSource.url)
    let key = ArtworkKey("saved", tag: "v1", width: 480)
    let store = ArtworkStore(restore: Task { [key: data] }) { try await source.read($0) }
    let image = await store.image([key])
    #expect(image != nil)
    #expect(await source.count == 0)
    store.close()
}

@Test func artworkUsesEpisodeThenSeriesAndRespectsChanges() {
    var film = Film(
        id: "a/e", itemID: "e", title: "Test", series: "Series", seriesID: "s",
        episode: "S1 E1", overview: "", position: 0, duration: 60, imageID: "s", year: 2026,
        stillID: "e", backdropID: "s", imageTag: "cover", stillTag: "episode", backdropTag: "banner")
    let banner = ArtworkKey.images(for: film, cinematic: true)
    #expect(banner.map(\.tag) == ["banner", "episode", "cover"])
    #expect(banner.last?.preview == ArtworkKey.images(for: film).first)
    film.imageTag = "replacement"
    #expect(banner.last?.preview != ArtworkKey.images(for: film).first)
    #expect(ArtworkKey.images(for: film, still: true).first?.id == "e")
}
