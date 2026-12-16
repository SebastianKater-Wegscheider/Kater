import Foundation
import Testing
@testable import MediaCore

struct NetworkShareTests {
    @Test func validateLocations() throws {
        for host in ["", "file://host", "user@host", "host:1337", "a..b", "nas.local/foo", "bad host"] {
            #expect(throws: PlaybackIssue.invalidAddress) { try SMBShare(host: host, share: "Media") }
            #expect(throws: PlaybackIssue.invalidAddress) { try NFSShare(host: host, exportPath: "/Media") }
        }
        for name in [".", "..", "Media//Shows", "/root", "test\\file", "a/../b", "file\u{0}"] {
            #expect(throws: PlaybackIssue.invalidAddress) { try SMBShare(host: "nas", share: "Media", folder: name) }
            #expect(throws: PlaybackIssue.invalidAddress) { try NFSShare(host: "nas", exportPath: "/" + name) }
        }
        #expect(throws: PlaybackIssue.invalidAddress) { try SMBShare(host: "nas", share: "Media", username: "test") }
        #expect(throws: PlaybackIssue.invalidAddress) { try SMBShare(host: "nas", share: "Media", password: "pass") }
        #expect(throws: PlaybackIssue.invalidAddress) { try SMBShare(host: "nas", share: "Media", folder: "foo:bar") }
        #expect(throws: PlaybackIssue.invalidAddress) { try NFSShare(host: "::1", exportPath: "/", mountPort: 0) }
    }

    @Test func identityAndRestoration() throws {
        func location(_ password: String, _ username: String = "alice") throws -> NetworkShare {
            try .smb(SMBShare(host: " NAS.local ", share: "Media", folder: "Film & TV", username: username,
                              password: password, domain: "local"))
        }
        let first = try location("secret")
        let bytes = try PropertyListEncoder().encode(first)
        let saved = try PropertyListDecoder().decode(NetworkShare.self, from: bytes)
        #expect(saved.label == "SMB · nas.local/Media/Film & TV")
        #expect(try saved.sameLocation(as: location("replacement")))
        #expect(try !saved.sameLocation(as: location("secret", "bob")))
        let nfs = try NetworkShare.nfs(NFSShare(host: "::1", exportPath: "/Media"))
        #expect(!saved.sameLocation(as: nfs))
        #expect(try !nfs.sameLocation(as: .nfs(NFSShare(host: "::1", exportPath: "/Other"))))
    }

    @Test func rejectBeforeOpeningSocket() async throws {
        let sources: [any FileSource] = [try SMBShare(host: "example.invalid", share: "video"),
                                         try NFSShare(host: "example.invalid", exportPath: "/video")]
        for source in sources {
            await #expect(throws: PlaybackIssue.invalidAddress) { try await source.list("../unsafe") }
            await #expect(throws: PlaybackIssue.invalidData) { try await source.read("movie", from: -1, count: 16) }
            await #expect(throws: PlaybackIssue.invalidData) { try await source.read("movie", from: 0, count: Int.max) }
        }
    }

    @Test func boundedRPCFields() throws {
        var encoded = NFSData()
        encoded.put64(7_000_000_000)
        encoded.putBlob(Data([1, 2, 3]))
        var input = NFSData((Data([0]) + encoded.bytes).dropFirst())
        #expect(try input.wide() == 7_000_000_000)
        #expect(try input.blob(limit: 3) == Data([1, 2, 3]))
        #expect(input.remaining == 0)
        var truncated = NFSData(encoded.bytes.dropFirst(8).dropLast())
        #expect(throws: PlaybackIssue.invalidData) { try truncated.blob(limit: 3) }
        var invalid = NFSData(Data([0, 0, 0, 2]))
        #expect(throws: PlaybackIssue.invalidData) { try invalid.flag() }
    }

    @Test func searchAndConcurrentEdits() async throws {
        let original = try await FileIndex().rebuilding(from: ShareFixture())
        #expect(original.videos.count == 2)
        #expect(original.subfolders(of: "") == ["Shows"])
        #expect(original.subfolders(of: "Shows") == ["Season 1"])
        #expect(original.results(folder: "").map(\.path) == ["Film.mp4"])
        let episode = try #require(original.results(search: "signal").first)
        #expect(episode.subtitles == ["Shows/Season 1/Signal.S01E02.fr.srt"])
        var current = original
        current.choices[episode.id, default: .init()].seconds = 612
        current.choices[episode.id, default: .init()].favourite = true
        current.choices[episode.id, default: .init()].correctedTitle = "Renamed"
        var next = try await original.rebuilding(from: ShareFixture())
        next.mergeEdits(since: original, current: current)
        #expect(next.results(search: "renamed", favourites: true).map(\.id) == [episode.id])
        #expect(next.choices[episode.id]?.seconds == 612)
    }
}

private struct ShareFixture: FileSource {
    func info(_ path: String) async throws -> FileEntry { throw PlaybackIssue.unsupported }
    func list(_ path: String) async throws -> [FileEntry] {
        switch path {
        case "":
            return [FileEntry(path: "Shows", directory: true, size: nil),
                    FileEntry(path: "Film.mp4", directory: false, size: 2),
                    FileEntry(path: "Empty.mov", directory: false, size: 0),
                    FileEntry(path: "Remote.strm", directory: false, size: 20)]
        case "Shows": return [FileEntry(path: "Shows/Season 1", directory: true, size: nil)]
        default: return ["mkv", "fr.srt"].map { FileEntry(path: path + "/Signal.S01E02." + $0, directory: false, size: 4) }
        }
    }
    func read(_ path: String, from offset: Int64, count: Int) async throws -> Data {
        guard count <= 4 else { throw PlaybackIssue.invalidData }
        return Data(repeating: 1, count: count)
    }
}
