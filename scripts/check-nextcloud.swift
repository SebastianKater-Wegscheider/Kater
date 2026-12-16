import AVKit
import Foundation
import MediaCore
import SwiftUI

private actor Buffer {
    var bytes = Data()
    func append(_ data: Data, at cursor: Int64) throws {
        guard bytes.count + data.count == cursor else { throw PlaybackIssue.invalidData }
        bytes.append(data)
    }
}

@main @MainActor
struct CheckNextcloud {
    struct Failure: Error { let message: String }
    private static func check(_ success: Bool, _ text: String) throws {
        guard success else { throw Failure(message: text) }
        print("Passed", text)
        fflush(stdout)
    }

    static func main() async {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        NSApp.finishLaunching()
        do { try await exercise() }
        catch {
            // Never print upstream request objects or credentials.
            print("Failed", (error as? Failure)?.message ?? (error as NSError).domain + " " + String((error as NSError).code))
            exit(1)
        }
    }

    private static func exercise() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let address = env["DAV_TEST_ROOT"], let password = env["DAV_TEST_PASSWORD"],
            let replacement = env["DAV_TEST_REPLACEMENT"], let directory = env["DAV_TEST_DIRECTORY"]
        else { throw Failure(message: "Missing temporary test context") }
        let base = URL(fileURLWithPath: directory)
        func signal(_ name: String) throws { try Data().write(to: base.appending(component: name)) }
        let source = try WebDAV(address: address, username: "davcheck", password: password)
        let large = try await source.list("Many")
        try check(large.count == 5000 && Set(large.map(\.name)).count == 5000, "5,000 distinct Nextcloud entries")
        let name = "Café & 夜 #1 + 50%/Test & 演奏 + 100%.mp4"
        let bytes = try Data(contentsOf: URL(fileURLWithPath: ".local/media/movie.mp4"))
        let info = try await source.info(name)
        try check(info.size == Int64(bytes.count), "UTF-8 names, spaces, hash, ampersand, plus and percent signs")
        for offset in [bytes.count - 65536, 1024, 4_194_304] {
            let chunk = try await source.read(name, from: Int64(offset), count: 65536)
            try check(chunk == bytes.subdata(in: offset..<(offset + 65536)), "range read at \(offset)")
        }
        let buffer = Buffer()
        try signal("interrupt")
        do {
            let receipt = base.appending(component: "committed")
            _ = try await source.stream(name, from: 0, chunkSize: 65536) { block, cursor in
                try await buffer.append(block, at: cursor)
                if cursor == block.count { try Data().write(to: receipt) }
            }
            throw Failure(message: "Truncated download reported success")
        } catch let error as Failure { throw error }
        catch {
            let offset = await buffer.bytes.count
            try check(offset > 0 && offset < bytes.count, "interruption after \(offset) verified bytes")
            let size = try await source.stream(name, from: Int64(offset), chunkSize: 65536) { try await buffer.append($0, at: $1) }
            let complete = await buffer.bytes
            try check(size == bytes.count && complete == bytes, "byte-exact resume from the last complete block")
        }

        let original = try await FileLibrary(webDAV: source)
        try check(original.index.videos.count == 2, "recursive media index")
        try signal("revoke")
        let limit = ContinuousClock.now + .seconds(20)
        while !FileManager.default.fileExists(atPath: base.appending(component: "revoked").path) {
            guard ContinuousClock.now < limit else { throw Failure(message: "Revocation timed out") }
            try await Task.sleep(for: .milliseconds(100))
        }
        do {
            _ = try await source.list("")
            throw Failure(message: "Expired app password accepted")
        } catch PlaybackIssue.rejected { print("Passed revoked Nextcloud app password") }
        let fresh = try WebDAV(address: address, username: "davcheck", password: replacement)
        let renewed = try await FileLibrary(webDAV: fresh, reconnecting: original)
        try check(renewed.id == original.id && Set(renewed.index.videos.map(\.id)) == Set(original.index.videos.map(\.id)),
                  "reconnection with a new password and stable video IDs")
        for video in renewed.index.videos {
            let opened = try await renewed.open(video)
            let mpv = video.path.hasSuffix(".mkv")
            print("Opening", mpv ? "MKV with mpv" : "MP4 with AVPlayer")
            fflush(stdout)
            let playback = Playback()
            let library = Library(vault: Vault(service: "cloud.kater.davtest." + UUID().uuidString))
            let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 900, height: 600),
                                  styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: NowPlaying {}
                .environment(playback).environment(library).environment(MacNavigation())
                .environment(\.scenePhase, .active).frame(width: 900, height: 600))
            window.orderBack(nil)
            defer { window.close() }
            playback.player.isMuted = true
            playback.play(.file(opened), preferMPV: mpv)
            do {
                try await wait(playback) { playback.ready && playback.position > 0.3 }
                try check((playback.mpv != nil) == mpv, mpv ? "mpv MKV playback" : "AVPlayer MP4 playback")
                playback.setPaused(true)
                try await wait(playback) { playback.paused }
                for target in [61.0, 7.0] {
                    playback.seek(to: target)
                    try await wait(playback) { playback.paused && abs(playback.currentTime - target) < 1.5 }
                }
                try check(playback.ready && playback.issue == nil, "forward and backward seek while paused")
            } catch {
                await playback.finish()
                throw error
            }
            await playback.finish()
        }
    }

    private static func wait(_ playback: Playback, until test: () -> Bool) async throws {
        let limit = ContinuousClock.now + .seconds(40)
        while !test() {
            if let issue = playback.issue { throw Failure(message: issue.localizedDescription) }
            if ContinuousClock.now >= limit { throw Failure(message: "Playback timed out at \(playback.position)") }
            try await Task.sleep(for: .milliseconds(80))
        }
    }
}
