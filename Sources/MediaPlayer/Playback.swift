import AVKit
import MediaCore
import SwiftUI

#if os(iOS) || os(tvOS)
    /// Keep slow route changes away from the main actor. Playback serializes
    /// teardown with the next tune and keeps the session across channel steps.
    private actor MovieAudio {
        private var active = false

        func activate() async throws {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .moviePlayback)
            #if compiler(>=6.4)
                if #available(iOS 27, tvOS 27, *) {
                    guard try await session.activate(options: []) else { throw PlaybackIssue.unsupported }
                } else {
                    try session.setActive(true)
                }
            #else
                try session.setActive(true)
            #endif
            active = true
        }

        func release() {
            guard active else { return }
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            active = false
        }
    }
#endif

@Observable @MainActor
final class Playback {
    enum Choice {
        case film(Film, Account)
        case channel(Channel, Account)
        var title: String {
            switch self {
            case .film(let film, _): film.name
            case .channel(let channel, _): channel.name
            }
        }
        var filmID: String? {
            if case .film(let film, _) = self { return film.id }
            return nil
        }
        var isLive: Bool {
            if case .channel = self { return true }
            return false
        }
    }

    private(set) var choice: Choice?
    var channelOrder = ChannelOrder()
    private(set) var selectedChannelID: String?
    private(set) var ticket: Ticket?
    private(set) var issue: PlaybackIssue?
    private(set) var audioChoice: AudioChoiceRequired?
    var reportFailed: Bool { currentHistory?.networkFailed == true || currentHistory?.storageFailed == true }
    var history: (() -> ProgressJournal?)?
    private var currentHistory: ProgressJournal?
    private(set) var ready = false
    #if os(iOS)
        var firstPicture: ContinuousClock.Instant?
    #endif
    private(set) var reconnecting = false
    private(set) var position = 0.0
    private(set) var seekPreview: Double?
    private var pendingSeek: Double?
    private var jump: Task<Void, Never>?
    private(set) var paused = false
    private(set) var fallback: String?
    private(set) var captions: Captions?
    var displayedCaption: String? { captions?.text(at: position) }
    let player = AVPlayer()
    #if os(iOS) || os(tvOS)
        private let movieAudio = MovieAudio()
    #endif
    #if os(iOS)
        @ObservationIgnored let controls = SystemPlayback()
        weak var library: Library?
    #endif
    @MainActor private final class InitialSeek {
        var completed: Bool?
    }

    private var operation: Task<Void, Never>?
    private var client: Jellyfin?
    private var audioGroup: AVMediaSelectionGroup?
    private var captionRequest: Task<Void, Never>?
    private var relay: LiveRelay?
    private var generation = UUID()
    private var began = false
    private(set) var startedAt = ContinuousClock.now
    #if os(tvOS)
        var showsTimeline = false
    #endif
    #if DEBUG && targetEnvironment(simulator)
        var displayedFrame: ContinuousClock.Instant?
        #if os(iOS)
            weak var displayLayer: AVPlayerLayer?
        #endif

        func recordFrame(start: ContinuousClock.Instant) {
            guard ProcessInfo.processInfo.arguments.contains("--local-fixtures"), startedAt == start,
                displayedFrame != start, let item = player.currentItem
            else { return }
            displayedFrame = start
            let elapsed = start.duration(to: .now).components
            let ms = elapsed.seconds * 1000 + elapsed.attoseconds / 1_000_000_000_000_000
            let seconds = item.currentTime().seconds
            guard seconds.isFinite else { return }
            let location = URL.cachesDirectory.appending(component: "local-fixture-frames")
            var frames = (try? String(contentsOf: location, encoding: .utf8)) ?? ""
            frames += "\(ticket?.method ?? "Live") \(ms) \(seconds)\n"
            try? frames.write(to: location, atomically: true, encoding: .utf8)
        }
    #endif
    var following: ((Film) -> Film?)?
    private(set) var nextEpisode: Film?
    private var segments: [MediaSegment] = []
    private var segmentRequest: Task<Void, Never>?
    var skipMarker: MediaSegment? {
        guard ready, let ticket else { return nil }
        return segments.first { $0.contains(position, duration: ticket.item.duration) }
    }
    var canPlayNext: Bool {
        guard ready, let film = ticket?.item, film.isEpisode,
            skipMarker?.kind == "Outro" || (film.duration > 30 && position >= film.duration - 30)
        else { return false }
        return following?(film) != nil
    }

    func playNextNow() {
        guard canPlayNext, let film = ticket?.item, let next = following?(film) else { return }
        offer(next, after: film)
        advance()
    }

    var didStop: ((String) -> Void)?
    var preferences: ((Film) -> TrackPreference?)?
    var didSelectTracks: ((Ticket) -> Void)?

    func play(
        _ selection: Choice, audio: Int? = nil, captions: Int? = nil, at seconds: Double? = nil,
        startPaused: Bool = false, explicitSelection: Bool = false, afterInterruption: Bool = false
    ) {
        let replaced: String?
        if began, case .film(let previous, _) = choice {
            if case .film(let current, _) = selection, previous.id == current.id {
                replaced = nil
            } else {
                replaced = previous.itemID
            }
        } else {
            replaced = nil
        }
        let version = choice?.filmID == selection.filmID ? ticket?.mediaSource ?? audioChoice?.source : nil
        nextEpisode = nil
        startedAt = .now
        #if os(tvOS)
            showsTimeline = false
        #endif
        let old = shutdown()
        if let replaced { didStop?(replaced) }
        generation = UUID()
        let id = generation
        choice = selection
        reconnecting = afterInterruption
        if case .channel(let channel, _) = selection {
            selectedChannelID = channel.id
        } else {
            selectedChannelID = nil
            channelOrder = ChannelOrder()
        }
        issue = nil
        fallback = nil
        position = seconds ?? 0
        paused = startPaused
        operation = Task {
            await old.value
            guard !Task.isCancelled, generation == id else { return }
            do {
                #if DEBUG && targetEnvironment(simulator)
                    if ProcessInfo.processInfo.arguments.contains("--local-fixtures"),
                        ProcessInfo.processInfo.arguments.contains("--slow-open")
                    {
                        try await Task.sleep(for: .seconds(30))
                    }
                #endif
                if afterInterruption { try await Task.sleep(for: .milliseconds(700)) }
                #if os(iOS) || os(tvOS)
                    try await movieAudio.activate()
                    try Task.checkCancellation()
                #endif
                let url: URL
                switch selection {
                case .film(var film, let account):
                    guard let journal = history?(), film.id.hasPrefix(account.id.uuidString + "/")
                    else { throw PlaybackIssue.rejected }
                    film.position = try await journal.startingPosition(film.itemID)
                    try Task.checkCancellation()
                    currentHistory = journal
                    let server = Jellyfin(account)
                    let preference = preferences?(film)
                    let result = try await server.prepare(
                        film, audio: audio, captions: captions, policy: ViewingPreferences.policy,
                        maxBitrate: ViewingPreferences.maxBitrate, mediaSource: version
                    ) { sound, text in
                        preference?.resolve(audio: sound, captions: text)
                            ?? ViewingPreferences.tracks(sound, text)
                    }
                    try Task.checkCancellation()
                    if result.missingPreference { fallback = "A saved track is unavailable. Check Audio & Subtitles." }
                    client = server
                    ticket = result
                    position = seconds ?? film.position
                    #if DEBUG && targetEnvironment(simulator)
                        if ProcessInfo.processInfo.arguments.contains("--local-fixtures"),
                            ProcessInfo.processInfo.arguments.contains("--end-episode"),
                            film.episode == "S1 E2"
                        {
                            position = max(0, film.duration - 3)
                        }
                    #endif
                    url = result.url
                case .channel(let channel, let account):
                    try await IPTV(account).checkAvailability()
                    try Task.checkCancellation()
                    if channel.requiresRelay {
                        let relay = LiveRelay()
                        self.relay = relay
                        url = try await relay.start(url: channel.url)
                    } else {
                        url = channel.url
                    }
                }
                try Task.checkCancellation()
                // Do not let device locale or a route change reselect a Jellyfin audio track.
                player.appliesMediaSelectionCriteriaAutomatically = selection.isLive
                var item = AVPlayerItem(url: url)
                if let original = ticket, original.direct, original.audio.count > 1, let client,
                    let track = original.audio.first(where: { $0.id == original.audioIndex })
                {
                    // Independent MP4 tracks can play simultaneously if there is no alternate group.
                    // Ambiguous/missing language tags also require one explicitly selected server stream.
                    let group = try await item.asset.loadMediaSelectionGroup(for: .audible)
                    try Task.checkCancellation()
                    if let group, group.options.count == original.audio.count, let option = Self.option(group, track) {
                        audioGroup = group
                        item.select(option, in: group)
                    } else {
                        let single = try await client.prepare(
                            original.item, audio: track.id,
                            captions: original.captionIndex, requireStream: true, policy: ViewingPreferences.policy,
                            maxBitrate: ViewingPreferences.maxBitrate,
                            mediaSource: original.mediaSource)
                        try Task.checkCancellation()
                        ticket = single
                        item = AVPlayerItem(url: single.url)
                    }
                }
                #if os(iOS)
                    player.allowsExternalPlayback = true
                    player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
                    controls.prepare(item, for: selection)
                #endif
                // Queue the resume point before AVPlayer starts requesting HLS segments.
                let seek = InitialSeek()
                if position > 0, !selection.isLive {
                    let target = CMTime(seconds: position, preferredTimescale: 600)
                    item.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { finished in
                        Task { @MainActor in seek.completed = finished }
                    }
                } else {
                    seek.completed = true
                }
                player.replaceCurrentItem(with: item)
                if let ticket { loadCaptions(for: ticket, item: item) }
                var beganEarly = false
                if let relay, !startPaused {
                    beganEarly = try await LiveStart.beginBuffered(player: player, item: item, relay: relay)
                }
                let since = ContinuousClock.now
                while item.status == .unknown || (item.status == .readyToPlay && seek.completed == nil) {
                    if let relay, let issue = await relay.issue { throw issue }
                    try Task.checkCancellation()
                    guard since.duration(to: .now) < .seconds(20) else {
                        throw selection.isLive ? PlaybackIssue.offline : PlaybackIssue.startupTimeout
                    }
                    try await Task.sleep(for: .milliseconds(50))
                }
                try Task.checkCancellation()
                guard item.status == .readyToPlay else { throw Self.playbackError(item) }
                if let relay, !beganEarly {
                    try await relay.prepareForPlayback()
                    try Task.checkCancellation()
                }
                if seek.completed == false {
                    let target = CMTime(seconds: position, preferredTimescale: 600)
                    let timeout = Task {
                        try await Task.sleep(for: .seconds(20))
                        if generation == id && !ready { item.cancelPendingSeeks() }
                    }
                    let moved = await item.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
                    timeout.cancel()
                    try Task.checkCancellation()
                    if !moved { throw PlaybackIssue.startupTimeout }
                }
                ready = true
                reconnecting = false
                if explicitSelection, let ticket { didSelectTracks?(ticket) }
                if !startPaused && !beganEarly { player.play() }
                #if os(iOS)
                    controls.start(self)
                #endif
                began = true
                report(.play, saveSelection: explicitSelection)
                if let client, let itemID = ticket?.item.itemID {
                    segmentRequest = Task { [weak owner = self] in
                        let markers = try? await client.segments(for: itemID)
                        if !Task.isCancelled && owner?.generation == id { owner?.segments = markers ?? [] }
                    }
                }
                var lastSync = ContinuousClock.now
                var lastMovement = ContinuousClock.now
                while !Task.isCancelled {
                    try await Task.sleep(for: .milliseconds(self.captions == nil ? 250 : 80))
                    if let relay, let issue = await relay.issue { throw issue }
                    try Task.checkCancellation()
                    if item.status == .failed { throw Self.playbackError(item) }
                    let time = item.currentTime().seconds
                    if time.isFinite, time >= 0, time != position {
                        lastMovement = .now
                        position = time
                    }
                    let stopped = player.timeControlStatus == .paused
                    if stopped, !selection.isLive, item.duration.seconds.isFinite,
                        time + 0.2 >= item.duration.seconds
                    {
                        if case .film(let film, _) = selection, let next = following?(film) {
                            offer(next, after: film)
                        } else {
                            stop()
                        }
                        return
                    }
                    if stopped || (paused && !stopped) { lastMovement = .now }
                    if lastMovement.duration(to: .now) > .seconds(20) { throw PlaybackIssue.offline }
                    if paused != stopped || lastSync.duration(to: .now) >= .seconds(10) {
                        paused = stopped
                        #if os(iOS)
                            controls.update(self)
                        #endif
                        report(.progress)
                        lastSync = .now
                    }
                }
            } catch {
                guard !Task.isCancelled, generation == id else { return }
                audioChoice = error as? AudioChoiceRequired
                let failure: PlaybackIssue =
                    audioChoice == nil ? (error as? PlaybackIssue ?? .offline) : .audioConversionRequired
                // One reconnect only after an established, playing channel drops.
                // Busy, missing and rejected sources always need an explicit action.
                if selection.isLive, began, !paused, !afterInterruption, failure == .offline {
                    play(selection, afterInterruption: true)
                    return
                }
                captionRequest?.cancel()
                self.issue = failure
                reconnecting = false
                ready = false
                if began {
                    report(.stop)
                    began = false
                }
                #if os(iOS)
                    controls.end()
                #endif
                player.replaceCurrentItem(with: nil)
                endStream()
                await relay?.stop()
                #if os(iOS) || os(tvOS)
                    await movieAudio.release()
                #endif
            }
        }
    }

    // Fetching a whole WebVTT track must never hold up video startup. Only
    // the most recent request may publish cues or change native selection.
    private func loadCaptions(for ticket: Ticket, item: AVPlayerItem) {
        captionRequest?.cancel()
        captions = nil
        let track = ticket.captions.first { $0.id == ticket.captionIndex }
        guard ticket.direct || track != nil else { return }
        let id = generation
        captionRequest = Task { [weak self, client] in
            var group: AVMediaSelectionGroup?
            if ticket.direct {
                group = try? await item.asset.loadMediaSelectionGroup(for: .legible)
                guard !Task.isCancelled, self?.generation == id else { return }
                if let group { item.select(nil, in: group) }
            }
            guard let track else { return }
            if track.IsTextSubtitleStream == true, let fetched = try? await client?.subtitles(ticket) {
                guard !Task.isCancelled, self?.generation == id else { return }
                self?.captions = fetched
                return
            }
            guard !Task.isCancelled, self?.generation == id else { return }
            if let group, let option = Self.option(group, track) {
                item.select(option, in: group)
            } else {
                self?.fallback = "These subtitles are unavailable without embedding them in the video."
            }
        }
    }

    private static func option(_ group: AVMediaSelectionGroup, _ track: Track) -> AVMediaSelectionOption? {
        guard let code = Track.languageCode(track.Language) else { return nil }
        let candidates = group.options.filter { option in
            guard let tag = option.extendedLanguageTag ?? option.locale?.identifier else { return false }
            return Track.languageCode(tag) == code
        }
        let exact = candidates.filter { option in
            option.hasMediaCharacteristic(.containsOnlyForcedSubtitles) == (track.IsForced == true)
                && option.hasMediaCharacteristic(.transcribesSpokenDialogForAccessibility)
                    == (track.IsHearingImpaired == true)
        }
        if track.Type == "Audio" { return exact.count == 1 ? exact.first : nil }
        return exact.first ?? candidates.first
    }

    private static func playbackError(_ item: AVPlayerItem) -> PlaybackIssue {
        switch item.errorLog()?.events.last?.errorStatusCode {
        case 401?, 403?: .rejected
        case 429?, 409?, 453?, 509?: .busy
        case 404?, 410?: .missing
        default: .unsupported
        }
    }

    private func report(_ event: Jellyfin.Event, saveSelection: Bool = false) {
        guard let ticket else { return }
        currentHistory?.submit(
            event, ticket: ticket, seconds: position, paused: paused || event == .stop, saveSelection: saveSelection)
    }

    func toggle() {
        if player.timeControlStatus == .paused { player.play() } else { player.pause() }
    }

    func seek(_ delta: Double) {
        guard ready, let item = player.currentItem, delta.isFinite else { return }
        let current = item.currentTime().seconds
        let base = pendingSeek ?? (current.isFinite ? current : position)
        seek(to: base + delta)
    }

    func seek(to seconds: Double) {
        guard ready, let ticket, let item = player.currentItem, seconds.isFinite else { return }
        let end = ticket.item.duration > 0 ? ticket.item.duration : item.duration.seconds
        guard end.isFinite, end > 0 else { return }
        let target = min(end, max(0, seconds))
        jump?.cancel()
        pendingSeek = target
        seekPreview = target
        let id = generation
        jump = Task {
            // Multiple rapid keystrokes must accumulate even while AVPlayer
            // is still displaying an older frame or waiting on a new segment.
            guard !Task.isCancelled, generation == id else { return }
            let moved = await item.seek(
                to: CMTime(seconds: target, preferredTimescale: 600),
                toleranceBefore: .zero, toleranceAfter: .zero)
            guard !Task.isCancelled, generation == id, player.currentItem === item else { return }
            pendingSeek = nil
            let actual = item.currentTime().seconds
            if moved, actual.isFinite, actual >= 0 {
                position = actual
                #if os(iOS)
                    controls.update(self)
                #endif
                seekPreview = actual
                if paused { report(.progress) }
                try? await Task.sleep(for: .milliseconds(1200))
            }
            if !Task.isCancelled && generation == id { seekPreview = nil }
        }
    }

    func chooseAudio(_ track: Track) {
        guard let choice, let audioChoice, audioChoice.tracks.contains(track) else { return }
        play(choice, audio: track.id, captions: audioChoice.captions, startPaused: paused, explicitSelection: true)
    }

    func retry() {
        if let choice {
            play(
                choice, audio: ticket?.audioIndex, captions: ticket?.captionIndex, at: ticket == nil ? nil : position,
                startPaused: paused)
        }
    }

    func changeTracks(audio: Int?, captions: Int) {
        guard ready, let choice, let ticket, let item = player.currentItem else { return }
        let selected = ticket.audio.first { $0.id == audio }
        guard selected != nil || ticket.audio.isEmpty,
            captions == -1 || ticket.captions.contains(where: { $0.id == captions })
        else { return }
        if selected?.canCopyAudio == false && ViewingPreferences.policy == .never {
            fallback = PlaybackIssue.audioConversionRequired.localizedDescription
            return
        }
        fallback = nil
        let native = selected.flatMap { track in audioGroup.flatMap { Self.option($0, track) } }
        if audio == ticket.audioIndex || native != nil {
            if let native, let audioGroup, audio != ticket.audioIndex { item.select(native, in: audioGroup) }
            let updated = ticket.selecting(audio: audio, captions: captions)
            self.ticket = updated
            if captions != ticket.captionIndex { loadCaptions(for: updated, item: item) }
            didSelectTracks?(updated)
            report(.progress, saveSelection: true)
            return
        }
        let current = player.currentTime().seconds
        let target = pendingSeek ?? (current.isFinite && current >= 0 ? current : position)
        play(
            choice, audio: audio, captions: captions, at: target, startPaused: player.timeControlStatus == .paused,
            explicitSelection: true)
    }

    private func endStream() {
        guard let ticket, !ticket.direct, let client else { return }
        // Do not block a new selection on the previous server job.
        Task { await client.endStream(ticket) }
    }

    @discardableResult private func shutdown() -> Task<Void, Never> {
        let old = operation
        old?.cancel()
        player.currentItem?.cancelPendingSeeks()
        audioGroup = nil
        audioChoice = nil
        captionRequest?.cancel()
        captionRequest = nil
        segmentRequest?.cancel()
        segmentRequest = nil
        segments = []
        jump?.cancel()
        jump = nil
        let requested = pendingSeek
        pendingSeek = nil
        seekPreview = nil
        let live = choice?.isLive == true
        let stream = relay
        let wasPlaying = began
        if began {
            if let requested {
                position = requested
            } else if let current = player.currentItem?.currentTime().seconds, current.isFinite, current >= 0 {
                position = current
            }
            report(.stop)
            began = false
        }
        currentHistory = nil
        #if os(iOS)
            controls.end()
        #endif
        player.pause()
        player.replaceCurrentItem(with: nil)
        if issue == nil { endStream() }
        captions = nil
        ticket = nil
        client = nil
        relay = nil
        ready = false
        return Task {
            await old?.value
            await stream?.stop()
            if live && (wasPlaying || stream != nil) { try? await Task.sleep(for: .milliseconds(300)) }
        }
    }

    // Finish reporting the old episode exactly once, even if the viewer
    // stays on the end card or closes it without starting another stream.
    private func offer(_ next: Film, after previous: Film) {
        let ended = shutdown()
        generation = UUID()
        nextEpisode = next
        operation = Task {
            await ended.value
            #if os(iOS) || os(tvOS)
                await movieAudio.release()
            #endif
            didStop?(previous.itemID)
        }
    }

    func switchEpisode(to next: Film, in catalogue: Catalogue) {
        guard case .film(let current, let account) = choice, current.isEpisode, next.isEpisode,
            let title = catalogue.title(for: current),
            title.id == catalogue.title(for: next)?.id, current.id != next.id,
            next.id.hasPrefix(account.id.uuidString + "/"), nextEpisode == nil
        else { return }
        // play() captures and reports the previous position synchronously.
        play(.film(next, account))
    }

    func advance() {
        guard let nextEpisode, case .film(_, let account) = choice,
            nextEpisode.id.hasPrefix(account.id.uuidString + "/")
        else { return }
        play(.film(nextEpisode, account))
    }

    func finish() async {
        didStop = nil
        if choice != nil { stop() }
        await operation?.value
        await history?()?.flush()
    }

    func stop() {
        generation = UUID()
        let ended = shutdown()
        let endedItem = if case .film(let film, _) = choice, nextEpisode == nil { film.itemID } else { nil as String? }
        nextEpisode = nil
        choice = nil
        reconnecting = false
        channelOrder = ChannelOrder()
        operation = Task {
            await ended.value
            #if os(iOS) || os(tvOS)
                await movieAudio.release()
            #endif
            if let endedItem { didStop?(endedItem) }
        }
    }
}

enum ViewingPreferences {
    static let autoplay = "playback.autoplay"
    static let audio = "playback.audio"
    static let subtitles = "playback.subtitles"
    static let bitrate = "playback.bitrate"
    static let transcoding = "playback.transcoding"
    static var policy: TranscodingPolicy {
        TranscodingPolicy(rawValue: UserDefaults.standard.string(forKey: transcoding) ?? "") ?? .never
    }
    static let languages = ["en", "de", "fr", "it", "es", "pt", "nl", "ja", "ko", "zh", "pl", "sv", "tr", "ar", "hi"]

    static var maxBitrate: Int? {
        let rate = UserDefaults.standard.integer(forKey: bitrate)
        return rate > 0 ? rate : nil
    }

    static func tracks(_ audioTracks: [Track], _ textTracks: [Track]) -> (audio: Int?, captions: Int?, missing: Bool) {
        let sound = UserDefaults.standard.string(forKey: audio) ?? "original"
        let text = UserDefaults.standard.string(forKey: subtitles) ?? "server"
        func choose(_ language: String, from tracks: [Track]) -> Int? {
            let code = Track.languageCode(language)
            return tracks.first {
                guard let lang = $0.Language, let code else { return false }
                return Track.languageCode(lang) == code
            }?.id
        }
        let audioID = sound == "original" ? nil : choose(sound, from: audioTracks)
        let subtitleID = text == "off" ? -1 : (text == "server" ? nil : choose(text, from: textTracks))
        return (audioID, subtitleID, (sound != "original" && audioID == nil) || (text != "server" && subtitleID == nil))
    }
}
