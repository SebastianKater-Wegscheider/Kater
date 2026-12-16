import AVKit
import MediaCore

@main @MainActor
struct CheckMultiview {
    enum Failure: Error { case timeout, admission, audio, release }

    static func wait(_ playback: Playback, _ condition: () -> Bool) async throws {
        let start = ContinuousClock.now
        while !condition() {
            if let issue = playback.issue { throw issue }
            if start.duration(to: .now) > .seconds(18) { throw Failure.timeout }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    static func main() async {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        NSApp.finishLaunching()
        let playback = Playback()
        // The probe runs silently. The mute flags select one tile at a time.
        playback.player.volume = 0
        do {
            let url = "http://127.0.0.1:" + CommandLine.arguments[1]
            let input = try Account(source: .xtream, address: url, username: "test", secret: "test")
            let list = try await IPTV(input).load().channels
            guard list.count == 3 else { throw Failure.admission }
            playback.play(.channel(list[0], input))
            try await wait(playback) {
                playback.ready && !playback.paused && (playback.player.currentItem?.presentationSize.width ?? 0) > 0
            }
            guard playback.canAddTile(list[1], account: input) else { throw Failure.admission }
            playback.addTile(list[1], account: input)
            try await wait(playback) { playback.multiviewIssue != nil }
            guard playback.secondPlayer == nil && playback.ready else { throw Failure.admission }
            _ = try await URLSession.shared.data(from: input.address.appending(component: "allow"))
            playback.addTile(list[1], account: input)
            try await wait(playback) { playback.secondPlayer?.timeControlStatus == .playing || playback.multiviewIssue != nil }
            if let issue = playback.multiviewIssue { print(issue) }
            guard let other = playback.secondPlayer, other.isMuted, !playback.player.isMuted,
                !playback.canAddTile(list[2], account: input) else { throw Failure.admission }
            other.volume = 0
            playback.selectTileAudio(second: true)
            guard !other.isMuted && playback.player.isMuted else { throw Failure.audio }
            playback.selectTileAudio(second: false)
            guard other.isMuted && !playback.player.isMuted else { throw Failure.audio }
            playback.selectTileAudio(second: true)
            playback.closeTile()
            guard other.currentItem == nil && !playback.player.isMuted && playback.ready else { throw Failure.release }
            playback.addTile(list[1], account: input)
            try await wait(playback) { playback.secondPlayer?.timeControlStatus == .playing }
            let closing = playback.secondPlayer
            await playback.finish()
            guard playback.player.currentItem == nil && closing?.currentItem == nil else { throw Failure.release }
            print("Two HLS channels played with exclusive audio, independent tile close and full session teardown")
        } catch {
            print("Multiview failed", error)
            await playback.finish()
            exit(1)
        }
    }
}
