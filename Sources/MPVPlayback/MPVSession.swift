import AVFoundation
import MediaCore
import MPVUI
import SwiftUI

private extension Duration {
    var time: Double {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}

/// A single file or live session. The controller owns its lifetime, independently
/// of the SwiftUI surface (which can move between windows).
@Observable @MainActor
public final class MPVSession {
    private let player: MPVPlayer
    private var subtitles: Task<Void, Never>?
    public private(set) var text: String?
    public var duration: Double { player.duration.time }
    public var position: Double { player.position.time }
    public var paused: Bool { player.isPaused }
    public var ended: Bool { player.state == .ended }
    public var failed: Bool { player.state.error != nil }
    public var hasFrame: Bool { player.hasVideoFrame }
    public var rate: Double { player.playbackRate }
    public var buffered: Double { player.bufferStatus.bufferedDurationAhead.time }
    public var hardwareDecoder: String? { player.mediaInformation.hardwareDecoder }
    public var audioCodec: String? { player.mediaInformation.audioCodec }
    public var selectedAudioIndex: Int? { player.audioTracks.first(where: { $0.isSelected })?.sourceStreamIndex }

    private let certificate: URL?
    private let input: LiveInput?
    private let renderer = LiveRenderer()
    @ObservationIgnored private var timingTask: Task<Void, Never>?
    @ObservationIgnored private var manualDelayMS = 0
    @ObservationIgnored private var timingGeneration = 0
    @ObservationIgnored private var settlingUntil = ContinuousClock.now
    @ObservationIgnored private weak var lastLayer: AVSampleBufferDisplayLayer?
    public private(set) var liveTiming = LiveTiming()
    public var liveIssue: PlaybackIssue? {
        guard let input else { return nil }
        // Continuous responses can end cleanly at the HTTP layer. A paused
        // decoder will never drain its cache and report this on its own.
        if input.issue == .offline, !paused, buffered > 0.5 { return nil }
        return input.issue ?? (input.finished && paused ? .offline : nil)
    }
    public var liveWindow: ClosedRange<Double>? {
        guard input != nil, let range = player.bufferStatus.seekableRanges.last else { return nil }
        return max(0, range.lowerBound.time)...max(0, range.upperBound.time)
    }

    public convenience init(muted: Bool, ticket: Ticket, matchDisplay: Bool = true) throws {
        try self.init(muted: muted, root: ticket.playbackAnchor, input: nil, matchDisplay: matchDisplay, ticket: ticket)
    }

    public convenience init(muted: Bool, liveURL: URL, extendedWindow: Bool) throws {
        try self.init(muted: muted, root: nil, input: LiveInput(url: liveURL), extendedWindow: extendedWindow)
    }

    static func dolbyPolicy(profile: Int?, base: Int?) -> MPVDolbyVisionPolicy {
        // Only a Profile 7 source with an HDR10 base is eligible. The
        // compatibility path discards the enhancement layer locally.
        profile == 7 && base == 6 ? .profile7Compatibility : .strict
    }

    static var startupOptions: [String: String] {
        var options = [
            "config": "no", "sub-auto": "no", "audio-file-auto": "no",
            "tls-verify": "yes", "save-position-on-quit": "no",
            "access-references": "no", "cache-on-disk": "no",
        ]
        #if os(macOS)
            // load-scripts only covers user scripts. Disable each built-in too
            // before mpv initializes LuaJIT under the Mac hardened runtime.
            // iOS and tvOS builds reject scripting options altogether.
            for option in [
                "load-scripts", "osc", "ytdl", "load-stats-overlay", "load-console",
                "load-auto-profiles", "load-select", "load-positioning", "load-commands", "load-context-menu",
            ] {
                options[option] = "no"
            }
        #endif
        return options
    }

    private init(muted: Bool, root: Data?, input: LiveInput?, extendedWindow: Bool = false,
                 matchDisplay: Bool = true, ticket: Ticket? = nil) throws {
        self.input = input
        let live = input != nil
        var options = Self.startupOptions
        if live {
            // The input is a continuous transport stream, never a playlist or a file.
            options["demuxer"] = "lavf"
            options["demuxer-lavf-format"] = "mpegts"
            options["demuxer-lavf-analyzeduration"] = "0.2"
            // Joining between keyframes produces decode errors until the next
            // random-access point. Give VideoToolbox a chance to acquire it.
            options["hwdec-software-fallback"] = "100"
            options["demuxer-lavf-probesize"] = "524288"
            options["sid"] = "no"
            // The AVFoundation audio renderer queues two seconds on a live
            // source. Prefer the device output with a shorter audio queue.
            #if os(macOS)
                options["ao"] = "coreaudio,avfoundation"
            #else
                options["ao"] = "audiounit,avfoundation"
                #if os(iOS)
                    // AudioUnit otherwise re-enables mixing after activation,
                    // which prevents iOS from making Kater the Now Playing app.
                    options["audio-exclusive"] = "yes"
                #endif
            #endif
            options["audio-buffer"] = "0.2"
            // Keep the audio clock as master. mpv corrects timestamp drift
            // continuously and can skip late pictures without discarding audio.
            options["video-sync"] = "audio"
            options["framedrop"] = "vo"
            options["initial-audio-sync"] = "yes"
        }
        if let root {
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pem")
            let base64 = root.base64EncodedString(options: [.lineLength64Characters, .endLineWithLineFeed])
            let pem = "-----BEGIN CERTIFICATE-----\n" + base64 + "\n-----END CERTIFICATE-----\n"
            try pem.write(to: file, atomically: true, encoding: .ascii)
            certificate = file
            options["tls-ca-file"] = file.path
        } else {
            certificate = nil
        }
        let budget = MediaBudget.current.playbackBytes(live: live, extended: extendedWindow)
        let video = ticket?.version?.video
        let highRate = (ticket?.version?.bitrate ?? 0) > 45_000_000 && ticket?.url.isFileURL == false
        let config = MPVPlayerConfiguration(
            additionalOptions: options,
            audio: .init(audioSession: .hostManaged),
            automaticallyPlays: false,
            cache: .init(mode: live ? .enabled : .automatic, maximumBytes: Int64(budget.ahead),
                maximumBackBytes: Int64(budget.behind)),
            // Preserve field cadence on flagged broadcasts and recordings.
            // Avoid forcing progressive VideoToolbox frames through a software filter.
            deinterlace: .init(mode: .automatic),
            displayMatching: live || !matchDisplay ? .disabled : .automatic,
            dolbyVisionPolicy: Self.dolbyPolicy(profile: video?.DvProfile, base: video?.DvBlSignalCompatibilityId),
            hardwareDecoding: .automatic,
            initialBufferDuration: live ? .milliseconds(120) : MPVPlayerConfiguration.defaultInitialBufferDuration,
            logLevel: .none,
            networkCacheDuration: live ? .seconds(4) : MPVPlayerConfiguration.defaultNetworkCacheDuration,
            rebufferDuration: live ? .milliseconds(650) : highRate ? .seconds(2) : MPVPlayerConfiguration.defaultRebufferDuration,
            videoOutput: .sampleBuffer)
        player = MPVPlayer(configuration: config)
        player.setMuted(muted)
        if live { return }
        player.setTextSubtitleInterceptionEnabled(true)
        let stream = player.makeTextSubtitleStream()
        subtitles = Task { [weak self] in
            for await cue in stream {
                guard !Task.isCancelled, let self else { return }
                self.text = cue.isEmpty ? nil : cue.text
            }
        }
    }

    deinit {
        timingTask?.cancel()
        if let certificate { try? FileManager.default.removeItem(at: certificate) }
    }

    public func surface(fill: Bool = false) -> some View {
        let aspect = player.mediaInformation.presentationDimensions?.aspectRatio
        return MPVVideoPlayer(player: player)
            .background {
                if input != nil {
                    LiveRendererAnchor(renderer: renderer).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .aspectRatio(aspect.map { CGFloat($0) }, contentMode: fill ? .fill : .fit)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
    }

    /// Open paused so an audio track alone cannot dismiss the loading screen.
    public func openLive() async throws {
        guard let input else { throw PlaybackIssue.unsupported }
        try Task.checkCancellation()
        input.start()
        var loading = false
        let deadline = ContinuousClock.now + .seconds(12)
        while true {
            try Task.checkCancellation()
            if let issue = input.issue { throw issue }
            if !loading, let independent = input.independentStart {
                // mpv retains the initial packets for software replay only up to
                // a threshold of 32. Preserve a lone keyframe if hardware rejects
                // the stream. Midstream joins need the longer grace above.
                if independent { player.setProperty("hwdec-software-fallback", to: "32") }
                player.load(input.source, playAutomatically: false)
                loading = true
            }
            if player.state.isTerminal { throw PlaybackIssue.unsupported }
            if player.isPlaybackReady && player.hasVideoFrame {
                monitorTiming()
                return
            }
            if ContinuousClock.now >= deadline { throw PlaybackIssue.startupTimeout }
            try await Task.sleep(for: .milliseconds(15))
        }
    }

    /// Keep playback paused until the requested audio is selected. Never
    /// start with mpv's default language and correct it after sound begins.
    public func open(_ ticket: Ticket, at seconds: Double) async throws {
        guard ticket.direct, ticket.engine == .mpv else { throw PlaybackIssue.unsupported }
        player.load(ticket.url, playAutomatically: false, startTime: .seconds(max(0, seconds)))
        let deadline = ContinuousClock.now + .seconds(20)
        while !player.isPlaybackReady || !player.hasVideoFrame {
            try Task.checkCancellation()
            if player.state.isTerminal { throw PlaybackIssue.unsupported }
            if ContinuousClock.now > deadline { throw PlaybackIssue.startupTimeout }
            try await Task.sleep(for: .milliseconds(40))
        }
        try await selectAudio(ticket)
        try Task.checkCancellation()
        if seconds > 0, abs(position - seconds) > 1 {
            _ = try await seek(to: seconds)
        }
        #if os(tvOS)
            #if DEBUG && targetEnvironment(simulator)
                let args = ProcessInfo.processInfo.arguments
                if args.contains("--local-fixtures"), args.contains("--stall-display-match"),
                   player.configuration.displayMatching != .disabled {
                    throw DisplaySwitchTimeout()
                }
            #endif
            // A resume seek can change the video parameters. Hand off only
            // after the selected tracks and the requested frame are ready.
            try await Self.prepareDisplay(
                isSwitching: { self.player.isDisplayModeSwitchInProgress },
                prepare: { await self.player.prepareDisplayMatching(timeout: $0) }
            )
        #endif
    }

    /// A stalled HDMI transition says nothing about the file or its codecs.
    public struct DisplaySwitchTimeout: Error {}

    /// A held clock cannot present the decoded frame. Retire that player and
    /// retry the same file once in the current TV mode. The replacement still
    /// has to produce a real frame and the requested audio before reporting.
    public static func openWithDisplayRecovery(
        _ open: (_ matchDisplay: Bool) async throws -> MPVSession
    ) async throws -> MPVSession {
        try Task.checkCancellation()
        do { return try await open(true) }
        catch is DisplaySwitchTimeout {
            try Task.checkCancellation()
            return try await open(false)
        }
    }

    // MPVUI holds the native clock independently of the user's pause intent.
    // A timed-out preparation can leave that hold set after AVKit retires.
    // Re-entering preparation re-reads the owning window's display manager
    // even if the mode-switch-end notification was missed. Each retry allows
    // MPVUI's 500 ms settling period to complete on the same paused surface.
    static func prepareDisplay(
        isSwitching: () -> Bool,
        prepare: (Duration) async -> MPVDisplayMatchingPreparationResult
    ) async throws {
        for attempt in 0...9 {
            try Task.checkCancellation()
            let result = await prepare(attempt == 0 ? .seconds(3) : .seconds(1))
            try Task.checkCancellation()
            guard isSwitching() else { return }
            guard result == .timedOut else { break }
        }
        throw DisplaySwitchTimeout()
    }

    /// Sidecars can occupy indices before the video in Jellyfin. Their
    /// indices never appear in the file. An unadjusted match may pick the
    /// next language or a commentary track even when both counts agree.
    static func localTrackIndex(
        selected: Int, sidecars: Int, ordinal: Int, embeddedCount: Int, fileIndices: [Int?]
    ) -> Int? {
        guard selected >= sidecars else { return nil }
        if let exact = fileIndices.firstIndex(of: selected - sidecars) { return exact }
        // Some demuxers only supply a per-type ordinal.
        guard fileIndices.count == embeddedCount, fileIndices.indices.contains(ordinal) else { return nil }
        return ordinal
    }

    private func localTrack(_ selected: Int, in sources: [Track], tracks: [MPVMediaTrack],
                            ticket: Ticket) -> MPVMediaTrack? {
        let embedded = sources.filter { $0.IsExternal != true }.sorted { $0.id < $1.id }
        let local = tracks.filter { !$0.isExternal }
        let sidecars = (ticket.audio + ticket.captions).filter { $0.IsExternal == true && $0.id < selected }
        guard let index = embedded.firstIndex(where: { $0.id == selected }),
              let offset = Self.localTrackIndex(selected: selected, sidecars: sidecars.count, ordinal: index,
                                                embeddedCount: embedded.count, fileIndices: local.map(\.sourceStreamIndex))
        else { return nil }
        let source = embedded[index]
        let match = local[offset]
        if let language = Track.languageCode(source.Language), let actual = Track.languageCode(match.language),
            actual != language { return nil }
        return match
    }

    public func selectAudio(_ ticket: Ticket) async throws {
        guard let index = ticket.audioIndex else { return }
        guard let track = localTrack(index, in: ticket.audio, tracks: player.audioTracks, ticket: ticket) else {
            throw PlaybackIssue.unavailableAudio
        }
        if !track.isSelected { player.selectTrack(track.id) }
        let deadline = ContinuousClock.now + .seconds(5)
        while !player.audioTracks.contains(where: { $0.id == track.id && $0.isSelected }) || audioCodec == nil {
            if player.state.isTerminal || ContinuousClock.now > deadline { throw PlaybackIssue.unavailableAudio }
            try await Task.sleep(for: .milliseconds(35))
        }
        try Task.checkCancellation()
    }

    /// Embedded text comes from the same demuxer as video. Styled and bitmap
    /// tracks stay in the native renderer. External text is handled by Kater.
    public func selectSubtitle(_ ticket: Ticket) -> Bool {
        let track = importedBitmaps[ticket.captionIndex]
            ?? localTrack(ticket.captionIndex, in: ticket.captions, tracks: player.subtitleTracks, ticket: ticket)
        if track == nil || player.selectedSubtitle()?.id != track?.id {
            text = nil
            player.selectSubtitle(track?.id)
        }
        return track != nil || ticket.captionIndex < 0
    }

    /// Import without selecting first. A late response cannot turn subtitles
    /// back on after the viewer has selected another track or turned them off.
    public func selectBitmap(_ subtitle: BitmapSubtitle, index: Int) async throws {
        try Task.checkCancellation()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathExtension(subtitle.fileExtension)
        try await Task.detached(priority: .userInitiated) {
            try subtitle.data.write(to: url, options: .withoutOverwriting)
        }.value
        defer { try? FileManager.default.removeItem(at: url) }
        try Task.checkCancellation()
        let result = try await player.loadExternalTrack(
            MPVExternalTrack(url: url, type: .subtitle, selection: .unselected))
        try Task.checkCancellation()
        guard result.tracks.count == 1, let track = result.tracks.first, track.isExternal,
              track.type == .subtitle, track.requiresSubtitleRenderer else { throw PlaybackIssue.invalidData }
        importedBitmaps[index] = track
        player.selectSubtitle(track.id)
    }

    @ObservationIgnored private var importedBitmaps = [Int: MPVMediaTrack]()

    public func setSound(_ mode: SoundPreset) {
        player.setProperty("af", to: mode.filter)
    }

    private func monitorTiming() {
        player.setDiagnosticsEnabled(true)
        timingTask?.cancel()
        timingTask = Task { [weak self] in
            var last = ContinuousClock.now
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                guard let self else { return }
                let now = ContinuousClock.now
                if now - last > .milliseconds(1500) { resetTiming() }
                last = now
                await sampleTiming()
            }
        }
    }

    private func sampleTiming() async {
        guard ContinuousClock.now >= settlingUntil else { return }
        guard player.state == .playing, !paused, rate == 1, player.hasVideoFrame else {
            resetTiming()
            return
        }
        let layer = renderer.layer(for: player)
        if lastLayer !== layer {
            resetTiming()
            lastLayer = layer
        }
        let generation = timingGeneration
        let metrics = await layer?.sampleBufferRenderer.videoPerformanceMetrics
        guard !Task.isCancelled, generation == timingGeneration, player.state == .playing, !paused else { return }
        let frames = metrics.flatMap {
            LiveVideoFrames(total: $0.totalNumberOfFrames, dropped: $0.numberOfDroppedFrames,
                accumulatedDelay: $0.totalAccumulatedFrameDelay)
        }
        let previous = liveTiming.automaticMS
        liveTiming.sample(frames, drift: player.playbackDiagnostics.audioVideoDriftSeconds)
        if previous != liveTiming.automaticMS { applyDelay() }
    }

    private func resetTiming(settling: Bool = false) {
        guard input != nil else { return }
        // MPVUI queues transport commands. Don't let a pre-pause or pre-seek
        // reading repopulate the baseline before that command takes effect.
        if settling { settlingUntil = .now + .seconds(1) }
        timingGeneration &+= 1
        let corrected = liveTiming.automaticMS != 0
        liveTiming = LiveTiming()
        if corrected { applyDelay() }
    }

    private func applyDelay() {
        player.setAudioDelay(.milliseconds(manualDelayMS + liveTiming.automaticMS))
    }

    public func setAudioDelay(_ ms: Int) {
        manualDelayMS = ms
        applyDelay()
    }
    public func setSubtitleDelay(_ ms: Int) { player.setSubtitleDelay(.milliseconds(ms)) }
    public func play() { player.play() }
    public func pause() {
        resetTiming(settling: true)
        player.pause()
    }
    public func setRate(_ rate: Double) { player.setPlaybackRate(rate) }

    public func seek(to seconds: Double) async throws -> Double {
        resetTiming(settling: true)
        let result = try await player.seekAndWait(to: .seconds(seconds))
        return result.position.time
    }

    public func waitForClose() async {
        guard let input else { return }
        await input.waitForClose()
        #if os(iOS)
            // PiP can still own the last video surface after a remote station
            // change. Keep the player alive through AVKit's didStop callback
            // so its deinit cannot re-enter MPVUI's overlay teardown.
            guard let pip = pictureInPicture else { return }
            let deadline = ContinuousClock.now + .seconds(3)
            while pip.isActive || pip.isTransitioning {
                guard !Task.isCancelled, ContinuousClock.now < deadline else { break }
                try? await Task.sleep(for: .milliseconds(50))
            }
            withExtendedLifetime(player) {}
        #endif
    }

    public func stop() {
        timingTask?.cancel()
        timingTask = nil
        input?.stop()
        subtitles?.cancel()
        subtitles = nil
        importedBitmaps.removeAll()
        player.stop()
        text = nil
    }

    #if os(iOS)
        private var pictureInPicture: MPVPictureInPictureController? {
            #if DEBUG && targetEnvironment(simulator)
                // Match MobileVideo's inline picture check after backgrounding.
                if ProcessInfo.processInfo.arguments.contains("--continuity") { return nil }
            #endif
            return player.pictureInPicture
        }

        public var canStartPiP: Bool { pictureInPicture?.isPossible == true }
        public func startPiP() { pictureInPicture?.start() }
    #endif
}
