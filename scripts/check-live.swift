import AVKit
import Foundation
import MediaCore

/// Use the actual app's lifecycle, single AVPlayer, cancellation and retry code.
@main @MainActor
struct CheckLive {
    static let base = "http://127.0.0.1:18791"
    enum Check: Error { case fixture, timeout, overlap, wrongIssue, lostChannel, unattendedRetry, staleTune, picture }
    struct Stats: Decodable {
        let active, peak, opens, busy, interruptions: Int
    }
    static func stats() async throws -> Stats {
        let (data, _) = try await URLSession.shared.data(from: URL(string: base + "/stats")!)
        return try JSONDecoder().decode(Stats.self, from: data)
    }
    static func wait(_ playback: Playback, until done: () -> Bool) async throws {
        let start = ContinuousClock.now
        while !done() {
            if let issue = playback.issue { throw issue }
            if start.duration(to: .now) > .seconds(18) { throw Check.timeout }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    static func picture(_ playback: Playback) async throws {
        // Attach the pixel observer before playback starts. AVPlayer can be
        // rendering normally while a late-added video output receives no frames.
        try await wait(playback) { playback.player.currentItem != nil }
        guard let item = playback.player.currentItem else { throw Check.picture }
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: nil)
        item.add(output)
        defer { item.remove(output) }
        try await wait(playback) { playback.ready }
        try await wait(playback) {
            let time = item.currentTime()
            return output.hasNewPixelBuffer(forItemTime: time)
                && output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) != nil
        }
        let start = item.currentTime().seconds
        try await wait(playback) { item.currentTime().seconds > start + 0.3 }
        guard playback.ready && item === playback.player.currentItem else { throw Check.picture }
    }

    static func verifyOccupied(_ provider: IPTV) async throws {
        let before = try await stats()
        guard before.active == 1 else { throw Check.fixture }
        do {
            try await provider.checkAvailability()
            throw Check.wrongIssue
        } catch PlaybackIssue.busy {}
        let after = try await stats()
        guard after.active == 1, after.opens == before.opens, after.busy == before.busy else { throw Check.overlap }
        print("Xtream saw the occupied slot without opening video or receiving a stream rejection")
    }

    static func main() async {
        _ = NSApplication.shared
        NSApp.finishLaunching()
        let playback = Playback()
        playback.player.isMuted = true
        do {
            let provider = IPTV(try Account(source: .xtream, address: base, username: "demo", secret: "demo"))
            if CommandLine.arguments.contains("--check-occupied") {
                try await verifyOccupied(provider)
                return
            }
            try await provider.checkAvailability()
            let run = UUID().uuidString
            let account = try Account(
                source: .playlist, address: base + "/interruptions.m3u?controlled=1&run=" + run)
            // Keep the disconnect independent of the time the decoder takes to start.
            func drop() async throws {
                var request = URLRequest(url: URL(string: base + "/disconnect/" + run)!)
                request.httpMethod = "POST"
                let (_, response) = try await URLSession.shared.data(for: request)
                guard (response as? HTTPURLResponse)?.statusCode == 204 else { throw Check.fixture }
            }
            let channels = try await IPTV(account).load().channels
            func choice(_ name: String) throws -> Playback.Choice {
                guard let channel = channels.first(where: { $0.name == name }) else { throw Check.fixture }
                return .channel(channel, account)
            }
            var previous = try await stats()
            guard previous.active == 0 else { throw Check.overlap }
            if !CommandLine.arguments.contains("--hd-only") {
                let fallback = try Account(source: .xtream, address: base, username: "fallback", secret: "demo")
                guard let station = try await IPTV(fallback).load().channels.first, station.requiresRelay else {
                    throw Check.fixture
                }
                playback.play(.channel(station, fallback))
                try await picture(playback)
                guard case .channel(let active, _) = playback.choice, active.id == station.id,
                    !active.requiresRelay, active.url.pathExtension == "m3u8"
                else { throw Check.wrongIssue }
                await playback.finish()
                print("An invalid TS response recovered on the same station via HLS")

                playback.channelOrder = ChannelOrder(channels)
                playback.play(try choice("once"))
                let selected = playback.selectedChannelID
                try await picture(playback)
                try await drop()
                try await wait(playback) { playback.reconnecting }
                try await picture(playback)
                let restored = try await stats()
                guard restored.opens - previous.opens == 2, restored.active == 1,
                    restored.interruptions == previous.interruptions + 1,
                    restored.busy == previous.busy
                else { throw Check.overlap }
                guard playback.selectedChannelID == selected, playback.channelOrder.canStep else {
                    throw Check.lostChannel
                }
                print("A dropped channel resumed with a new picture and the original selection")
                previous = restored
                playback.play(try choice("always"))
                try await picture(playback)
                try await drop()
                try await wait(playback) { playback.reconnecting }
                try await picture(playback)
                try await drop()
                try await wait(playback) { playback.issue != nil }
                guard playback.issue == .offline else { throw Check.wrongIssue }
                try await Task.sleep(for: .milliseconds(1300))
                let failed = try await stats()
                guard failed.opens - previous.opens == 2, failed.active == 0, failed.busy == previous.busy else {
                    throw Check.unattendedRetry
                }
                print("Two successive drops stopped with a visible offline error")
                playback.play(try choice("always"))
                try await picture(playback)
                try await drop()
                try await wait(playback) { playback.reconnecting }
                await playback.finish()
                try await Task.sleep(for: .milliseconds(1200))
                let stopped = try await stats()
                guard stopped.opens == failed.opens + 1, stopped.active == 0, playback.choice == nil else {
                    throw Check.unattendedRetry
                }
                print("Closing during reconnection cancelled the pending tune")
                playback.play(try choice("always"))
                try await picture(playback)
                playback.toggle()
                try await wait(playback) { playback.paused }
                try await drop()
                try await wait(playback) { playback.issue != nil || playback.reconnecting }
                guard playback.issue == .offline, !playback.reconnecting else { throw Check.unattendedRetry }
                let paused = try await stats()
                guard paused.opens == stopped.opens + 1, paused.active == 0 else { throw Check.unattendedRetry }
                print("A paused channel did not restart after its provider disconnected")
                for (name, expected) in [("busy", PlaybackIssue.busy), ("reject", .rejected), ("missing", .missing)] {
                    playback.play(try choice(name))
                    try await wait(playback) { playback.issue != nil }
                    guard playback.issue == expected else { throw Check.wrongIssue }
                    try await Task.sleep(for: .milliseconds(1150))
                    guard playback.issue == expected, !playback.reconnecting else { throw Check.unattendedRetry }
                }
                let errors = try await stats()
                guard errors.opens == paused.opens, errors.busy == paused.busy + 1 else { throw Check.unattendedRetry }
                print("Busy, rejected and missing streams required an explicit action")
                playback.play(try choice("unmarked"))
                let opening = ContinuousClock.now
                while try await stats().active == 0 {
                    guard opening.duration(to: .now) < .seconds(3) else { throw Check.fixture }
                    try await Task.sleep(for: .milliseconds(25))
                }
                guard !playback.ready else { throw Check.staleTune }
                playback.play(try choice("always"))
                playback.play(try choice("stable"))
                try await picture(playback)
                guard playback.choice?.title == "stable" else { throw Check.staleTune }
                playback.play(try choice("switch"))
                try await wait(playback) { playback.reconnecting }
                try await picture(playback)
                guard playback.choice?.title == "switch", playback.recovery == .reconnect,
                      !playback.reconnecting else { throw Check.lostChannel }
                print("A transient 503 while switching recovered with a new picture")
                await playback.finish()
                let final = try await stats()
                guard final.opens == errors.opens + 3 else { throw Check.staleTune }
                guard final.peak == 1, final.active == 0, final.busy == errors.busy else {
                    throw Check.overlap
                }
                print("Rapid switches cancelled a stale tune. Peak", final.peak, "active after teardown", final.active)
                previous = final
            }
            // The live player mounts the view before the item is ready.
            // Use an off-screen non-key window to exercise AVKit layout.
            let window = NSWindow(
                contentRect: NSRect(x: -5000, y: -5000, width: 320, height: 180),
                styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            let view = AVPlayerView(frame: window.contentView!.bounds)
            window.contentView = view
            view.player = playback.player
            window.orderBack(nil)
            window.displayIfNeeded()
            CATransaction.flush()
            defer {
                window.orderOut(nil)
                view.player = nil
            }
            playback.play(try choice("unmarked"))
            let tuning = ContinuousClock.now
            try await wait(playback) { playback.ready }
            print("Prepared HD channel after", tuning.duration(to: .now))
            fflush(stdout)
            try await wait(playback) { view.isReadyForDisplay }
            print("AVPlayerView ready to display the active HD stream after", tuning.duration(to: .now))
            try await verifyOccupied(provider)
            let position = playback.player.currentTime().seconds
            try await Task.sleep(for: .seconds(5))
            guard playback.player.currentTime().seconds - position >= 4.5,
                playback.ready, !playback.reconnecting
            else { throw Check.picture }
            window.orderOut(nil)
            view.player = nil
            await playback.finish()
            let idle = try await stats()
            try await provider.checkAvailability()
            guard idle.opens == previous.opens + 1, idle.active == 0, idle.busy == previous.busy else {
                throw Check.overlap
            }
        } catch {
            await playback.finish()
            if let e = error as? Check {
                print("Failed", e)
            } else if let e = error as? PlaybackIssue {
                print("Failed", e.localizedDescription)
            } else {
                print("Failed", type(of: error))
            }
            exit(1)
        }
    }
}
