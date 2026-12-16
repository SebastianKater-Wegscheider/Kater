import AVKit
import MediaCore
import SwiftUI

/// The process is separate from the installed app. No provider, account or history.
@main @MainActor
struct CheckSoak {
    struct Failure: Error { let message: String }
    static func main() async {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        NSApp.finishLaunching()
        do {
            let folder = URL(fileURLWithPath: CommandLine.arguments[1])
            let seconds = Int(CommandLine.arguments[2])!
            let start = ContinuousClock.now
            let files = try await FileLibrary(opening: folder)
            guard files.index.videos.count == 2 else { throw Failure(message: "Expected both containers") }
            print("Cold file index", start.duration(to: .now))
            for video in files.index.videos {
                let file = try await files.open(video, subtitles: video.subtitles.first)
                try await watch(file, mpv: video.path.hasSuffix(".mkv"), seconds: seconds)
            }
        } catch {
            print("Failed", (error as? Failure)?.message ?? (error as? PlaybackIssue)?.localizedDescription ?? "fixture")
            exit(1)
        }
    }

    static func watch(_ file: FilePlayback, mpv: Bool, seconds: Int) async throws {
        let playback = Playback()
        let library = Library(vault: Vault(service: "cloud.kater.soak." + UUID().uuidString))
        let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 900, height: 600),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: NowPlaying {}
            .environment(playback).environment(library).environment(MacNavigation())
            .environment(\.scenePhase, .active).frame(width: 900, height: 600))
        window.orderBack(nil)
        defer { window.close() }
        playback.player.isMuted = true
        func wait(_ operation: String, _ predicate: () -> Bool) async throws {
            let limit = ContinuousClock.now + .seconds(32)
            while !predicate() {
                if let issue = playback.issue { throw issue }
                if ContinuousClock.now > limit {
                    throw Failure(message: "\(operation) at \(playback.currentTime), reported \(playback.position)")
                }
                try await Task.sleep(for: .milliseconds(50))
            }
        }

        let request = ContinuousClock.now
        playback.play(.file(file), preferMPV: mpv)
        try await wait("ready") { playback.ready && playback.position > 0.3 }
        guard let ticket = playback.ticket, (playback.mpv != nil) == mpv, ticket.route == .direct,
              ticket.item.duration > 1200 else { throw Failure(message: "Unexpected playback route or duration") }
        print("Playing", ticket.engine.rawValue, "after", request.duration(to: .now), "duration", ticket.item.duration)
        fflush(stdout)
        playback.setPaused(true)
        try await wait("pause") { playback.paused }
        for target in [ticket.item.duration - 12, 12, 1122, 63, 802, 12] {
            let began = ContinuousClock.now
            playback.seek(to: target)
            try await wait("seek to \(target)") {
                playback.paused && abs(playback.currentTime - target) < 1 && abs(playback.position - target) < 1
            }
            print("Seek", Int(target), began.duration(to: .now))
        }
        try await wait("SRT cue") { playback.displayedCaption == "Marker" }
        playback.setSubtitleDelay(5000)
        guard playback.displayedCaption == nil else { throw Failure(message: "Cue did not move") }
        playback.setSubtitleDelay(0)
        if mpv {
            playback.setAudioDelay(-125)
            guard playback.audioDelayMS == -125 else { throw Failure(message: "Audio correction") }
            playback.setAudioDelay(0)
        }
        guard playback.displayedCaption == "Marker" else { throw Failure(message: "Cue did not return") }
        playback.setPaused(false)
        try await wait("resume") { !playback.paused && playback.position > 12.3 }
        let start = ContinuousClock.now
        var lastPosition = playback.position
        var lastTime = start
        while start.duration(to: .now) < .seconds(seconds) {
            try await Task.sleep(for: .seconds(3))
            if let issue = playback.issue { throw issue }
            if playback.position > lastPosition + 0.3 {
                lastPosition = playback.position
                lastTime = .now
            }
            guard playback.ready, lastTime.duration(to: .now) < .seconds(12)
            else { throw Failure(message: "Stopped advancing") }
        }
        print("Advanced to", playback.position, "after", start.duration(to: .now))
        fflush(stdout)
        await playback.finish()
        guard playback.mpv == nil, playback.player.currentItem == nil else { throw Failure(message: "Player teardown") }
    }
}
