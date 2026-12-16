import AVKit
import MediaCore
import SwiftUI

@MainActor
enum NetworkPlayback {
    struct Failure: Error { let message: String }
    private static func check(_ success: Bool, _ text: String) throws {
        guard success else { throw Failure(message: text) }
        print("Passed", text)
    }

    static func verify(_ renewed: FileLibrary) async throws {
        let films = renewed.index.results(search: "test film")
        let episodes = renewed.index.results(search: "signal", folder: "Shows")
        try check(films.count == 1 && films[0].subtitles.count == 1
            && episodes.count == 1 && episodes[0].season == 2 && episodes[0].episode == 3,
            "shared folder, NFO, search, episode and subtitle lookup")
        for video in renewed.index.videos {
            let opened = try await renewed.open(video, subtitles: video.subtitles.first)
            if !video.subtitles.isEmpty { try check(opened.captions?.text(at: 3) == "Hello", "SRT text") }
            let mpv = video.path.hasSuffix(".mkv")
            print("Opening", mpv ? "MKV with mpv" : "MP4 with AVPlayer")
            fflush(stdout)
            let playback = Playback()
            let library = Library(vault: Vault(service: "cloud.kater.networktest." + UUID().uuidString))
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
