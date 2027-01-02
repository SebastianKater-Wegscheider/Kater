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
        .deletingLastPathComponent().appending(path: "Config/Kater.png")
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

@Test @MainActor func artworkSeparatesIdentifiersAndBoundsThumbnailWidth() async throws {
    let data = try Data(contentsOf: ImageSource.url)
    let store = ArtworkStore { _ in data }
    let key = ArtworkKey("series/episode", tag: "poster", width: .max)
    let other = ArtworkKey("series", tag: "episode/poster", width: .max)
    let image = await store.image([key])
    #expect(image != nil)
    #expect(store.cached(other) == nil)
    #expect(await store.image([ArtworkKey("invalid", width: .min)]) == nil)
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

@Test @MainActor func compactPostersReuseOnlyTheMatchingFullSizeCover() async throws {
    let source = ImageSource()
    let bytes = try Data(contentsOf: ImageSource.url)
    var film = Film(id: "a/e", itemID: "e", title: "Test", series: "Series", seriesID: "s",
                    episode: "S1 E1", overview: "",
                    position: 0, duration: 60, imageID: "e", year: 2026, imageTag: "cover")
    #expect(ArtworkKey.compactPosters(for: film, hideSpoilers: true).isEmpty)
    let key = try #require(ArtworkKey.compactPosters(for: film).first)
    #expect(key.width == 160)
    let original = try #require(ArtworkKey.images(for: film).first)
    let store = ArtworkStore(restore: Task { [original: bytes] }) { try await source.read($0) }
    let poster = try #require(await store.image([key]))
    #expect(max(poster.width, poster.height) <= 240)
    #expect(store.cached(original) == nil)
    #expect(await source.count == 0)
    film.imageTag = "replacement"
    _ = await store.image(ArtworkKey.compactPosters(for: film))
    #expect(await source.count == 1)
    store.close()
}

@Test func buffersKeepNormalDefaultsAndScaleUnderPressure() {
    let mib = 1024 * 1024
    let normal = MediaBudget.normal
    let critical = MediaBudget.critical
    #expect(normal.artworkBytes == 48 * mib && normal.logoBytes == 12 * mib)
    #expect(normal.playbackBytes(live: false, extended: false).ahead == 64 * mib)
    #expect(normal.playbackBytes(live: true, extended: true).behind == 80 * mib)
    for tier in [MediaBudget.warning, .critical] {
        #expect(tier.artworkBytes < normal.artworkBytes && tier.logoBytes < normal.logoBytes)
        #expect(tier.playbackBytes(live: true, extended: true).ahead == 16 * mib)
        #expect(tier.relayBytes(extended: true) < normal.relayBytes(extended: true))
    }
    #expect(critical.playbackBytes(live: false, extended: false).ahead == 32 * mib)
}

@Test @MainActor func criticalPressureReleasesArtworkAndAllowsRecovery() async throws {
    let source = ImageSource()
    let store = ArtworkStore { try await source.read($0) }
    let key = ArtworkKey("test", width: 120)
    async let a = store.image([key])
    async let b = store.image([key])
    _ = await (a, b)
    #expect(store.joined == 1 && store.abandoned == 0)
    #expect(await source.count == 1)
    store.adapt(to: .critical)
    #expect(store.cached(key) == nil)
    store.adapt(to: .normal)
    let recovered = await store.image([key])
    #expect(recovered != nil)
    #expect(await source.count == 2)
    store.close()
}

private actor DelayedArtwork {
    private(set) var started = 0
    private(set) var cancelled = 0
    private var waiting = true
    func release() { waiting = false }
    func load() async throws -> Data {
        started += 1
        let deadline = ContinuousClock.now + .seconds(3)
        do {
            while waiting && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
            try Task.checkCancellation()
        } catch {
            cancelled += 1
            throw error
        }
        return try Data(contentsOf: ImageSource.url)
    }
}

@Test @MainActor func artworkCancellationRequiresTheLastReader() async throws {
    for cancelBoth in [false, true] {
        let source = DelayedArtwork()
        let store = ArtworkStore { _ in try await source.load() }
        defer { store.close() }
        let key = ArtworkKey("shared", width: 120)
        let first = Task { await store.image([key]) != nil }
        let second = Task { await store.image([key]) != nil }
        let deadline = ContinuousClock.now + .seconds(2)
        while ContinuousClock.now < deadline {
            if store.joined == 1, await source.started == 1 { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        try #require(store.joined == 1)
        first.cancel()
        if cancelBoth { second.cancel() } else { await source.release() }
        #expect(await first.value == false)
        #expect(await second.value == !cancelBoth)
        #expect(await source.cancelled == (cancelBoth ? 1 : 0))
        #expect(store.abandoned == (cancelBoth ? 1 : 0))
        await source.release()
        #expect(await store.image([key]) != nil)
        #expect(await source.started == (cancelBoth ? 2 : 1))
    }
}

@Test func artworkFilesBoundStorageAndRejectReplacedBytes() throws {
    let directory = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let secret = Data(repeating: 7, count: 32)
    let disk = try ArtworkFiles(folder: directory, secret: secret, capacity: 400)
    let poster = ArtworkKey("private-title", tag: "v1")
    let next = ArtworkKey("private-title", tag: "v2")
    let data = Data(repeating: 42, count: 100)
    #expect(disk.shouldPreload(poster))
    try disk.write(data, key: poster)
    #expect(!disk.shouldPreload(poster))
    #expect(disk.read(next) == nil)
    #expect(disk.read(ArtworkKey("private-title", tag: "v1", logo: true)) == nil)
    #expect(try ArtworkFiles(folder: directory, secret: secret).read(poster) == data)
    let url = try #require(FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil).first)
    #expect(!url.lastPathComponent.contains("private-title"))
    #expect(try Data(contentsOf: url).range(of: data) == nil)
    try Data("damaged".utf8).write(to: url)
    #expect(disk.read(poster) == nil)
    #expect(disk.shouldPreload(poster))
    for i in 0..<12 { try disk.write(data, key: ArtworkKey(String(i), tag: "tag")) }
    let stored = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
    #expect(try stored.reduce(0) { try $0 + Data(contentsOf: $1).count } <= 400)
    #expect(disk.read(ArtworkKey("11", tag: "tag")) == data)
    #expect(!disk.shouldPreload(ArtworkKey("untagged")))
}

#if os(macOS)
@Test(.enabled(if: ProcessInfo.processInfo.environment["PLAYER_STORAGE_FIXTURES"] == "1")) @MainActor
func artworkSavedPerConnectionSurvivesRestartAndIsRemoved() async throws {
    let fixture = LegacyLibrary()
    defer { fixture.cleanup() }
    let vault = Vault(service: fixture.service)
    let first = try Account(source: .jellyfin, address: "https://example.invalid", secret: "first", userID: "one")
    let second = try Account(source: .jellyfin, address: "https://example.invalid", secret: "second", userID: "two")
    for account in [first, second] { try await vault.save(account, shelf: Shelf()) }
    let key = ArtworkKey("same-id", tag: "version", backdrop: true, width: 1440)
    let data = try Data(contentsOf: ImageSource.url)
    try await vault.saveImage(data, key: key, for: first)
    #expect(try await vault.cachedImage(key, for: second) == nil)
    let restored = ArtworkStore(account: first, vault: Vault(service: fixture.service))
    #expect(await restored.image([key]) != nil)
    restored.close()
    try await vault.remove(connection: first.id)
    let path = URL.cachesDirectory.appending(component: fixture.service).appending(component: first.id.uuidString + ".art.images")
    #expect(!FileManager.default.fileExists(atPath: path.path))
    await #expect(throws: PlaybackIssue.keychain) { try await vault.saveImage(data, key: key, for: first) }
}
#endif
