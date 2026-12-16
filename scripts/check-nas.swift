import AppKit
import MediaCore
import Foundation

@main @MainActor
struct CheckNAS {
    struct Failure: Error { let check: String }
    static func expect(_ ok: Bool, _ text: String) throws {
        guard ok else { throw Failure(check: text) }
        print("Passed", text)
        fflush(stdout)
    }

    static func main() async {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        NSApp.finishLaunching()
        do { try await exercise() }
        catch {
            print("NAS check failed", (error as? Failure)?.check ?? (error as? NetworkPlayback.Failure)?.message
                ?? (error as? PlaybackIssue)?.localizedDescription ?? "unexpected error")
            exit(1)
        }
    }

    static func exercise() async throws {
        let args = CommandLine.arguments
        let mode = args[1]
        let port = UInt16(args[2])!
        let signals = URL(fileURLWithPath: args[3])
        let host = "127.0.0.1"
        let share: NetworkShare
        if mode == "nfs" {
            share = .nfs(try NFSShare(host: host, exportPath: "/Media", port: port, mountPort: port))
        } else {
            let guest = mode == "guest"
            let names = try await SMBShare.volumes(host: host, port: port,
                username: guest ? nil : "a", password: guest ? nil : "a")
            try expect(names == ["Media"], "visible disk share enumeration")
            share = .smb(try SMBShare(host: host, port: port, share: "Media",
                username: guest ? nil : "a", password: guest ? nil : "a"))
        }
        let source = share.source
        let rows = try await source.list("")
        try expect(rows.contains { $0.path == "Shows" && $0.directory }, "root listing")
        if mode == "nfs" {
            do {
                _ = try await source.read("Restricted.txt", from: 0, count: 4)
                throw Failure(check: "access unexpectedly granted")
            } catch is PlaybackIssue { print("Passed restricted file") }
        }
        if mode == "smb" {
            let denied = try SMBShare(host: host, port: port, share: "Media", username: "a", password: "wrong")
            do {
                _ = try await denied.list("")
                throw Failure(check: "invalid password accepted")
            } catch is PlaybackIssue { print("Passed invalid password rejection") }
        }
        var original = try await FileLibrary(share: share)
        let movies = original.index.videos
        try expect(movies.count == 2 && movies.contains { $0.series == "Signal" && $0.episode == 3 }, "recursive episode scan")
        guard let video = movies.first(where: { $0.title == "Test Film" }), let subtitle = video.subtitles.first
        else { throw Failure(check: "NFO and subtitle lookup") }
        try expect(original.index.results(search: "test film").map(\.id) == [video.id]
            && original.index.results(search: "signal", folder: "Shows").count == 1, "search and folder browsing")
        try expect(try await source.read(video.path, from: 12345, count: 65536).count == 65536, "ranged read")
        original.index.choices[video.id, default: .init()].seconds = 14
        original.index.choices[video.id, default: .init()].favourite = true
        original.index.choices[video.id, default: .init()].correctedTitle = "Saved Title"
        let snapshot = try PropertyListEncoder().encode(original)
        let restored = try PropertyListDecoder().decode(FileLibrary.self, from: snapshot)
        let opened = try await restored.open(video, subtitles: subtitle)
        try expect(opened.captions != nil && opened.url.host() == host && opened.item.position == 14, "local relay, subtitles and resume")
        let reference = try await source.read(video.path, from: 12345, count: 65536)
        func range() async throws -> Data {
            var request = URLRequest(url: opened.url)
            request.setValue("bytes=12345-77880", forHTTPHeaderField: "Range")
            return try await URLSession.shared.data(for: request).0
        }
        try expect(try await range() == reference, "byte-exact relay range")
        if mode == "guest" { return }
        func request(_ command: String) async throws {
            try Data().write(to: signals.appending(component: command))
            let end = ContinuousClock.now + .seconds(30)
            while !FileManager.default.fileExists(atPath: signals.appending(component: command + ".done").path) {
                guard ContinuousClock.now < end else { throw Failure(check: command) }
                try await Task.sleep(for: .milliseconds(80))
            }
        }
        try await request("stop")
        do {
            _ = try await original.rescanning()
            throw Failure(check: "disconnected share accepted")
        } catch is PlaybackIssue { print("Passed disconnected scan") }
        // Ask for the same range while the server is still down. Both players
        // use this loopback path and must receive exactly the original bytes.
        let restart = Task {
            try await Task.sleep(for: .milliseconds(450))
            try await request("restart")
        }
        let recovered = try await range()
        try await restart.value
        try expect(recovered == reference, "interrupted range recovered across server restart")
        try expect(try await range() == reference, "active relay after server restart")
        let next = try await restored.rescanning()
        try expect(next.id == original.id && next.index.choices[video.id] == original.index.choices[video.id],
                   "stable identity, favourite, title and resume after reconnect")
        try await NetworkPlayback.verify(next)
    }
}
