import Foundation
@testable import MediaCore
import Testing

private actor CountedFile: FileSource {
    var offsets = [Int64]()
    func list(_ path: String) async throws -> [FileEntry] { [] }
    func info(_ path: String) async throws -> FileEntry { FileEntry(path: path, directory: false, size: 8192) }
    func read(_ path: String, from offset: Int64, count: Int) async throws -> Data {
        offsets.append(offset)
        return Data(count: count)
    }
}

struct FilePlaybackTests {
    private let movie = Film(id: "film", itemID: "film", title: "North", series: nil, seriesID: nil,
        episode: nil, overview: "", position: 12, duration: 0, imageID: nil, year: nil)

    @Test func mpvOpensTheFirstRelayRange() async throws {
        for ext in ["mkv", "webm", "mp4"] {
            let source = CountedFile()
            let relay = FileRelay()
            let url = try await relay.start(source: source, path: "North." + ext, size: 8192)
            let file = FilePlayback(access: FileAccess(streaming: url, relay: relay), library: UUID(), url: url,
                item: movie, captions: nil)
            let ticket = try await file.ticket(enableMPV: true, preferMPV: ext == "mp4")
            #expect(ticket.engine == .mpv && ticket.direct && ticket.url == url)
            #expect(ticket.item.duration == 0 && ticket.item.position == 12)
            #expect(ticket.withFileDuration(300).item.duration == 300)
            #expect(await source.offsets.isEmpty)
            let reader = try HTTPFileSource(url: url)
            #expect(try await reader.read("", from: 128, count: 32).count == 32)
            #expect(await source.offsets == [128])
            await relay.stop()
        }
    }

    @Test func offlineSelectionAndCancellationSurviveSkippingTheProbe() async throws {
        let directory = FileManager.default.temporaryDirectory
        let tracks = try JSONDecoder().decode([Track].self, from: Data(#"[{"Type":"Audio","Index":3,"Codec":"aac"}]"#.utf8))
        let copy = OfflineCopy(id: UUID(), film: movie, bytes: 42, source: "film", container: "mp4",
            revision: "v1", audio: tracks, captions: [], audioIndex: 3, captionIndex: -1,
            baseline: WatchState(PlaybackPositionTicks: 0, LastPlayedDate: nil, PlayCount: 0, Played: false),
            digest: Data(count: 32))
        let url = copy.file(in: directory)
        try Data(count: 42).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let file = try FilePlayback(download: copy, directory: directory, film: movie)
        let ticket = try await file.ticket(enableMPV: true).withFileDuration(100)
        #expect(ticket.engine == .mpv && ticket.audio == tracks && ticket.audioIndex == 3)
        #expect(ticket.item.duration == 100 && ticket.item.position == 12)
        await #expect(throws: PlaybackIssue.unsupported) { try await file.ticket(enableMPV: false, preferMPV: true) }
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await file.ticket(enableMPV: true)
        }
        await #expect(throws: CancellationError.self) { try await cancelled.value }
    }

    @Test func soundHandlerMustBelongToAMovieTrack() async throws {
        func box(_ type: String, _ body: Data, extended: Bool = false) -> Data {
            var bytes = Data()
            let length = body.count + (extended ? 16 : 8)
            withUnsafeBytes(of: UInt32(extended ? 1 : length).bigEndian) { bytes.append(contentsOf: $0) }
            bytes.append(contentsOf: type.utf8)
            if extended { withUnsafeBytes(of: UInt64(length).bigEndian) { bytes.append(contentsOf: $0) } }
            return bytes + body
        }
        let url = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString + ".mp4")
        defer { try? FileManager.default.removeItem(at: url) }
        let video = box("trak", box("mdia", box("hdlr", Data(count: 8) + Data("vide".utf8))))
        let audio = box("trak", box("mdia", box("hdlr", Data(count: 8) + Data("soun".utf8), extended: true)))
        let media = box("mdat", audio + Data(count: 8192), extended: true)
        for bytes in [box("moov", audio + video) + media, media + box("moov", video + audio, extended: true)] {
            try bytes.write(to: url)
            #expect(try await MovieAudio.isPresent(at: url))
        }
        for bytes in [media + box("moov", video), box("free", audio), box("moov", audio).dropLast(),
                      Data([0, 0, 0, 1]) + Data("moov".utf8) + Data(repeating: 255, count: 8) + audio] {
            try bytes.write(to: url)
            #expect(try await !MovieAudio.isPresent(at: url))
        }
    }
}
