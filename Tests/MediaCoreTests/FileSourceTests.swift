import Foundation
import Testing

@testable import MediaCore

private let filePort = ProcessInfo.processInfo.environment["KATER_FILE_PORT"]

private struct InterruptedTail: FileSource {
    func info(_ path: String) async throws -> FileEntry { throw PlaybackIssue.unsupported }
    func list(_ path: String) async throws -> [FileEntry] { [] }
    func read(_ path: String, from offset: Int64, count: Int) async throws -> Data { throw PlaybackIssue.unsupported }

    func stream(_ path: String, from offset: Int64, chunkSize: Int,
        receive: @Sendable (Data, Int64) async throws -> Void) async throws -> Int64 {
        if offset == 0 { try await receive(Data([1, 2]), 2) }
        try await receive(Data([3, 4]), 4)
        throw PlaybackIssue.offline
    }
}

private actor Transfer {
    private var cursor: Int64 = 0

    func accept(_ data: Data, next: Int64) throws {
        guard data.count <= 8192, !data.isEmpty, next == cursor + Int64(data.count) else { throw PlaybackIssue.invalidData }
        for (index, byte) in data.enumerated() {
            if byte != UInt8((Int(cursor) + index) % 251) { throw PlaybackIssue.invalidData }
        }
        cursor = next
    }
    var offset: Int64 { cursor }
}

struct FileSourceTests {
    @Test func homeFollowsActualSourceFailures() {
        #expect(DownloadHome(sources: []) == .normal)
        #expect(DownloadHome(sources: [nil, nil]) == .normal)
        #expect(DownloadHome(sources: [.offline, nil]) == .mixed)
        #expect(DownloadHome(sources: [.offline, .rejected]) == .local)
        #expect(DownloadHome(sources: [.offline]) == .local)
        #expect(DownloadHome(sources: [nil, .offline]) == .mixed)
        #expect(DownloadHome(sources: [nil]) == .normal)
    }

    @Test func sessionsKeepCredentialsExplicit() {
        let config = HTTP.session.configuration
        #expect(config.urlCredentialStorage == nil)
        #expect(config.httpCookieStorage == nil)
        #expect(!config.httpShouldSetCookies)
        #expect(config.urlCache == nil)
        let transfer = HTTP.transferSession.configuration
        #expect(transfer.urlCredentialStorage == nil && transfer.urlCache == nil)
        #expect(transfer.timeoutIntervalForRequest == config.timeoutIntervalForRequest)
        #expect(transfer.timeoutIntervalForResource > config.timeoutIntervalForResource)
        let guide = HTTP.guideSession.configuration
        #expect(guide.urlCredentialStorage == nil && guide.httpCookieStorage == nil)
        #expect(guide.urlCache == nil && !guide.httpShouldSetCookies)
        #expect(guide.timeoutIntervalForRequest == 45)
        #expect(guide.timeoutIntervalForResource == 900)
        #expect(config.timeoutIntervalForResource == 60)
    }

    @Test func partialResponseBoundaries() throws {
        let url = try HTTP.address("https://example.invalid/video.mp4")
        func end(_ range: String, count: Int? = nil, length: Int = 4) throws -> Int64 {
            let response = try #require(HTTPURLResponse(url: url, statusCode: 206, httpVersion: nil,
                headerFields: ["Content-Range": range, "Content-Length": String(length)]))
            return try HTTPFileSource.partialEnd(response, offset: 4, count: count)
        }
        #expect(try end("bytes 4-7/8") == 8)
        #expect(try end("bytes 4-7/10", count: 4) == 8)
        #expect(try end("bytes 4-7/*") == 8)
        for value in ["bytes 4-7/10", "bytes 4-7/7", "bytes 4-7/8/9", "bytes 4-7", "bytes 4-7/x",
                      "bytes 4-3/8", "bytes 4-9223372036854775807/*", "bytes 2-7/8"] {
            #expect(throws: PlaybackIssue.invalidData) { try end(value) }
        }
        #expect(throws: PlaybackIssue.invalidData) { try end("bytes 4-7/8", count: 3) }
        #expect(throws: PlaybackIssue.invalidData) { try end("bytes 4-7/8", length: 5) }
    }

    @Test func incompleteTailCannotBecomeACompletedDownload() async throws {
        let base = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let file = base.appending(component: "movie.mp4")
        let writer = DownloadWriter(file: file, size: 4)
        for _ in 0..<2 {
            await #expect(throws: PlaybackIssue.offline) {
                try await writer.run(source: InterruptedTail()) { count in
                    if count == 0 {
                        let other = DownloadWriter(file: file, size: 4)
                        await #expect(throws: POSIXError.self) {
                            try await other.run(source: InterruptedTail()) { _ in }
                        }
                    }
                }
            }
            #expect(await writer.pausedByteCount() == 2)
        }
        let original = base.appending(component: "original.mp4")
        let bytes = Data([1, 2, 5, 6])
        try bytes.write(to: original)
        _ = try await writer.run(source: LocalFileSource(root: original)) { _ in }
        #expect(try Data(contentsOf: file) == bytes)
        let link = base.appending(component: "link.mp4")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: original)
        await #expect(throws: POSIXError.self) {
            try await DownloadWriter(file: link, size: 4).run(source: InterruptedTail()) { _ in }
        }
        #expect(try Data(contentsOf: original) == bytes)
    }

    @Test(.enabled(if: filePort != nil)) func repeatedPagesCannotDuplicateBoxSets() async throws {
        let base = "http://127.0.0.1:\(try #require(filePort))/"
        let good = try Jellyfin(Account(source: .jellyfin, address: base + "paged"))
        let stuck = try Jellyfin(Account(source: .jellyfin, address: base + "repeat"))
        #expect(try await good.boxSets().map(\.id) == ["0", "1"])
        await #expect(throws: PlaybackIssue.invalidData) { try await stuck.boxSets() }
    }

    @Test(.enabled(if: filePort != nil)) func boundedResponses() async throws {
        let base = try HTTP.address("http://127.0.0.1:\(try #require(filePort))/")
        let expected = Data("abcdefgh".utf8)
        for path in ["small", "unknown", "redirect"] {
            #expect(try await HTTP.data(base.appending(path: path), limit: 8) == expected)
            await #expect(throws: PlaybackIssue.invalidData) {
                try await HTTP.data(base.appending(path: path), limit: 7)
            }
        }
        await #expect(throws: PlaybackIssue.invalidData) { try await HTTP.data(base.appending(path: "gzip"), limit: 128) }
        await #expect(throws: PlaybackIssue.rejected) { try await HTTP.data(base.appending(path: "denied"), limit: 1) }
        await #expect(throws: PlaybackIssue.invalidData) { try await HTTP.image(base.appending(path: "small")) }
        await #expect(throws: PlaybackIssue.offline) {
            try await HTTP.data(base.appending(path: "other-origin"), authorization: "fixture")
        }
        #expect(try await HTTP.data(base.appending(path: "empty")).isEmpty)
        #expect(try await HTTP.guide(base.appending(path: "guide"), ids: []).programmes.isEmpty)
        let slow = Task { try await HTTP.data(base.appending(path: "slow")) }
        try await Task.sleep(for: .milliseconds(50))
        slow.cancel()
        await #expect(throws: CancellationError.self) { try await slow.value }
        #expect(try await HTTP.data(base.appending(path: "small")) == expected)
    }

    private func check(_ source: any FileSource, _ path: String) async throws {
        let size = 251 * 2048
        let info = try await source.info(path)
        #expect(!info.directory && info.size == Int64(size))
        for offset in [17, 290_000, 10, size - 5, size] {
            let bytes = try await source.read(path, from: Int64(offset), count: 127)
            #expect(bytes == Data((offset..<min(offset + 127, size)).map { UInt8($0 % 251) }))
        }
        await #expect(throws: PlaybackIssue.invalidData) { try await source.read(path, from: -1, count: 4) }
        await #expect(throws: PlaybackIssue.invalidData) { try await source.read(path, from: 0, count: 10_000_000) }
        let transfer = Transfer()
        let interrupted = Task {
            try await source.stream(path, from: 0, chunkSize: 8192) { data, next in
                try await transfer.accept(data, next: next)
                if next >= 32_768 { throw CancellationError() }
            }
        }
        await #expect(throws: CancellationError.self) { try await interrupted.value }
        let offset = await transfer.offset
        #expect(offset == 32_768)
        let end = try await source.stream(path, from: offset, chunkSize: 8192) { data, next in
            try await transfer.accept(data, next: next)
        }
        #expect(end == Int64(size))
        let cancelled = Task {
            try await Task.sleep(for: .milliseconds(5))
            return try await source.read(path, from: 1, count: 11)
        }
        cancelled.cancel()
        await #expect(throws: CancellationError.self) { try await cancelled.value }
    }

    @Test func originalMatchesOnlyItsAccountAndEdition() throws {
        func film(_ server: String, _ id: String) -> Film {
            Film(id: server + "/" + id, itemID: id, title: "North", series: nil, seriesID: nil,
                episode: nil, overview: "", position: 0, duration: 300, imageID: nil, year: nil)
        }
        let item = film("a", "42")
        let state = WatchState(PlaybackPositionTicks: 0, LastPlayedDate: nil, PlayCount: 0, Played: false)
        var copy = OfflineCopy(id: UUID(), film: item, bytes: 42, source: "original", container: "mp4",
            revision: "v1", audio: [], captions: [], captionIndex: -1, baseline: state)
        #expect(!copy.matches(item, preferredSource: nil))
        copy.digest = Data(repeating: 1, count: 32)
        #expect(copy.matches(item, preferredSource: nil))
        #expect(copy.matches(item, preferredSource: "original"))
        #expect(!copy.matches(item, preferredSource: "extended"))
        #expect(!copy.matches(film("b", "42"), preferredSource: nil))
        #expect(!copy.matches(film("a", "43"), preferredSource: nil))
        let directory = FileManager.default.temporaryDirectory
        let file = copy.file(in: directory)
        #expect(!copy.hasCompleteFile(in: directory))
        try Data(count: 42).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(copy.hasCompleteFile(in: directory))
        try Data(count: 12).write(to: file)
        #expect(!copy.hasCompleteFile(in: directory))
    }

    @Test func downloadedCopyRequiresVerifiedBytesAndFreeSpace() async throws {
        #expect(!DownloadWriter.hasSpace(remaining: 33_554_432, available: 33_554_432))
        #expect(DownloadWriter.hasSpace(remaining: 33_554_432, available: 67_108_864))
        let base = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let source = base.appending(component: "source.mp4")
        let bytes = Data(repeating: 72, count: 5_000_001)
        try bytes.write(to: source)
        let input = try LocalFileSource(root: source)
        let file = base.appending(path: "copies/a.mp4")
        let size = Int64(bytes.count)
        let display = DownloadWriter(file: file, size: size)
        #expect(await display.pausedByteCount() == nil)
        let task = Task {
            try await DownloadWriter(file: file, size: size).run(source: input) { count in
                if count > 0 { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        let partial = try Data(contentsOf: file)
        #expect(partial.count == 2 * 1024 * 1024)
        #expect(await display.pausedByteCount() == Int64(partial.count))
        let truncated = DownloadWriter(file: file, size: 10)
        #expect(await truncated.pausedByteCount() == nil)
        let restored = try await DownloadWriter(file: file, size: size).run(source: input) { _ in }
        #expect(restored.count == 32)
        #expect(try Data(contentsOf: file) == bytes)
        let bad = try FileHandle(forWritingTo: file)
        try bad.write(contentsOf: Data([0]))
        try bad.close()
        await #expect(throws: DownloadError.self) {
            try await DownloadWriter(file: file, size: size).run(source: input) { _ in }
        }
    }

    @Test func localDirectoriesAndSeeks() async throws {
        let temp = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
        let folder = temp.appending(component: "Videos")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let file = "A + B #1.mp4"
        try Data((0..<(251 * 2048)).map { UInt8($0 % 251) }).write(to: folder.appending(component: file))
        try FileManager.default.createSymbolicLink(at: folder.appending(component: "escape"), withDestinationURL: temp)
        let source = try LocalFileSource(root: folder)
        let entries = try await source.list("")
        #expect(entries.map(\.name) == [file])
        #expect(throws: PlaybackIssue.rejected) { try source.url("escape") }
        #expect(throws: PlaybackIssue.invalidAddress) { try source.url("../file") }
        try await check(source, file)
        let large = folder.appending(component: "large")
        FileManager.default.createFile(atPath: large.path, contents: nil)
        let handle = try FileHandle(forWritingTo: large)
        try handle.seek(toOffset: 6_000_000_000)
        try handle.write(contentsOf: Data([99]))
        try handle.close()
        let tail = try await source.read("large", from: 6_000_000_000, count: 1024)
        #expect(tail == Data([99]))
    }

    @Test func scanPreservesChoicesAcrossRenameRemovalAndRebuild() async throws {
        let root = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
        let fm = FileManager.default
        let folder = root.appending(component: "North")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let name = "North.Lake.S00E02"
        func put(_ path: String, _ contents: String) throws {
            try Data(contents.utf8).write(to: folder.appending(component: path))
        }
        try put(name + ".mkv", "special")
        try put(name + ".en.srt", "subtitles")
        try put(name + "-poster.jpg", "poster")
        try put(name + ".nfo", "<episodedetails><title>Winter</title><uniqueid type=\"tvdb\">12</uniqueid></episodedetails>")
        try put("Movie.mp4", "movie")
        let source = try LocalFileSource(root: root)
        var first = try await FileIndex().rebuilding(from: source)
        let special = try #require(first.videos.first { $0.series != nil })
        #expect(special.series == "North Lake" && special.season == 0 && special.episode == 2)
        #expect(special.title == "Winter" && special.identifiers["tvdb"] == "12")
        #expect(special.poster != nil && special.subtitles.count == 1)
        let film = try #require(first.videos.first { $0.series == nil })
        var choices = FileIndex.Choices()
        choices.seconds = 1122
        choices.favourite = true
        choices.correctedTitle = "Autumn"
        first.choices[film.id] = choices
        let disk = try JSONEncoder().encode(first)
        let cold = try JSONDecoder().decode(FileIndex.self, from: disk)
        try fm.moveItem(at: folder.appending(component: "Movie.mp4"), to: root.appending(component: "Renamed.m4v"))
        try fm.removeItem(at: folder.appending(component: name + ".mkv"))
        try put("North Lake S02E03.mkv", "new episode")
        let rebuilt = try await cold.rebuilding(from: source)
        #expect(rebuilt.videos.count == 2)
        #expect(rebuilt.videos.contains { $0.season == 2 && $0.episode == 3 })
        #expect(rebuilt.videos.first { $0.id == film.id }?.path == "Renamed.m4v")
        #expect(rebuilt.choices[film.id] == choices)
        #expect(!rebuilt.videos.contains { $0.id == special.id })
        let interrupted = Task { try await rebuilt.rebuilding(from: source) }
        interrupted.cancel()
        await #expect(throws: CancellationError.self) { try await interrupted.value }
        try fm.removeItem(at: root)
        await #expect(throws: (any Error).self) { try await rebuilt.rebuilding(from: source) }
        #expect(rebuilt.videos.count == 2 && rebuilt.choices[film.id] == choices)
    }

    @Test(.enabled(if: filePort != nil)) func rangeAndNonRangeHTTP() async throws {
        let port = try #require(filePort)
        func server(_ endpoint: String) throws -> HTTPFileSource {
            try HTTPFileSource(url: #require(URL(string: "http://127.0.0.1:\(port)/\(endpoint)")))
        }
        try await check(server("range"), "")
        try await check(server("ignore"), "")
        let direct = try fixtureSubtitleTicket(server("range").url)
        #expect(try await SubtitleEdition.fingerprint(for: direct) == "d88e4904ba7ce987")
        for endpoint in ["ignore", "wrong"] {
            let invalid = try fixtureSubtitleTicket(server(endpoint).url)
            await #expect(throws: PlaybackIssue.unsupported) { try await SubtitleEdition.fingerprint(for: invalid) }
        }
        for path in ["wrong", "short-range", "long-range"] {
            let invalid = try server(path)
            await #expect(throws: PlaybackIssue.invalidData) { try await invalid.read("", from: 4, count: 36) }
        }
        #expect(try await server("end-range").read("", from: 8, count: 4).isEmpty)
        let offset = 300_003
        let expected = Data((offset..<(offset + 70_000)).map { UInt8($0 % 251) })
        #expect(try await server("ignore").read("", from: Int64(offset), count: expected.count) == expected)
        let recovered = try await FileRelay.readBlock(server("interrupted-range"), path: "", size: 251 * 2048,
            modified: nil, offset: Int64(offset), count: expected.count)
        #expect(recovered == expected)
        let redirected = try server("redirect")
        #expect(try await redirected.read("", from: 2, count: 3) == Data("cde".utf8))
        var request = URLRequest(url: redirected.url)
        request.setValue("synthetic", forHTTPHeaderField: "X-Plex-Token")
        let plex = try HTTPFileSource(plex: request)
        await #expect(throws: PlaybackIssue.offline) { try await plex.read("", from: 2, count: 3) }
        let foreign = try HTTPFileSource(url: server("other-origin").url, authorization: "fixture")
        await #expect(throws: PlaybackIssue.offline) { try await foreign.read("", from: 2, count: 3) }
        let denied = try server("denied")
        await #expect(throws: PlaybackIssue.rejected) { try await denied.read("", from: 0, count: 4) }
        let slow = try server("slow")
        let task = Task { try await slow.read("", from: 0, count: 8) }
        try await Task.sleep(for: .milliseconds(50))
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }
}

@Test func linkTypesStaySeparateAndCannotReenterTheApp() async throws {
    let source = Data("https://media.example.test/library/film.mp4?token=sample\n".utf8)
    let link = try MediaLink(data: source, kind: .strm)
    #expect(link.destination == "https://media.example.test")
    #expect(try MediaLink(data: source, kind: .strmlnk).kind == .strmlnk)
    for value in ["file:///tmp/film.mp4", "https://name:secret@media.example.test/film.mp4",
        "kater://play/id", "https://example.test/other.strmlnk", "https://example.test/link%2Estrm",
        "https://example.test/film.mp4\nhttps://example.test/b.mp4", "https://example.test/a?next=kater%3A%2F%2Fplay"] {
        #expect(throws: PlaybackIssue.self) { try MediaLink(data: Data(value.utf8), kind: .strmlnk) }
    }
    let folder = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appending(component: "Preview.strm")
    try source.write(to: file)
    let library = try await FileLibrary(opening: folder)
    let video = try #require(library.index.videos.first)
    await #expect(throws: PlaybackIssue.self) { try await library.open(video) }
    #expect(try await library.open(video, confirmed: link).url == link.url)
    try Data("https://another.example.test/video.mp4".utf8).write(to: file)
    await #expect(throws: PlaybackIssue.self) { try await library.open(video, confirmed: link) }
}

@Test func deepLinksOnlyIdentifyScopedItems() throws {
    let id = UUID()
    for action in CatalogueLink.Action.allCases {
        let link = try #require(CatalogueLink(action: action, connection: id, item: "film-1"))
        #expect(CatalogueLink(link.url) == link)
        #if KATER_TEST
            #expect(link.url.scheme == "kater-test")
            #expect(CatalogueLink(URL(string: "kater://" + link.id)!) == nil)
        #else
            #expect(link.url.scheme == "kater")
            #expect(CatalogueLink(URL(string: "kater-test://" + link.id)!) == nil)
        #endif
        #expect(link.mediaID == id.uuidString + "/film-1")
    }
    for value in ["kater://open/\(id)/a?callback=https://example.com", "kater://play/\(id)/a/b",
        "kater://play/\(id)/%2F", "kater://save/\(id)/..", "kater://stop/\(id)/a", "kater://play/missing/a",
        "kater://user@open/\(id)/a", "https://open/\(id)/a", "kater://download/\(id)/a#token"] {
        let url = try #require(URL(string: value))
        #expect(CatalogueLink(url) == nil)
    }
}
