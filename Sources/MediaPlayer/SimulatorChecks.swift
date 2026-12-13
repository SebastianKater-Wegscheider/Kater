#if DEBUG && targetEnvironment(simulator)
    import AVKit
    import MediaCore
    import UIKit

    /// A deterministic journey for the isolated loopback fixtures, independent
    /// of XCTest's UI process. Observe the actual SwiftUI root and AVKit surface.
    @MainActor
    struct SimulatorChecks {
        let library: Library
        let playback: Playback
        private let cache = URL.cachesDirectory
        private enum Problem: String, Error {
            case setup, timeout, clock, selection, progress, caption, switching, isolation, storage, report
        }

        func run(origin: Bool) async {
            do {
                guard let account = library.accounts[.jellyfin],
                    account.address.host() == "127.0.0.1", account.address.port == 18792, account.username == "Fixture",
                    let film = library.films.first(where: { $0.episode == "S1 E1" }),
                    let list = library.shelves[.playlist]?.channels, list.count == 3
                else { throw Problem.setup }
                try await capture("home")
                let selection = Playback.Choice.film(film, account)
                if origin {
                    playback.play(
                        selection, audio: 1, captions: 3, at: 1120, startPaused: true, explicitSelection: true)
                    try await picture()
                    playback.toggle()
                    try await wait { playback.player.currentTime().seconds >= 1122 }
                    playback.toggle()
                    try await wait { playback.paused }
                } else {
                    playback.play(selection, startPaused: true)
                    try await picture()
                }
                let position = playback.player.currentTime().seconds
                guard abs(position - 1122) <= 2 else { throw Problem.progress }
                guard playback.ticket?.audioIndex == 1, playback.ticket?.captionIndex == 3 else {
                    throw Problem.selection
                }
                guard playback.displayedCaption == "Back at the lake" else { throw Problem.caption }
                try await capture("episode", seconds: position)
                playback.stop()
                await library.history?.flush()
                try await wait { playback.player.currentItem == nil }
                let confirmed = try await library.history?.startingPosition(film.itemID)
                guard let confirmed, abs(confirmed - position) < 2 else { throw Problem.progress }
                let measure = ProcessInfo.processInfo.arguments.contains("--measure-starts")
                if measure {
                    guard let movie = library.films.first(where: { $0.series == nil }) else { throw Problem.setup }
                    for attempt in 0...5 {
                        playback.play(.film(movie, account), at: 0)
                        try await moving("direct" + String(attempt))
                        guard playback.ticket?.direct == true else { throw Problem.selection }
                        playback.stop()
                        await library.history?.flush()
                    }
                }
                let guide = GuideSelection()
                guide.tune(list[0], within: Array(list.prefix(2)), library: library, playback: playback)
                try await moving("first")
                playback.step(forward: true, in: library)
                guard playback.selectedChannelID == list[1].id else { throw Problem.switching }
                try await moving("second")
                if measure {
                    for index in 2...10 {
                        playback.step(forward: true, in: library)
                        guard playback.selectedChannelID == list[index % 2].id else { throw Problem.switching }
                        try await moving("switch" + String(index))
                    }
                }
                playback.stop()
                try await library.connect(
                    Account(source: .xtream, address: "http://127.0.0.1:18791", username: "demo", secret: "demo"),
                    remember: false)
                guard let channels = library.shelves[.xtream]?.channels, let hls = channels.first,
                    !hls.requiresRelay
                else { throw Problem.setup }
                guide.tune(hls, within: channels, library: library, playback: playback)
                try await moving("hls")
                playback.stop()
                try await recovery(account, episode: film, guide: guide)
                await playback.finish()
                await library.endTemporarySessions()
                try signal("passed")
            } catch {
                let reason = (error as? Problem)?.rawValue ?? (error as? PlaybackIssue).map { String(describing: $0) }
                try? signal("failed-" + (reason ?? "playback"))
                await playback.finish()
                await library.endTemporarySessions()
            }
        }

        private func recovery(_ account: Account, episode: Film, guide: GuideSelection) async throws {
            guard let playlist = library.accounts[.playlist],
                let channel = library.shelves[.playlist]?.channels.last, !channel.requiresRelay,
                channel.current(at: .now) == nil
            else { throw Problem.setup }
            await library.toggle(channel)
            guard library.isFavourite(channel), let saved = library.shelves[.playlist] else { throw Problem.storage }
            // Exercise a new Keychain service, separate from the app's normal entries.
            let vault = Vault(service: "cloud.kater.player.check-" + UUID().uuidString)
            try await vault.save(playlist, shelf: saved)
            let restored = try await vault.restore(.playlist)
            try await vault.remove(.playlist)
            guard restored?.1.favourites.contains(channel.id) == true, try await vault.restore(.playlist) == nil
            else { throw Problem.storage }

            try await wait { !library.loading.contains(.jellyfin) }
            try await Jellyfin(account).logout()
            await library.refresh(.jellyfin)
            guard library.issues[.jellyfin] == .rejected else { throw Problem.isolation }
            try await capture("expired")
            guide.tune(channel, within: library.favourites, library: library, playback: playback)
            try await moving("withoutGuide")
            let password = try String(contentsOf: cache.appending(component: "local-fixture-password"), encoding: .utf8)
            let report = playback.reportSnapshot(library: library).text
            guard report.contains("Live stream"), report.contains("Sign in again"),
                ![password, account.username, channel.name, episode.name, "127.0.0.1", "http://"].contains(
                    where: report.contains)
            else { throw Problem.report }
            playback.stop()
            try await library.renew(password: password)
            guard library.issues[.jellyfin] == nil, library.isFavourite(channel),
                let resumed = library.resumed.first(where: { $0.itemID == episode.itemID }),
                abs(resumed.position - 1122) <= 2
            else { throw Problem.isolation }
            try await capture("restored")
        }

        private func wait(until done: () -> Bool) async throws {
            let since = ContinuousClock.now
            while !done() {
                if let issue = playback.issue { throw issue }
                guard since.duration(to: .now) < .seconds(60) else { throw Problem.timeout }
                try await Task.sleep(for: .milliseconds(50))
            }
        }

        private func picture() async throws {
            try await wait { playback.ready }
            try await wait { playback.displayedFrame == playback.startedAt }
        }

        private func moving(_ name: String) async throws {
            let sample = Task {
                // Capture only state codes and local durations while waiting for motion.
                let start = ContinuousClock.now
                let url = cache.appending(component: "local-fixture-buffer")
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1))
                    guard !Task.isCancelled else { return }
                    let player = playback.player
                    let item = player.currentItem
                    let buffered = item?.loadedTimeRanges.first?.timeRangeValue.duration.seconds ?? 0
                    let status = item?.status.rawValue ?? -1
                    let state = player.timeControlStatus.rawValue
                    let elapsed = start.duration(to: .now).components.seconds
                    let time = item?.currentTime().seconds ?? 0
                    var rows = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
                    rows += "\(name) \(elapsed) \(status) \(state) \(playback.ready) \(buffered) \(time)\n"
                    try? rows.write(to: url, atomically: true, encoding: .utf8)
                }
            }
            defer { sample.cancel() }
            let start = playback.startedAt
            try await picture()
            let elapsed = start.duration(to: .now).components
            let seconds = Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
            let before = playback.player.currentTime().seconds
            guard before.isFinite else { throw Problem.clock }
            try await wait { playback.player.currentTime().seconds >= before + 0.6 }
            guard start == playback.startedAt else { throw Problem.switching }
            try await capture(name, seconds: seconds)
        }

        private func signal(_ value: String) throws {
            try value.write(to: cache.appending(component: "local-fixture-step"), atomically: true, encoding: .utf8)
        }

        private func capture(_ name: String, seconds: Double = 0) async throws {
            try await Task.sleep(for: .milliseconds(name == "episode" ? 850 : 300))
            try signal(name + " " + String(seconds))
            let file = cache.appending(component: "local-fixture-ack")
            try await wait { (try? String(contentsOf: file, encoding: .utf8)) == name }
        }
    }
#endif
