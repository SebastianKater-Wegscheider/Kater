import AVKit
import MediaCore
import SwiftUI

/// Run the app's selection, playing view, teardown and step actions on Mac.
/// Wait for a newly mounted AVPlayerView on each selection and time until
/// both its display signal and the player's loading screen allow a picture.
@main @MainActor
struct CheckStarts {
    enum Check: Error { case fixture, timedOut, selection, stalePlayer, noMovement, overlap, slow }
    struct Stats: Decodable {
        let active, peak, opens, busy: Int
        static func read() async throws -> Self {
            let url = URL(string: "http://127.0.0.1:18791/stats")!
            let (data, _) = try await URLSession.shared.data(from: url)
            return try JSONDecoder().decode(Self.self, from: data)
        }
    }

    let playback = Playback()
    let navigation = MacNavigation()
    let library = Library(vault: Vault(service: "cloud.kater.starts." + UUID().uuidString))
    let window = NSWindow(
        contentRect: NSRect(x: -5000, y: -5000, width: 900, height: 600),
        styleMask: .borderless, backing: .buffered, defer: false)

    static func main() async {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        NSApp.finishLaunching()
        let test = CheckStarts()
        do {
            try await test.run()
            await test.close()
        } catch {
            await test.close()
            if let error = error as? Check {
                print("Failed", error)
            } else if let error = error as? PlaybackIssue {
                print("Failed", error.localizedDescription)
            } else {
                print("Failed", type(of: error))
            }
            exit(1)
        }
    }

    func close() async {
        await playback.finish()
        await library.endTemporarySessions()
        window.orderOut(nil)
        window.contentView = nil
    }

    func surface(_ node: NSView?) -> AVPlayerView? {
        guard let node else { return nil }
        if let native = node as? AVPlayerView, native.player === playback.player { return native }
        for child in node.subviews {
            if let found = surface(child) { return found }
        }
        return nil
    }

    func measure(_ action: () -> Void) async throws -> Double {
        let oldView = surface(window.contentView)
        let oldItem = playback.player.currentItem
        let start = ContinuousClock.now
        action()
        while true {
            try await Task.sleep(for: .milliseconds(10))
            if let error = playback.issue { throw error }
            guard start.duration(to: .now) < .seconds(18) else { throw Check.timedOut }
            guard playback.ready, let current = playback.player.currentItem,
                current !== oldItem, let view = surface(window.contentView),
                view !== oldView, view.isReadyForDisplay
            else { continue }
            let elapsed = start.duration(to: .now).components
            let seconds = Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
            let position = current.currentTime().seconds
            try await Task.sleep(for: .milliseconds(1150))
            guard current === playback.player.currentItem, view === surface(window.contentView),
                view.isReadyForDisplay
            else { throw Check.stalePlayer }
            guard current.currentTime().seconds > position + 0.6 else { throw Check.noMovement }
            return seconds
        }
    }

    func report(_ label: String, _ times: [Double], target: Double) throws {
        guard times.count == 6 else { throw Check.fixture }
        let warm = times.dropFirst().sorted()
        let formatted = times.map { String(format: "%.3f", $0) }
        print(
            label, "initial then five warm", formatted.joined(separator: ", "),
            "median", String(format: "%.3f", warm[2]))
        fflush(stdout)
        guard warm[2] <= target else { throw Check.slow }
    }

    func run() async throws {
        playback.player.isMuted = true
        playback.history = { _ in library.history }
        await library.restore()
        if CommandLine.arguments.contains("--live-only") {
            mountPlayer()
            try await checkLive()
            return
        }
        let password = try String(contentsOfFile: ".local/jf/test-password", encoding: .utf8)
        let input = try Account(
            source: .jellyfin, address: "http://127.0.0.1:18792", username: "Fixture", secret: password)
        try await library.connect(input, remember: false)
        guard let account = library.accounts[.jellyfin],
            let film = library.films.first(where: { $0.series == nil })
        else { throw Check.fixture }
        mountPlayer()
        var direct: [Double] = []
        for _ in 0...5 {
            direct.append(try await measure { playback.play(.film(film, account), at: 0) })
            guard playback.ticket?.direct == true else { throw Check.selection }
            if direct.count == 6 {
                let item = playback.player.currentItem
                navigation.present(playback, library: library, compact: false, activate: false)
                try await Task.sleep(for: .milliseconds(450))
                guard navigation.detached, let separate = navigation.videoWindow, surface(separate.contentView) != nil
                else { throw Check.stalePlayer }
                navigation.present(playback, library: library, compact: true, activate: false)
                guard navigation.mini, separate.level == .floating, separate.frame.width <= 405,
                    playback.player.currentItem === item
                else { throw Check.selection }
                navigation.dock()
                try await Task.sleep(for: .milliseconds(450))
                guard !navigation.detached, surface(window.contentView) != nil, playback.player.currentItem === item
                else { throw Check.stalePlayer }
                print("Detached, floated and docked the same AVPlayerItem")
            }
            await playback.finish()
            try await Task.sleep(for: .milliseconds(120))
        }
        try report("Jellyfin MP4", direct, target: 3)
        if !CommandLine.arguments.contains("--direct-only") { try await checkLive() }
    }

    func mountPlayer() {
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(
            rootView: Root().environment(library).environment(playback).environment(navigation)
                .frame(width: 900, height: 600))
        window.orderBack(nil)
        window.displayIfNeeded()
    }

    func checkLive() async throws {
        let base = "http://127.0.0.1:18791"
        let initial = try await Stats.read()
        guard initial.active == 0 else { throw Check.overlap }
        let xtream = try Account(source: .xtream, address: base, username: "hls", secret: "demo")
        try await switches(xtream, label: "Xtream HLS", count: 5)
        let before = try await Stats.read()
        guard before.active == 0, before.opens == initial.opens else { throw Check.overlap }
        let playlist = try Account(source: .playlist, address: base + "/hd.m3u")
        try await switches(playlist, label: "HD TS", count: 10)
        let after = try await Stats.read()
        guard after.active == 0, after.peak == 1,
            after.busy == before.busy, after.opens == before.opens + 11
        else { throw Check.overlap }
        print("11 transport streams. Peak one. No busy responses. All closed.")
    }

    func switches(_ account: Account, label: String, count: Int) async throws {
        try await library.connect(account, remember: false)
        let channels = Array((library.shelves[account.source]?.channels ?? []).prefix(2))
        guard channels.count == 2, channels.allSatisfy({ $0.requiresRelay == (account.source == .playlist) })
        else { throw Check.fixture }
        playback.channelOrder = ChannelOrder(channels)
        var times: [Double] = []
        for i in 0...count {
            if i == 1 {
                let current = playback.player.currentItem
                playback.step(forward: true, in: library)
                guard playback.displayedChannel?.id == channels[1].id,
                    playback.selectedChannelID == channels[0].id else { throw Check.selection }
                try await Task.sleep(for: .milliseconds(120))
                playback.step(forward: false, in: library)
                try await Task.sleep(for: .milliseconds(300))
                guard playback.pendingChannel == nil, playback.displayedChannel?.id == channels[0].id,
                    current === playback.player.currentItem else { throw Check.stalePlayer }
            }
            let time = try await measure {
                if i == 0 {
                    playback.play(.channel(channels[0], account))
                } else {
                    // This two-channel fixture wraps. Five presses must open
                    // the other channel once, with the delay included.
                    for _ in 0..<(i == 1 ? 5 : 1) { playback.step(forward: true, in: library) }
                }
            }
            guard playback.selectedChannelID == channels[i % 2].id else { throw Check.selection }
            times.append(time)
        }
        await playback.finish()
        try report(label, Array(times[0...5]), target: 5)
        if count == 10 {
            let warm = Array(times.dropFirst())
            print("Ten warm switches", warm.map { String(format: "%.3f", $0) }.joined(separator: ", "))
            for offset in 0...1 {
                let group = stride(from: offset, to: warm.count, by: 2).map { warm[$0] }.sorted()
                guard group.count == 5, group[2] <= 5 else { throw Check.slow }
            }
        }
    }
}
