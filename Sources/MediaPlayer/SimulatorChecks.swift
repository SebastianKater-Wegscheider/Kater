#if DEBUG && targetEnvironment(simulator)
    import AVKit
    import MediaCore
    import UIKit
    #if os(iOS)
        import CarPlay
        import MediaPlayer
    #endif

    /// A deterministic journey for the isolated loopback fixtures, independent
    /// of XCTest's UI process. Observe the actual SwiftUI root and AVKit surface.
    @MainActor
    struct SimulatorChecks {
        let library: Library
        let playback: Playback
        private let cache = URL.cachesDirectory
        private enum Problem: String, Error {
            case dashboard, metadata, mixedAudio, commands, background, detached, blackFrame, stalled, setup, timeout, clock,
                selection, progress, caption, switching, isolation, storage, report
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
                    // Let the player settle before the 18:40 subtitle and the 18:42 pause.
                    playback.play(
                        selection, audio: 1, captions: 3, at: 1114, startPaused: true, explicitSelection: true)
                    try await picture()
                    playback.toggle()
                    try await wait { playback.currentTime >= 1122 }
                    playback.toggle()
                    try await wait { playback.paused }
                } else {
                    playback.play(selection, startPaused: true)
                    try await picture()
                }
                let position = playback.currentTime
                guard abs(position - 1122) <= 2 else { throw Problem.progress }
                guard playback.ticket?.engine == .mpv, playback.ticket?.direct == true, playback.ticket?.audioIndex == 1, playback.ticket?.captionIndex == 3 else {
                    throw Problem.selection
                }
                try await wait { playback.displayedCaption == "Back at the lake" }
                #if os(iOS)
                    try checkMetadata(title: film.name, live: false)
                #endif
                try await capture("episode", seconds: position)
                #if os(iOS)
                    if checkContinuity {
                        try await background(paused: true)
                        try await checkSeeking(from: position)
                    }
                #endif
                playback.stop()
                #if os(iOS)
                    guard MPNowPlayingInfoCenter.default().nowPlayingInfo == nil else { throw Problem.metadata }
                #endif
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
                #if os(iOS)
                    try checkLiveStation(list[0].name, mpv: true)
                    if checkContinuity {
                        try await checkLiveControls()
                        try await background(paused: false)
                    }
                    playback.controls.perform(.next, on: playback)
                #else
                    playback.step(forward: true, in: library)
                #endif
                try await wait { playback.pendingChannel == nil }
                guard playback.selectedChannelID == list[1].id else { throw Problem.switching }
                try await moving("second")
                #if os(iOS)
                    try checkLiveStation(list[1].name, mpv: true)
                    if checkContinuity && !measure {
                        playback.controls.perform(.previous, on: playback)
                        try await wait { playback.pendingChannel == nil }
                        guard playback.selectedChannelID == list[0].id else { throw Problem.switching }
                        try await moving("previous")
                        try checkLiveStation(list[0].name, mpv: true)
                    }
                #endif
                if measure {
                    for index in 2...10 {
                        playback.step(forward: true, in: library)
                        try await wait { playback.pendingChannel == nil }
                        guard playback.selectedChannelID == list[index % 2].id else { throw Problem.switching }
                        try await moving("switch" + String(index))
                    }
                }
                playback.stop()
                try await library.connect(
                    Account(source: .xtream, address: "http://127.0.0.1:18791", username: "hls", secret: "demo"),
                    remember: false)
                guard let channels = library.shelves[.xtream]?.channels, let hls = channels.first,
                    !hls.requiresRelay
                else { throw Problem.setup }
                guide.tune(hls, within: channels, library: library, playback: playback)
                try await moving("hls")
                #if os(iOS)
                    try checkLiveStation(hls.name, mpv: false)
                #endif
                playback.stop()
                #if os(iOS)
                    guard MPNowPlayingInfoCenter.default().nowPlayingInfo == nil else { throw Problem.metadata }
                #endif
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
            #if os(iOS)
                try await dashboard(channel)
            #else
                guide.tune(channel, within: library.favourites, library: library, playback: playback)
                try await moving("withoutGuide")
            #endif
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
            #if os(iOS)
                let menu = CarMenu(library: library, playback: playback, video: true)
                let sections = menu.sections(limit: 4, sectionLimit: 2)
                guard sections.count == 2, let episodeRow = sections.last?.items.first as? CPListItem,
                    episodeRow.text == episode.name
                else { throw Problem.dashboard }
                if #available(iOS 26.4, *) {
                    guard let info = episodeRow.playbackConfiguration, info.duration.seconds > 1122,
                        abs(info.elapsedTime.seconds - 1122) <= 2
                    else { throw Problem.dashboard }
                }
            #endif
            try await capture("restored")
        }

        #if os(iOS)
            private var checkContinuity: Bool { ProcessInfo.processInfo.arguments.contains("--continuity") }

            private func checkMetadata(title: String, live: Bool) throws {
                let info = MPNowPlayingInfoCenter.default().nowPlayingInfo
                guard MPRemoteCommandCenter.shared().stopCommand.isEnabled == !live else { throw Problem.commands }
                guard info?[MPMediaItemPropertyTitle] as? String == title,
                    info?[MPNowPlayingInfoPropertyIsLiveStream] as? Bool == live,
                    (info?[MPMediaItemPropertyPlaybackDuration] == nil) == live,
                    playback.mpv != nil || playback.player.allowsExternalPlayback,
                    playback.mpv != nil || playback.player.audiovisualBackgroundPlaybackPolicy == .continuesIfPossible,
                    DisplayLabels.label("live https%3A%2F%2Fexample.invalid", fallback: "Live") == "Live"
                else { throw Problem.metadata }
            }

            private func checkLiveStation(_ title: String, mpv: Bool) throws {
                try checkMetadata(title: title, live: true)
                guard (playback.mpv != nil) == mpv else { throw Problem.selection }
                let rate = MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPNowPlayingInfoPropertyPlaybackRate]
                guard let rate = rate as? NSNumber, rate.floatValue > 0 else { throw Problem.metadata }
                let audio = AVAudioSession.sharedInstance()
                guard audio.category == .playback, !audio.categoryOptions.contains(.mixWithOthers) else {
                    throw Problem.mixedAudio
                }
            }

            private func checkLiveControls() async throws {
                let commands = MPRemoteCommandCenter.shared()
                guard commands.playCommand.isEnabled, commands.pauseCommand.isEnabled,
                    commands.togglePlayPauseCommand.isEnabled,
                    commands.nextTrackCommand.isEnabled, commands.previousTrackCommand.isEnabled
                else { throw Problem.commands }

                let start = playback.startedAt
                let channel = playback.selectedChannelID
                let center = MPNowPlayingInfoCenter.default()
                for (action, paused) in [(SystemPlayback.Action.pause, true), (.play, false), (.toggle, true), (.toggle, false)] {
                    playback.controls.perform(action, on: playback)
                    try await wait {
                        guard let rate = center.nowPlayingInfo?[MPNowPlayingInfoPropertyPlaybackRate] as? NSNumber
                        else { return false }
                        return playback.paused == paused && (paused ? rate.floatValue == 0 : rate.floatValue > 0)
                    }
                    guard playback.startedAt == start, playback.selectedChannelID == channel else { throw Problem.switching }
                }
            }

            private func checkSeeking(from start: Double) async throws {
                let item = playback.player.currentItem
                let controls = playback.controls
                for (action, offset) in [(SystemPlayback.Action.skip, 10.0), (.back, 0), (.scrub, -3), (.scrub, 0)] {
                    let target = start + offset
                    controls.perform(action, on: playback, seconds: target)
                    try await wait {
                        let time =
                            MPNowPlayingInfoCenter.default().nowPlayingInfo?[
                                MPNowPlayingInfoPropertyElapsedPlaybackTime] as? Double
                        return abs((time ?? 0) - target) < 0.25 && abs(playback.position - target) < 0.25
                    }
                    guard playback.paused, playback.player.currentItem === item else { throw Problem.metadata }
                }
            }

            // The runner brings Settings forward on this disposable device.
            // Compare the active player's clock while the actual app is in background.
            private func background(paused: Bool) async throws {
                let item = playback.player.currentItem
                let session = playback.mpv
                guard (item != nil || session != nil), playback.paused == paused else {
                    throw Problem.background
                }
                let name = paused ? "paused" : "playing"
                let before: Double
                if paused {
                    // A paused app may be suspended before its next async poll.
                    // Write the acknowledgement on the lifecycle callback itself.
                    before = playback.currentTime
                    let step = cache.appending(component: "local-fixture-step")
                    let center = NotificationCenter.default
                    let observer = center.addObserver(
                        forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
                    ) { _ in
                        try? "pausedEntered".write(to: step, atomically: true, encoding: .utf8)
                    }
                    defer { center.removeObserver(observer) }
                    try signal("pausedLeave")
                    try await wait {
                        (try? String(contentsOf: step, encoding: .utf8)) == "pausedEntered"
                            && UIApplication.shared.applicationState == .active
                    }
                } else {
                    try signal("playingLeave")
                    try await wait { UIApplication.shared.applicationState == .background }
                    before = playback.currentTime
                    try await Task.sleep(for: .seconds(5))
                    let change = playback.currentTime - before
                    guard UIApplication.shared.applicationState == .background,
                        playback.playingRate > 0, change >= 4
                    else { throw Problem.background }
                    try signal("playingEntered " + String(change))
                    try await wait { UIApplication.shared.applicationState == .active }
                }
                let delta = playback.currentTime - before
                guard playback.player.currentItem === item, playback.mpv === session, playback.paused == paused,
                    paused ? abs(delta) < 0.25 : delta >= 4
                else { throw Problem.background }
                try await capture(name + "Returned", seconds: delta)
                if !paused {
                    try await Task.sleep(for: .seconds(3))
                    guard playback.currentTime >= before + delta + 2 else { throw Problem.stalled }
                    if let session {
                        guard playback.mpv === session, session.hasFrame else { throw Problem.blackFrame }
                    } else {
                        guard let view = playback.displayLayer, view.player?.currentItem === item else { throw Problem.detached }
                        guard view.isReadyForDisplay else { throw Problem.blackFrame }
                    }
                    try await capture("picture")
                }
            }

            private func dashboard(_ channel: Channel) async throws {
                let audio = CarMenu(library: library, playback: playback, video: false)
                let video = CarMenu(library: library, playback: playback, video: true)
                func row(_ menu: CarMenu) throws -> CPListItem {
                    let sections = menu.sections(limit: 4, sectionLimit: 2)
                    guard sections.count == 1, sections.first?.items.count == 1,
                        let item = sections.first?.items.first as? CPListItem,
                        item.text == channel.name, item.isEnabled, item.handler != nil
                    else { throw Problem.dashboard }
                    return item
                }
                let listen = try row(audio)
                let watch = try row(video)
                if #available(iOS 26.4, *) {
                    guard listen.playbackConfiguration?.preferredPresentation == .audio,
                        watch.playbackConfiguration?.preferredPresentation == .video,
                        watch.playbackConfiguration?.duration == .zero,
                        watch.playbackConfiguration?.playbackAction == .play
                    else { throw Problem.dashboard }
                }
                guard playback.choice == nil else { throw Problem.dashboard }
                watch.handler?(watch, {})
                try await wait { playback.selectedChannelID == channel.id }
                try await moving("withoutGuide")
                let original = playback.player.currentItem
                let pause = try row(video)
                guard pause.isPlaying else { throw Problem.dashboard }
                pause.handler?(pause, {})
                try await wait { playback.paused }
                let resume = try row(audio)
                resume.handler?(resume, {})
                try await wait { !playback.paused }
                guard playback.player.currentItem === original else { throw Problem.dashboard }
                try checkMetadata(title: channel.name, live: true)
            }
        #endif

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
                    let buffered = playback.mpv?.buffered ?? item?.loadedTimeRanges.first?.timeRangeValue.duration.seconds ?? 0
                    let status = item?.status.rawValue ?? -1
                    let state = player.timeControlStatus.rawValue
                    let elapsed = start.duration(to: .now).components.seconds
                    let time = playback.currentTime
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
            let before = playback.currentTime
            guard before.isFinite else { throw Problem.clock }
            try await wait { playback.currentTime >= before + 0.6 }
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
