import AVKit
import VideoToolbox
import MediaCore
#if KATER_IOS15
    import enum MediaCore.ContinuousClock
    import struct MediaCore.Duration
#endif
import SwiftUI
#if !KATER_AV_ONLY && !KATER_LGPL
    import MPVPlayback
#endif

/// The non-AVKit surface shares the same controls, progress journal and
/// session lifetime. Standalone AVFoundation test probes link only MediaCore.
@MainActor protocol DirectSession: AnyObject {
    var position: Double { get }
    var paused: Bool { get }
    var ended: Bool { get }
    var failed: Bool { get }
    var hasFrame: Bool { get }
    var duration: Double { get }
    var liveWindow: ClosedRange<Double>? { get }
    var liveIssue: PlaybackIssue? { get }
    var liveTiming: LiveTiming { get }
    func waitForClose() async
    var rate: Double { get }
    var buffered: Double { get }
    var hardwareDecoder: String? { get }
    var text: String? { get }
    func play()
    func pause()
    func stop()
    func setRate(_ rate: Double)
    func setAudioDelay(_ ms: Int)
    func setSound(_ mode: SoundPreset)
    func setSubtitleDelay(_ ms: Int)
    func seek(to seconds: Double) async throws -> Double
    func selectAudio(_ ticket: Ticket) async throws
    func selectSubtitle(_ ticket: Ticket) -> Bool
    func selectBitmap(_ subtitle: BitmapSubtitle, index: Int) async throws
    func video(fill: Bool) -> AnyView
    #if os(iOS)
        var canStartPiP: Bool { get }
        func startPiP()
    #endif
}
#if !KATER_AV_ONLY
    extension MPVSession: DirectSession {
        func video(fill: Bool) -> AnyView { AnyView(surface(fill: fill)) }
    }
#endif

#if os(iOS) || os(tvOS)
    /// Keep slow route changes away from the main actor. Playback serializes
    /// teardown with the next tune and keeps the session across channel steps.
    private actor MovieAudio {
        private var active = false

        func activate() async throws {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .moviePlayback)
            try session.setSupportsMultichannelContent(true)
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

#if !KATER_IOS15
@Observable
#endif
@MainActor
final class Playback {
    private static func wait(until deadline: ContinuousClock.Instant) async throws {
        #if KATER_IOS15
        try await Task.sleep(for: ContinuousClock.now.duration(to: deadline))
        #else
        try await Task.sleep(until: deadline, clock: .continuous)
        #endif
    }

    enum Choice {
        case film(Film, Account)
        case file(FilePlayback)
        case channel(Channel, Account)
        var title: String {
            switch self {
            case .file(let file): file.item.name
            case .film(let film, _): film.name
            case .channel(let channel, _): channel.replayTitle ?? channel.name
            }
        }
        var filmID: String? {
            if case .film(let film, _) = self { return film.id }
            if case .file(let file) = self { return file.item.id }
            return nil
        }
        var isLive: Bool {
            if case .channel = self { return true }
            return false
        }
    }

    #if KATER_IOS15
    @Published
    #endif
    private(set) var choice: Choice?
    var channelOrder = ChannelOrder()
    #if KATER_IOS15
    @Published
    #endif
    private(set) var selectedChannelID: String?
    #if KATER_IOS15
    @Published
    #endif
    private(set) var ticket: Ticket?
    #if KATER_IOS15
    @Published
    #endif
    private(set) var issue: PlaybackIssue?
    #if KATER_IOS15
    @Published
    #endif
    private(set) var versionChoice: VersionChoiceRequired?
    var preferredVersion: ((Film) -> String?)?
    var didSelectVersion: ((Ticket) -> Void)?
    #if KATER_IOS15
    @Published
    #endif
    private(set) var pendingChannel: Channel?
    private var tuneRequest: Task<Void, Never>?
    private static let channelStepDelay: Duration = .milliseconds(220)

    private(set) var scenes: Scenes?
    private(set) var sceneImages: SceneImages?
    private var sceneRequest: Task<Void, Never>?
    private(set) var liveRoute: PlaybackReport.Route = .opening
    #if KATER_IOS15
    @Published
    #endif
    private(set) var liveWindow: ClosedRange<Double>?

    // Rebuilding an open menu on every clock tick can keep its presentation
    // animation running. Publish only changes to the available actions.
    struct LiveSeekActions: Equatable {
        var restart = false
        var back = false
        var live = false
    }

    private(set) var liveSeekActions = LiveSeekActions()

    private func updateLiveSeekActions() {
        var actions = LiveSeekActions()
        if let range = liveWindow {
            actions.restart = programmeStart != nil
            actions.back = position - range.lowerBound >= 10
            actions.live = range.upperBound - position > 5 || paused
        }
        if actions != liveSeekActions { liveSeekActions = actions }
    }

    #if KATER_IOS15
    @Published
    #endif
    private(set) var audioChoice: AudioChoiceRequired?
    private var requestedPosition: Double?
    var reportFailed: Bool { currentHistory?.networkFailed == true || currentHistory?.storageFailed == true }
    var history: ((Film) -> ProgressJournal?)?
    var owner: ((Film) -> Account?)?
    var markerIDs: ((Film) -> [String: String])?
    private var currentHistory: ProgressJournal?
    private var localOriginal: OfflineCopy?
    #if KATER_IOS15
    @Published
    #endif
    private(set) var ready = false
    #if os(iOS)
        var firstPicture: ContinuousClock.Instant?
    #endif
    #if KATER_IOS15
    @Published
    #endif
    private(set) var reconnecting = false
    private(set) var recovery: PlaybackReport.Recovery?
    #if KATER_IOS15
    @Published
    #endif
    private(set) var position = 0.0
    private var seekState = PlaybackSeek()
    var seekPreview: Double? { seekState.preview }
    private var pendingSeek: Double? { seekState.pending?.target }
    #if KATER_IOS15
    @Published
    #endif
    private(set) var paused = false
    #if KATER_IOS15
    @Published
    #endif
    private(set) var fallback: String?
    #if KATER_IOS15
    @Published
    #endif
    private(set) var captions: Captions?
    var savedAudioDelay: ((Ticket) -> Int)?
    var didChangeAudioDelay: ((Ticket, Int) -> Void)?
    var savedLiveDelay: ((String) -> Int)?
    var didChangeLiveDelay: ((String, Int) -> Void)?
    #if KATER_IOS15
    @Published
    #endif
    private(set) var sound: SoundPreset = .original
    func setSound(_ preset: SoundPreset) {
        guard let mpv else { return }
        sound = preset
        mpv.setSound(preset)
    }

    #if KATER_IOS15
    @Published
    #endif
    private(set) var audioDelayMS = 0

    var canAdjustLiveAudio: Bool {
        ready && mpv != nil && liveRoute == .transport && choice?.isLive == true
    }

    func setAudioDelay(_ value: Int) {
        guard let mpv else { return }
        if canAdjustLiveAudio, case .channel(let channel, _) = choice {
            let delay = LiveTiming.manualDelay(value)
            guard delay != audioDelayMS else { return }
            audioDelayMS = delay
            mpv.setAudioDelay(delay)
            didChangeLiveDelay?(channel.id, delay)
            return
        }
        guard let ticket else { return }
        audioDelayMS = min(10_000, max(-10_000, value))
        mpv.setAudioDelay(audioDelayMS)
        didChangeAudioDelay?(ticket, audioDelayMS)
    }

    func openAudioTiming() {
        guard let ticket, ticket.supportsMPV, let choice, ready else { return }
        play(choice, audio: ticket.audioIndex, captions: ticket.captionIndex, at: position,
            startPaused: paused, preferMPV: true)
    }

    #if KATER_IOS15
    @Published
    #endif
    private(set) var aligning = false
    #if KATER_IOS15
    @Published
    #endif
    private(set) var alignmentMessage: String?
    private var alignmentRequest: Task<Void, Never>?

    func alignCaptions(to reference: Track) {
        guard let ticket, let client, reference.id != ticket.captionIndex,
            reference.IsTextSubtitleStream == true, reference.Type == "Subtitle", supportsTiming else { return }
        alignmentRequest?.cancel()
        aligning = true
        alignmentMessage = nil
        let other = ticket.selecting(audio: ticket.audioIndex, captions: reference.id)
        let id = generation
        alignmentRequest = Task { [weak self] in
            async let selected = try? client.subtitles(ticket)
            async let target = try? client.subtitles(other)
            let (source, reference) = await (selected, target)
            let delay = await Task.detached(priority: .userInitiated) {
                guard let source, let reference else { return nil as Int? }
                return source.alignment(to: reference)
            }.value
            guard let self, !Task.isCancelled, generation == id, self.ticket?.captionIndex == ticket.captionIndex else { return }
            aligning = false
            guard let delay else {
                alignmentMessage = "The dialogue did not match reliably. Timing is unchanged."
                return
            }
            setSubtitleDelay(delay)
            alignmentMessage = "Aligned to the reference track."
        }
    }

    var savedDelay: ((Ticket) -> Int)?
    var didChangeDelay: ((Ticket, Int) -> Void)?
    var subtitleStorage: ((Ticket) -> (Vault, Bool)?)?
    #if KATER_IOS15
    @Published
    #endif
    private(set) var subtitles: SubtitleSession?
    var usingDownloadedSubtitles: Bool { subtitles?.active != nil }
    private var originalDelay = 0
    var subtitleDelayMS: Int { usingDownloadedSubtitles ? subtitles?.delay ?? 0 : originalDelay }

    private func selectDownloadedSubtitles(_ active: Bool) {
        guard let ticket else { return }
        alignmentRequest?.cancel()
        aligning = false
        alignmentMessage = nil
        cancelReplay()
        captionRequest?.cancel()
        if active {
            if let mpv {
                _ = mpv.selectSubtitle(ticket.selecting(audio: ticket.audioIndex, captions: -1))
            } else if let item = player.currentItem {
                captionRequest = Task { [weak self] in
                    guard let group = try? await item.asset.loadMediaSelectionGroup(for: .legible),
                        !Task.isCancelled, self?.usingDownloadedSubtitles == true else { return }
                    item.select(nil, in: group)
                }
            }
        } else if case .file(let file) = choice, file.download == nil {
            captions = file.captions
        } else {
            loadCaptions(for: ticket, item: player.currentItem)
        }
    }

    func setSubtitleDelay(_ value: Int) {
        guard let ticket, supportsTiming else { return }
        alignmentRequest?.cancel()
        aligning = false
        alignmentMessage = nil
        if usingDownloadedSubtitles {
            subtitles?.setDelay(value)
            return
        }
        originalDelay = min(10_000, max(-10_000, value))
        mpv?.setSubtitleDelay(subtitleDelayMS)
        didChangeDelay?(ticket, subtitleDelayMS)
    }
    #if KATER_IOS15
    @Published
    #endif
    private(set) var mpv: (any DirectSession)?
    private var mpvSeek: Task<Void, Never>?
    private var audioSwitch: Task<Void, Never>?
    var currentTime: Double { mpv?.position ?? player.currentTime().seconds }
    var playingRate: Float {
        if let mpv { return mpv.paused ? 0 : Float(mpv.rate) }
        return player.rate
    }
    private var enginePaused: Bool { mpv?.paused ?? (player.timeControlStatus == .paused) }
    var supportsTiming: Bool { usingDownloadedSubtitles || captions != nil || (mpv != nil && (ticket?.captionIndex ?? -1) >= 0) }

    private var replayRequest: Task<Void, Never>?
    private var replayText: Captions?
    private var replayEnd: Double?
    var displayedCaption: String? {
        if let track = subtitles?.active { return track.text(at: position - Double(subtitleDelayMS) / 1000) }
        if let captions { return captions.text(at: position - Double(subtitleDelayMS) / 1000) }
        if let mpv, (ticket?.captionIndex ?? -1) >= 0 { return mpv.text }
        guard let replayEnd, position < replayEnd else { return nil }
        if let mpv, replayText == nil { return mpv.text }
        return replayText?.text(at: position)
    }
    let player = AVPlayer()
    #if os(tvOS)
        @ObservationIgnored private var videoBackgrounded = false
        @ObservationIgnored private weak var pipOwner: AVPlayerViewController?

        // The system can make the scene inactive during a mode switch or
        // Control Center. Only a genuine background transition ends video.
        func setVideoBackgrounded(_ backgrounded: Bool) {
            videoBackgrounded = backgrounded
            guard backgrounded, choice != nil, pipOwner?.player !== player else { return }
            stop()
        }

        func startingPiP(_ owner: AVPlayerViewController) {
            if owner.player === player { pipOwner = owner }
        }

        func finishedPiP(_ owner: AVPlayerViewController) {
            guard pipOwner === owner else { return }
            pipOwner = nil
            if videoBackgrounded, choice != nil { stop() }
        }
    #endif

    var retainsVideoSurface: Bool {
        #if os(tvOS) && !KATER_AV_ONLY
            heldSurface != nil
        #else
            false
        #endif
    }

    #if os(tvOS) && !KATER_AV_ONLY
        @ObservationIgnored weak var displayController: AVPlayerViewController?
        @ObservationIgnored private weak var lastDisplay: AVDisplayManager?
        @ObservationIgnored private var displayRelease: Task<Void, Never>?
        private var heldSurface: ContinuousClock.Instant?
        var nativeSurfaceID: ContinuousClock.Instant { heldSurface ?? startedAt }

        private static func settle(_ manager: AVDisplayManager, during change: DisplaySwitch) async throws {
            var transition = change
            while manager.isDisplayCriteriaMatchingEnabled,
                transition.shouldWait(switching: manager.isDisplayModeSwitchInProgress)
            {
                try await Task.sleep(for: .milliseconds(50))
            }
        }

        /// Keep the paused AVKit owner attached until its HDMI transaction finishes.
        /// A replacement selection joins the same cleanup, even if it cancels the
        /// operation that first requested it. Never clear a newer player's item.
        private func releaseVideo() -> Task<Void, Never>? {
            if let displayRelease { return displayRelease }
            player.pause()
            guard let item = player.currentItem else { return nil }
            lastDisplay = displayController?.viewIfLoaded?.window?.avDisplayManager
            guard let controller = displayController, controller.player === player, let manager = lastDisplay,
                manager.isDisplayCriteriaMatchingEnabled,
                let transition = DisplaySwitch(switching: manager.isDisplayModeSwitchInProgress)
            else {
                player.replaceCurrentItem(with: nil)
                return nil
            }
            heldSurface = startedAt
            let release = Task { @MainActor [weak self, player] in
                try? await Self.settle(manager, during: transition)
                if player.currentItem === item { player.replaceCurrentItem(with: nil) }
                if self?.displayController !== controller { controller.player = nil }
                self?.heldSurface = nil
                self?.displayRelease = nil
            }
            displayRelease = release
            return release
        }

        func detachDisplay(_ controller: AVPlayerViewController) {
            if displayController === controller {
                displayController = nil
                if displayRelease != nil { return }
            }
            controller.player = nil
        }
    #endif
    #if KATER_IOS15
    @Published
    #endif
    private(set) var secondPlayer: AVPlayer?
    #if KATER_IOS15
    @Published
    #endif
    private(set) var secondChannel: Channel?
    #if KATER_IOS15
    @Published
    #endif
    private(set) var secondAudio = false
    #if KATER_IOS15
    @Published
    #endif
    private(set) var multiviewIssue: String?
    private var secondTask: Task<Void, Never>?
    private var priorMute = false

    func canAddTile(_ channel: Channel, account: Account) -> Bool {
        guard case .channel(let current, let provider) = choice, ready, !paused, mpv == nil,
            current.replayTitle == nil, channel.replayTitle == nil, provider.source == .xtream,
            account.id == provider.id, provider.owns(channel.id), current.id != channel.id, secondTask == nil,
            current.url.pathExtension == "m3u8", channel.url.pathExtension == "m3u8"
        else { return false }
        return true
    }

    private var decoderAvailable: Bool {
        let size = player.currentItem?.presentationSize ?? .zero
        let thermal = ProcessInfo.processInfo.thermalState
        return (thermal == .nominal || thermal == .fair) && size.width > 0 && size.height > 0
            && size.width <= 1920 && size.height <= 1080 && VTIsHardwareDecodeSupported(kCMVideoCodecType_H264)
            && !player.isExternalPlaybackActive
    }

    func addTile(_ channel: Channel, account: Account) {
        guard canAddTile(channel, account: account) else { return }
        multiviewIssue = nil
        secondChannel = channel
        priorMute = player.isMuted
        secondTask = Task { [weak self] in
            do {
                guard self?.decoderAvailable == true else { throw PlaybackIssue.unsupported }
                try await IPTV(account).checkMultiview()
                try Task.checkCancellation()
                guard self?.decoderAvailable == true, self?.secondChannel?.id == channel.id else {
                    throw PlaybackIssue.unsupported
                }
                let item = AVPlayerItem(url: channel.url)
                item.preferredMaximumResolution = CGSize(width: 1280, height: 720)
                item.preferredPeakBitRate = 4_000_000
                let other = AVPlayer()
                other.isMuted = true
                other.allowsExternalPlayback = false
                other.replaceCurrentItem(with: item)
                self?.secondPlayer = other
                other.play()
                var progress = ContinuousClock.now
                var position = -1.0
                while !Task.isCancelled {
                    try await Task.sleep(for: .milliseconds(500))
                    guard let self, self.secondPlayer === other else { return }
                    let size = item.presentationSize
                    guard decoderAvailable, size.width <= 1920, size.height <= 1080 else {
                        throw PlaybackIssue.unsupported
                    }
                    guard item.status != .failed else { throw PlaybackIssue.offline }
                    let time = other.currentTime().seconds
                    if player.rate == 0 && player.timeControlStatus == .paused {
                        other.pause()
                        progress = .now
                    } else {
                        if other.timeControlStatus == .paused { other.play() }
                        if time.isFinite && time > position { progress = .now; position = time }
                        if progress.duration(to: .now) > .seconds(15) { throw PlaybackIssue.offline }
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                self?.closeTile()
                self?.multiviewIssue = error as? PlaybackIssue == .busy
                    ? "This provider has no additional stream slot."
                    : "A second stream requires available decoder capacity and a confirmed Xtream HLS slot."
            }
        }
    }

    func selectTileAudio(second: Bool) {
        guard let other = secondPlayer else { return }
        // Silence the previous selection before enabling the other player.
        if second { player.isMuted = true } else { other.isMuted = true }
        secondAudio = second
        if second { other.isMuted = priorMute } else { player.isMuted = priorMute }
    }

    func closeTile() {
        secondTask?.cancel()
        secondTask = nil
        secondPlayer?.isMuted = true
        secondPlayer?.pause()
        secondPlayer?.currentItem?.cancelPendingSeeks()
        secondPlayer?.replaceCurrentItem(with: nil)
        secondPlayer = nil
        if secondAudio { player.isMuted = priorMute }
        secondAudio = false
        secondChannel = nil
        multiviewIssue = nil
    }
    #if os(iOS) || os(tvOS)
        private let movieAudio = MovieAudio()
    #endif
    #if os(iOS)
        #if KATER_IOS15
        let controls = SystemPlayback()
        #else
        @ObservationIgnored let controls = SystemPlayback()
        #endif
    #endif
    weak var library: Library?
    @MainActor private final class InitialSeek {
        var completed: Bool?
    }

    private var operation: Task<Void, Never>?
    private var client: Jellyfin?
    private var openingBitmap: BitmapSubtitle?
    private var audioGroup: AVMediaSelectionGroup?
    private var captionRequest: Task<Void, Never>?
    private var relay: LiveRelay?
    private var generation = UUID()
    private var began = false
    private var releasedStream: (account: UUID, deadline: ContinuousClock.Instant)?
    private(set) var startedAt = ContinuousClock.now
    #if os(tvOS)
        var showsTimeline = false
    #endif
    #if DEBUG && targetEnvironment(simulator)
        func rejectFixture(_ item: Choice) {
            choice = item
            issue = .rejected
        }

        var displayedFrame: ContinuousClock.Instant?
        #if os(iOS)
            weak var displayLayer: AVPlayerLayer?
        #endif

        func recordFrame(start: ContinuousClock.Instant) {
            guard ProcessInfo.processInfo.arguments.contains("--local-fixtures"), startedAt == start,
                displayedFrame != start, player.currentItem != nil || mpv != nil
            else { return }
            displayedFrame = start
            let elapsed = start.duration(to: .now).components
            let ms = elapsed.seconds * 1000 + elapsed.attoseconds / 1_000_000_000_000_000
            let seconds = currentTime
            guard seconds.isFinite else { return }
            let location = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("local-fixture-frames")
            var frames = (try? String(contentsOf: location, encoding: .utf8)) ?? ""
            frames += "\(ticket?.method ?? "Live") \(ms) \(seconds)\n"
            try? frames.write(to: location, atomically: true, encoding: .utf8)
        }
    #endif
    var following: ((Film) -> Film?)?
    #if KATER_IOS15
    @Published
    #endif
    private(set) var nextEpisode: Film?
    private var segments: [MediaSegment] = []
    private var segmentRequest: Task<Void, Never>?
    #if KATER_IOS15
    private var skipped = SegmentSkips()
    #else
    @ObservationIgnored private var skipped = SegmentSkips()
    #endif
    #if KATER_IOS15
    @Published
    #endif
    var queue = PlaybackQueue()
    private var playingFromQueue = false
    private var completedCredits = false
    #if os(tvOS)
        private struct EpisodeHandoff {
            let previous: Choice
            let ticket: Ticket
            let position: Double
            let paused: Bool
            let run: ViewingRun
            let fromQueue: Bool
            let finish: (Bool) -> Void
        }
        private var handoff: EpisodeHandoff?
    #endif
    #if KATER_IOS15
    @Published
    #endif
    private(set) var run = ViewingRun()
    #if KATER_IOS15
    @Published
    #endif
    private(set) var sleepDeadline: Date?
    #if KATER_IOS15
    @Published
    #endif
    private(set) var sleepAtEnd = false
    #if KATER_IOS15
    private var sleepTask: Task<Void, Never>?
    #else
    @ObservationIgnored private var sleepTask: Task<Void, Never>?
    #endif
    var savedSpeed: ((Film) -> Double)?
    var didChangeSpeed: ((Film, Double) -> Void)?
    #if KATER_IOS15
    @Published
    #endif
    private(set) var speed: Double = 1
    private var normalSpeed: Double?
    func holdForDoubleSpeed(_ held: Bool) {
        if held {
            guard ready, ticket != nil, normalSpeed == nil, !paused else { return }
            normalSpeed = speed
            applySpeed(2)
        } else if let previous = normalSpeed {
            normalSpeed = nil
            applySpeed(Float(previous))
        }
    }

    private var tunedID: String?
    #if KATER_IOS15
    @Published
    #endif
    private(set) var previousChannelID: String?

    func resetProfile() {
        sound = .original
        queue.clear()
        channelOrder = ChannelOrder()
        tunedID = nil
        previousChannelID = nil
        selectedChannelID = nil
    }

    func returnToPrevious(in library: Library) {
        guard let previousChannelID, let channel = library.stations[previousChannelID],
            let account = library.account(for: channel), library.failures[account.id] != .rejected else { return }
        queueChannel(channel, account: account)
    }

    var countdownSeconds: Int {
        let seconds = UserDefaults.standard.integer(forKey: "playback.countdown")
        return [5, 10, 15, 30].contains(seconds) ? seconds : 10
    }

    var stopAfterItem: Bool {
        run.shouldStop(limit: UserDefaults.standard.integer(forKey: "playback.limit"), endOfItem: sleepAtEnd)
    }

    var confirmNext: Bool {
        let count = UserDefaults.standard.object(forKey: "playback.checkIn") as? Int ?? 3
        return run.needsConfirmation(after: count)
    }

    func setSleepTimer(minutes: Int? = nil, atEnd: Bool = false) {
        sleepTask?.cancel()
        sleepTask = nil
        sleepAtEnd = atEnd
        sleepDeadline = nil
        guard let minutes, minutes > 0 else { return }
        sleepDeadline = Date.now.addingTimeInterval(Double(minutes) * 60)
        sleepTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(minutes * 60)) } catch { return }
            guard !Task.isCancelled else { return }
            self?.stop()
        }
    }

    private var currentMarker: MediaSegment? {
        guard ready, pendingSeek == nil, let ticket else { return nil }
        return segments.first {
            $0.contains(position, duration: ticket.item.duration) && SkipMode.mode(for: $0.kind) != .off
        }
    }

    var skipMarker: MediaSegment? {
        guard let marker = currentMarker else { return nil }
        if marker.kind == "Outro", creditsNext != nil, !run.cancelled, !confirmNext,
            ViewingPreferences.autoplayEnabled { return nil }
        return marker
    }

    func skip(_ marker: MediaSegment) {
        guard marker == skipMarker else { return }
        skipped.recordSkip(marker)
        seek(to: marker.end)
    }

    private var upcoming: Film? {
        guard case .film(let film, let account) = choice else { return nil }
        let queued = queue.items.first.flatMap { owner?($0) == nil ? nil : $0 } ?? queue.first(for: account.id)
        guard let next = queued ?? (playingFromQueue ? nil : following?(film)) else { return nil }
        #if !os(tvOS)
            if let library, let source = library.account(for: next), library.failures[source.id] != nil,
                library.matchingDownload(next, preferredSource: preferredVersion?(next)) == nil { return nil }
        #endif
        return next
    }

    #if os(tvOS)
        var usesEpisodeControls: Bool { ticket?.item.isEpisode == true }

        func episodeAction(controls: Bool) -> TVEpisodeAction? {
            guard usesEpisodeControls, ready, pendingSeek == nil, let film = ticket?.item else { return nil }
            let marker = currentMarker
            let mayAdvance = marker?.kind == "Outro" || (controls && position >= film.duration - 30)
            return TVEpisodeAction.resolve(
                marker: marker, position: position, duration: film.duration,
                hasNext: mayAdvance && !stopAfterItem && upcoming != nil, controls: controls)
        }

        var nextDestination: Film? { upcoming }

        // Keep the outgoing position until startup succeeds, including across retries.
        private func beginHandoff(from previous: Choice, ticket: Ticket, complete: Bool) {
            let seconds = position
            handoff = EpisodeHandoff(
                previous: previous, ticket: ticket, position: seconds, paused: paused, run: run,
                fromQueue: playingFromQueue
            ) { [currentHistory, traktPlayback, traktPlayID, didStop] started in
                let end = started && complete ? ticket.item.duration : seconds
                if let (session, title) = traktPlayback {
                    session.observe(.stop, id: traktPlayID, title: title, seconds: end, duration: ticket.item.duration, paused: true)
                }
                currentHistory?.submit(.stop, ticket: ticket, seconds: end, paused: true, saveSelection: false)
                didStop?(ticket.item)
            }
        }

        private func finishHandoff(started: Bool) {
            guard let pending = handoff else { return }
            handoff = nil
            if started, let id = choice?.filmID { queue.remove(id) }
            pending.finish(started)
        }
    #endif

    func leavePlayer() {
        #if os(tvOS)
            if let pending = handoff {
                finishHandoff(started: false)
                run = pending.run
                run.cancel()
                play(pending.previous, audio: pending.ticket.audioIndex, captions: pending.ticket.captionIndex,
                    at: pending.position, startPaused: pending.paused, versionID: pending.ticket.mediaSource, continuing: true)
                playingFromQueue = pending.fromQueue
                return
            }
        #endif
        stop()
    }

    var creditsNext: Film? {
        guard let marker = currentMarker, !marker.community, marker.kind == "Outro", let film = ticket?.item, !stopAfterItem,
            ViewingRun.countsDuringCredits(marker, mode: SkipMode.mode(for: "Outro"), duration: film.duration,
                position: position, rate: speed, seconds: countdownSeconds)
        else { return nil }
        return upcoming
    }

    private var waitForCreditsAction: Bool {
        if stopAfterItem { return true }
        #if os(tvOS)
            if usesEpisodeControls { return upcoming != nil }
        #endif
        return upcoming != nil && ViewingPreferences.autoplayEnabled
    }

    func cancelAutoplay() { run.cancel() }

    func tickAutoplay(for id: String) {
        guard ViewingPreferences.autoplayEnabled, !stopAfterItem, !confirmNext, !run.cancelled,
            (nextEpisode ?? creditsNext)?.id == id,
            nextEpisode != nil || (!enginePaused && ready && pendingSeek == nil)
        else { return }
        if run.tick(seconds: countdownSeconds) {
            // In Manual mode the last frame still belongs to this episode.
            if nextEpisode != nil || SkipMode.mode(for: "Outro") == .automatic {
                advance(automatic: true)
            }
        }
    }

    var canPlayNext: Bool {
        guard ready, let film = ticket?.item, currentMarker?.kind == "Outro"
            || (film.duration > 30 && position >= film.duration - 30)
        else { return false }
        return upcoming != nil && (creditsNext == nil || run.cancelled || confirmNext || !ViewingPreferences.autoplayEnabled)
    }

    func playNextNow() {
        guard canPlayNext else { return }
        advance()
    }

    var traktLookup: ((Film) -> (TraktSession, TraktTitle)?)?
    private(set) var traktPlayback: (TraktSession, TraktTitle)?
    private var traktPlayID = UUID()
    var didTune: ((Channel) -> Void)?
    var didStart: ((Film) -> Void)?
    var didStop: ((Film) -> Void)?
    var fileProgress: ((FilePlayback, Double) -> Void)?
    var preferences: ((Film) -> TrackPreference?)?
    var didSelectTracks: ((Ticket, Bool) -> Void)?

    func play(
        _ selection: Choice, audio: Int? = nil, captions: Int? = nil, at seconds: Double? = nil,
        startPaused: Bool = false, explicitSelection: Bool = false, afterInterruption: Bool = false,
        versionID: String? = nil, copyFallback: Bool = false, useAVTransport: Bool = false, preferMPV: Bool = false,
        requestedAt: ContinuousClock.Instant = .now, continuing: Bool = false,
        openAfter: ContinuousClock.Instant? = nil,
        recoveryFrom: (ticket: Ticket, failure: PlaybackIssue)? = nil
    ) {
        #if os(tvOS)
            // Ignore late tune, retry and episode callbacks while offscreen.
            guard !videoBackgrounded else { return }
        #endif
        #if !KATER_IOS15
            library?.music.relinquish()
        #endif
        library?.listening.stop()
        holdForDoubleSpeed(false)
        let replaced: Film?
        if began, case .film(let previous, _) = choice {
            if case .film(let current, _) = selection, previous.id == current.id {
                replaced = nil
            } else {
                replaced = previous
            }
        } else {
            replaced = nil
        }
        let sameTitle = selection.filmID != nil && choice?.filmID == selection.filmID
        #if os(tvOS)
            if !sameTitle && !continuing { finishHandoff(started: false) }
            let switchingEpisode = handoff != nil
        #else
            let switchingEpisode = false
        #endif
        if !sameTitle {
            if case .film(let film, _) = selection { speed = savedSpeed?(film) ?? 1 }
            else { speed = 1 }
            skipped = SegmentSkips()
            if !continuing { run = ViewingRun() }
            if let id = selection.filmID {
                playingFromQueue = queue.items.contains { $0.id == id }
                if !switchingEpisode { queue.remove(id) }
            } else {
                playingFromQueue = false
                if sleepAtEnd { setSleepTimer() }
            }
        }
        let version = versionID ?? (sameTitle ? ticket?.mediaSource ?? audioChoice?.source : nil)
        let changedAudio = explicitSelection && audio != nil && audio != ticket?.audioIndex
        let versions = sameTitle ? ticket?.versions ?? versionChoice?.versions ?? [] : []
        let carryTracks = sameTitle && versionID != nil ? ticket?.selection : nil
        nextEpisode = nil
        #if os(tvOS)
            showsTimeline = false
        #endif
        let old = shutdown(sameTitle: sameTitle)
        startedAt = requestedAt
        if !sameTitle { traktPlayID = UUID() }
        if let replaced, !switchingEpisode { didStop?(replaced) }
        generation = UUID()
        let id = generation
        choice = selection
        reconnecting = afterInterruption
        recovery = afterInterruption ? .reconnect : copyFallback ? .streamCopy : useAVTransport ? .liveAlternative : nil
        liveRoute = .opening
        if case .channel(let channel, _) = selection {
            selectedChannelID = channel.id
        } else {
            selectedChannelID = nil
            channelOrder = ChannelOrder()
        }
        issue = nil
        fallback = nil
        requestedPosition = seconds
        position = seconds ?? 0
        paused = startPaused
        operation = Task {
            await old.value
            guard !Task.isCancelled, generation == id else { return }
            var hlsAlternative: Channel?
            do {
                // During a switch cancel the stale operation immediately. Let its
                // teardown count towards the quiet interval before opening another URL.
                if let openAfter { try await Self.wait(until: openAfter) }
                #if DEBUG && targetEnvironment(simulator)
                    let arguments = ProcessInfo.processInfo.arguments
                    if arguments.contains("--local-fixtures") {
                        if arguments.contains("--slow-open") { try await Task.sleep(for: .seconds(30)) }
                        #if os(tvOS)
                            // Fail only the new episode. Retry and Back must still open real fixture media.
                            if arguments.contains("--fail-episode-switch"), switchingEpisode, !sameTitle {
                                throw PlaybackIssue.offline
                            }
                        #endif
                    }
                #endif
                if afterInterruption { try await Task.sleep(for: .milliseconds(700)) }
                #if os(iOS) || os(tvOS)
                    try await movieAudio.activate()
                    try Task.checkCancellation()
                #endif
                let url: URL
                switch selection {
                case .file(let file):
                    var result = try await file.ticket(enableMPV: ViewingPreferences.enableMPV, preferMPV: preferMPV)
                    if file.download != nil {
                        guard let journal = history?(file.item) else { throw PlaybackIssue.rejected }
                        currentHistory = journal
                        result = result.selecting(audio: audio ?? result.audioIndex, captions: captions ?? result.captionIndex)
                    }
                    ticket = result
                    position = seconds ?? file.item.position
                    url = result.url
                case .film(var film, let account):
                    guard let journal = history?(film), film.id.hasPrefix(account.id.uuidString + "/")
                    else { throw PlaybackIssue.rejected }
                    #if !os(tvOS)
                        if let library, library.account(for: film) == account, versionID == nil, !copyFallback, recoveryFrom == nil,
                            let copy = library.matchingDownload(film, preferredSource: version ?? preferredVersion?(film)),
                            let file = try? await library.openDownload(copy),
                            let local = try? await file.ticket(enableMPV: ViewingPreferences.enableMPV)
                        {
                            try Task.checkCancellation()
                            guard library.matchingDownload(film, preferredSource: copy.source)?.id == copy.id
                            else { throw PlaybackIssue.rejected }
                            let tracks = preferences?(film)?.resolve(audio: local.audio, captions: local.captions)
                            if tracks?.missing == true { fallback = "A saved track is unavailable. Check Audio & Subtitles." }
                            localOriginal = copy
                            currentHistory = journal
                            ticket = local.selecting(
                                audio: audio ?? tracks?.audio ?? local.audioIndex,
                                captions: captions ?? tracks?.captions ?? local.captionIndex)
                            position = seconds ?? file.item.position
                            url = local.url
                            break
                        }
                    #endif
                    try Task.checkCancellation()
                    film.position = try await journal.startingPosition(film.itemID)
                    try Task.checkCancellation()
                    currentHistory = journal
                    var server = Jellyfin(account)
                    server.rememberedAudio = library?.shelf(for: film)?.selectedAudio?[film.itemID]
                    let preference = carryTracks ?? preferences?(film)
                    let resuming = film.position > 0
                    var result: Ticket
                    if let recoveryFrom {
                        result = try await server.recoverOpening(recoveryFrom.ticket, failure: recoveryFrom.failure,
                            policy: ViewingPreferences.policy, limit: ViewingPreferences.maxBitrate)
                    } else {
                        result = try await server.prepare(
                            film, audio: audio, captions: captions, requireStream: copyFallback,
                            policy: copyFallback ? .never : ViewingPreferences.policy,
                            maxBitrate: ViewingPreferences.maxBitrate, mediaSource: version,
                            preferredSource: version == nil ? preferredVersion?(film) : nil,
                            enableMPV: ViewingPreferences.enableMPV && !copyFallback,
                            forcedOnly: !resuming && preference == nil && ViewingPreferences.forcedOnly
                        ) { sound, text in
                            if let preference { return preference.resolve(audio: sound, captions: text) }
                            if resuming { return (nil, nil, false) }
                            return ViewingPreferences.tracks(sound, text)
                        }
                    }
                    try Task.checkCancellation()
                    if result.supportsMPV && (preferMPV || (savedAudioDelay?(result) ?? 0) != 0) {
                        result = try result.usingMPV()
                    }
                    // A server-rendered caption changes the entire stream.
                    // Negotiate before opening it, and only under When Needed.
                    if account.source == .jellyfin, !copyFallback, recoveryFrom == nil,
                       result.canRenderBitmap(policy: ViewingPreferences.policy),
                       let caption = result.captions.first(where: { $0.id == result.captionIndex }),
                       result.engine != .mpv || caption.IsExternal == true {
                        if result.engine == .mpv {
                            let bitmap = try? await server.bitmapSubtitle(result)
                            try Task.checkCancellation()
                            openingBitmap = bitmap
                        }
                        if openingBitmap == nil, let rendered = try? await server.renderedSubtitles(
                            result, policy: ViewingPreferences.policy, limit: ViewingPreferences.maxBitrate
                        ) {
                            result = rendered
                        }
                        try Task.checkCancellation()
                    }
                    if result.missingPreference { fallback = "A saved track is unavailable. Check Audio & Subtitles." }
                    if versions.count > 1 { result = result.withVersions(versions) }
                    client = server
                    ticket = result
                    let resume = seconds == nil && !sameTitle && UserDefaults.standard.bool(forKey: ViewingPreferences.smartResume)
                        ? ViewingRun.resume(at: film.position, lastPlayed: journal.lastPlayed(film.itemID) ?? film.lastPlayed)
                        : film.position
                    position = min(seconds ?? resume, result.item.duration > 0 ? result.item.duration : .infinity)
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
                    let deadline = releasedStream?.account == account.id ? releasedStream?.deadline : nil
                    let provider = IPTV(account)
                    let formats = try await provider.checkAvailability(releaseDeadline: deadline)
                    try Task.checkCancellation()
                    if channel.requiresRelay {
                        hlsAlternative = provider.hlsAlternative(for: channel, formats: formats)
                        if ViewingPreferences.enableMPV && !useAVTransport {
                            liveRoute = .transport
                            url = channel.url
                        } else {
                            liveRoute = .relay
                            let relay = LiveRelay(extendedWindow: UserDefaults.standard.bool(forKey: ViewingPreferences.liveHistory))
                            self.relay = relay
                            url = try await relay.start(url: channel.url)
                        }
                    } else {
                        liveRoute = .live
                        url = channel.url
                    }
                }
                try Task.checkCancellation()
                let beganEarly: Bool
                if liveRoute == .transport {
                    beganEarly = try await startMPV(live: url)
                } else if ticket?.engine == .mpv {
                    beganEarly = try await startMPV()
                } else {
                    do {
                        beganEarly = try await startAV(url, selection: selection, startPaused: startPaused,
                            requireLiveVideo: useAVTransport || relay != nil, id: id)
                    } catch let problem as PlaybackIssue where problem == .unsupported || problem == .unavailableAudio {
                        try Task.checkCancellation()
                        guard let original = ticket, original.supportsMPV, original.engine == .avPlayer else { throw problem }
                        captionRequest?.cancel()
                        #if os(tvOS) && !KATER_AV_ONLY
                            await releaseVideo()?.value
                            try Task.checkCancellation()
                        #else
                            player.replaceCurrentItem(with: nil)
                        #endif
                        audioGroup = nil
                        ticket = try original.usingMPV()
                        recovery = .localDecoder
                        beganEarly = try await startMPV()
                    }
                }
                try Task.checkCancellation()
                let item = player.currentItem
                let selectedFile: FilePlayback? = if case .file(let file) = selection { file } else { nil }
                if let file = selectedFile, file.download == nil { self.captions = file.captions }
                // A library film may also have opened its downloaded original.
                if selectedFile != nil || localOriginal != nil, let duration = mpv?.duration {
                    ticket = ticket?.withFileDuration(duration)
                }
                #if os(tvOS)
                    finishHandoff(started: true)
                #endif
                ready = true
                reconnecting = false
                if case .channel(let channel, _) = selection, channel.id != tunedID {
                    previousChannelID = tunedID
                    tunedID = channel.id
                    didTune?(channel)
                }
                applySpeed(Float(speed))
                if let ticket {
                    if !ticket.renderedCaption, let (vault, persistent) = subtitleStorage?(ticket) {
                        subtitles = SubtitleSession(ticket: ticket, vault: vault, persistent: persistent) { [weak owner = self] active in
                            guard let owner, owner.generation == id else { return }
                            owner.selectDownloadedSubtitles(active)
                        }
                        subtitles?.begin(hasSelectedTrack: self.captions != nil || ticket.captionIndex >= 0 || explicitSelection)
                    }
                    traktPlayback = traktLookup?(ticket.item)
                    didStart?(ticket.item)
                    if explicitSelection { didSelectTracks?(ticket, changedAudio) }
                    if ticket.versions.count > 1 { didSelectVersion?(ticket) }
                }
                if !startPaused && !beganEarly { setPaused(false) }
                #if os(iOS)
                    controls.start(self)
                #endif
                began = true
                report(.play, saveSelection: explicitSelection)
                if let client, let active = ticket {
                    let itemID = active.item.itemID
                    sceneRequest = Task { [weak owner = self] in
                        guard let scenes = try? await client.scenes(for: active),
                            !Task.isCancelled, owner?.generation == id else { return }
                        owner?.scenes = scenes
                        owner?.sceneImages = SceneImages(client: client, scenes: scenes)
                    }
                    if active.hasItemTimeline {
                        let chapterRequest = sceneRequest
                        segmentRequest = Task { [weak owner = self] in
                            let markers: [MediaSegment]
                            if let supplied = active.serverMarkers { markers = supplied }
                            else { markers = (try? await client.segments(for: itemID)) ?? [] }
                            guard !Task.isCancelled, owner?.generation == id else { return }
                            let duration = active.item.duration
                            let valid = MediaSegment.playbackMarkers(markers, scenes: nil, duration: duration)
                            owner?.segments = valid
                            guard active.item.isEpisode else { return }
                            await chapterRequest?.value
                            guard !Task.isCancelled, let owner, owner.generation == id else { return }
                            var local = MediaSegment.playbackMarkers(valid, scenes: owner.scenes, duration: duration)
                            owner.segments = local
                            let intro = UserDefaults.standard.bool(forKey: "playback.lookup.introDB")
                            let other = UserDefaults.standard.bool(forKey: "playback.lookup.theIntroDB")
                            let enabled = Set(["Intro", "Outro"].filter { SkipMode.mode(for: $0) != .off })
                            #if os(tvOS)
                                let missing = enabled.subtracting(local.map(\.kind))
                                if !missing.isEmpty, client.account.source == .jellyfin,
                                    let merged = try? await client.introSkipperMarkers(for: active, missing: missing, existing: local) {
                                    guard !Task.isCancelled, owner.generation == id else { return }
                                    local = merged
                                    owner.segments = local
                                }
                            #endif
                            guard !Task.isCancelled, owner.generation == id else { return }
                            let kinds = enabled.subtracting(local.map(\.kind))
                            guard intro || other, !kinds.isEmpty, let ids = owner.markerIDs?(active.item),
                                let lookup = CommunityMarkers(ticket: active, ids: ids, kinds: kinds) else { return }
                            let supplemented = await lookup.supplement(local, introDB: intro, theIntroDB: other)
                            guard !Task.isCancelled, owner.generation == id else { return }
                            owner.segments = supplemented
                        }
                    }
                }
                var pause: (since: Date, position: Double)?
                var lastSync = ContinuousClock.now
                var lastMovement = ContinuousClock.now
                var liveStall = LiveTiming.StallMonitor()
                while !Task.isCancelled {
                    try await Task.sleep(for: .milliseconds(self.captions == nil && !self.usingDownloadedSubtitles ? 250 : 80))
                    if let relay, let issue = await relay.issue { throw issue }
                    try Task.checkCancellation()
                    // EOF on a truncated relay response is not a completed film.
                    if let file = selectedFile, file.usesRelay,
                       item?.status == .failed || mpv?.failed == true || mpv?.ended == true,
                       let failure = await file.relayFailure {
                        throw failure
                    }
                    try Task.checkCancellation()
                    if let item, item.status == .failed { throw Self.playbackError(item) }
                    if selection.isLive, let mpv {
                        if let issue = mpv.liveIssue { throw issue }
                        if mpv.ended || mpv.failed { throw PlaybackIssue.offline }
                        liveWindow = mpv.liveWindow
                    } else if mpv?.failed == true { throw PlaybackIssue.unsupported }
                    if seekState.expired() {
                        let cancel = seekState.pending != nil
                        seekState = PlaybackSeek()
                        if cancel { item?.cancelPendingSeeks(); mpvSeek?.cancel() }
                    }
                    let time = currentTime
                    if selection.isLive, let item {
                        let range = item.seekableTimeRanges.last?.timeRangeValue
                        if let range, range.start.seconds.isFinite, range.end.seconds.isFinite, range.duration.seconds > 0 {
                            liveWindow = range.start.seconds...range.end.seconds
                        } else { liveWindow = nil }
                    }
                    if time.isFinite, time >= 0, time != position {
                        if !selection.isLive && pendingSeek == nil && position - time >= 2 && position - time <= 30.5 {
                            replay(from: position, to: time)
                        }
                        if let replayEnd, time >= replayEnd { cancelReplay() }
                        lastMovement = .now
                        position = time
                    }
                    let stopped = enginePaused
                    let rate = Double(playingRate)
                    if rate > 0 && rate.isFinite && speed != rate {
                        speed = rate
                        if normalSpeed == nil, let ticket { didChangeSpeed?(ticket.item, rate) }
                    }
                    if stopped && pause == nil {
                        pause = (.now, time)
                    } else if !stopped, let previous = pause {
                        pause = nil
                        if !selection.isLive, pendingSeek == nil, abs(time - previous.position) < 1,
                            UserDefaults.standard.bool(forKey: ViewingPreferences.smartResume)
                        {
                            let target = ViewingRun.resume(at: previous.position, after: Date.now.timeIntervalSince(previous.since))
                            if target < previous.position { seek(to: target, automatic: true) }
                        }
                    }
                    if let marker = currentMarker, let film = ticket?.item,
                        SkipMode.mode(for: marker.kind) == .automatic,
                        // Leave the final credits to the next button or the cancellable countdown.
                        !(marker.isFinalCredits(duration: film.duration) && waitForCreditsAction),
                        let target = skipped.automaticTarget(
                            for: marker, at: time, duration: film.duration, playing: !stopped, seeking: pendingSeek != nil)
                    {
                        seek(to: target, automatic: true)
                    }
                    let duration = item?.duration.seconds ?? .nan
                    if mpv?.ended == true || (stopped && !selection.isLive && duration.isFinite && time + 0.2 >= duration) {
                        if case .film(let film, _) = selection, !stopAfterItem, let next = upcoming {
                            offer(next, after: film)
                        } else {
                            stop()
                        }
                        return
                    }
                    if paused != stopped { run.interacted() }
                    if stopped || (paused && !stopped) { lastMovement = .now }
                    if selection.isLive && mpv != nil {
                        if !stopped && liveStall.stalled(since: lastMovement, delayMS: audioDelayMS) {
                            throw PlaybackIssue.offline
                        }
                    } else if lastMovement.duration(to: .now) > .seconds(20) {
                        throw PlaybackIssue.offline
                    }
                    let sync = paused != stopped || lastSync.duration(to: .now) >= .seconds(10)
                    #if os(iOS)
                        // A live player can acknowledge play after the first Now Playing
                        // update, even when the requested pause state never changes.
                        if sync || (selection.isLive && controls.videoRate != Float(rate)) {
                            controls.update(self)
                        }
                    #endif
                    if sync {
                        paused = stopped
                        report(.progress)
                        lastSync = .now
                    }
                    if selection.isLive { updateLiveSeekActions() }
                }
            } catch {
                guard !Task.isCancelled, generation == id else { return }
                versionChoice = error as? VersionChoiceRequired
                audioChoice = error as? AudioChoiceRequired
                #if os(tvOS) && !KATER_AV_ONLY
                    let displayTimeout = error is MPVSession.DisplaySwitchTimeout
                    let reason = displayTimeout ? PlaybackIssue.startupTimeout : error as? PlaybackIssue
                #else
                    let displayTimeout = false
                    let reason = error as? PlaybackIssue
                #endif
                let failure: PlaybackIssue =
                    versionChoice != nil ? .versionRequired :
                    audioChoice == nil ? (reason ?? .offline) : .audioConversionRequired
                // Only a decoder/startup failure can try another route. A fresh tune
                // closes the original input and checks the provider again.
                if !began, failure == .unsupported || failure == .startupTimeout || failure == .unavailableAudio,
                    case .channel(let station, let account) = selection, station.requiresRelay,
                    liveRoute == .transport || hlsAlternative != nil
                {
                    play(.channel(hlsAlternative ?? station, account), startPaused: startPaused,
                        afterInterruption: afterInterruption, useAVTransport: true, requestedAt: requestedAt)
                    return
                }
                // A provider can close the new input just as the previous
                // station releases its slot. Allow one retry for that switch
                // or an established stream, never for a denial or a busy slot.
                if case .channel(let station, _) = selection, !paused, !afterInterruption,
                   failure == .offline, pendingChannel == nil,
                   began || (tunedID != nil && tunedID != station.id && liveRoute != .opening) {
                    play(selection, afterInterruption: true, useAVTransport: useAVTransport,
                         requestedAt: began ? .now : requestedAt)
                    return
                }
                if case .file(let file) = selection, file.usesRelay, began, !afterInterruption, failure == .offline {
                    // Reuse the lease and the current timeline. A second failure
                    // remains visible until an explicit retry.
                    play(selection, at: pendingSeek ?? position, startPaused: paused, afterInterruption: true,
                         preferMPV: ticket?.engine == .mpv)
                    return
                }
                // Keep the original edition and timeline. A conversion needs
                // both a user-enabled policy and fresh server approval. A
                // display timeout has its own recovery and never enters here.
                if !began, !copyFallback, recoveryFrom == nil, !displayTimeout,
                   case .film(_, let account) = selection, account.source == .jellyfin,
                   let active = ticket,
                   active.conversionAfterFailure(failure, policy: ViewingPreferences.policy) != nil {
                    play(selection, audio: active.audioIndex, captions: active.captionIndex, at: position,
                         startPaused: startPaused, explicitSelection: explicitSelection,
                         recoveryFrom: (active, failure))
                    return
                }
                if !began, !copyFallback, recoveryFrom == nil, !displayTimeout, ViewingPreferences.policy != .directOnly,
                    let active = ticket, active.engine == .mpv, active.canRepackage,
                    failure == .unsupported || failure == .startupTimeout || failure == .unavailableAudio
                {
                    play(selection, audio: active.audioIndex, captions: active.captionIndex, at: position,
                        startPaused: startPaused, explicitSelection: explicitSelection, copyFallback: true)
                    return
                }
                captionRequest?.cancel()
                seekState = PlaybackSeek()
                self.closeTile()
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
                stopMPV()
                endStream()
                #if os(tvOS) && !KATER_AV_ONLY
                    await releaseVideo()?.value
                    guard !Task.isCancelled, generation == id else { return }
                #else
                    player.replaceCurrentItem(with: nil)
                #endif
                await relay?.stop()
                #if os(iOS) || os(tvOS)
                    await movieAudio.release()
                #endif
            }
        }
    }

    private func startMPV(live url: URL? = nil) async throws -> Bool {
        #if !KATER_AV_ONLY
            let session: MPVSession
            if let url {
                session = try MPVSession(muted: player.isMuted, liveURL: url,
                    extendedWindow: UserDefaults.standard.bool(forKey: ViewingPreferences.liveHistory))
                mpv = session
                try await session.openLive()
                try Task.checkCancellation()
                if case .channel(let channel, _) = choice {
                    audioDelayMS = LiveTiming.manualDelay(savedLiveDelay?(channel.id) ?? 0)
                    session.setAudioDelay(audioDelayMS)
                }
            } else if let ticket {
                #if os(tvOS)
                    let target = position
                    session = try await MPVSession.openWithDisplayRecovery { matchDisplay in
                        if !matchDisplay { self.stopMPV() }
                        let next = try MPVSession(muted: self.player.isMuted, ticket: ticket, matchDisplay: matchDisplay)
                        self.mpv = next
                        try await next.open(ticket, at: target)
                        return next
                    }
                #else
                    session = try MPVSession(muted: player.isMuted, ticket: ticket)
                    mpv = session
                    try await session.open(ticket, at: position)
                #endif
                try Task.checkCancellation()
                loadCaptions(for: ticket, item: nil)
            } else { throw PlaybackIssue.missing }
            try Task.checkCancellation()
            if sound != .original { session.setSound(sound) }
            position = session.position
            #if os(iOS)
                firstPicture = startedAt
            #endif
            #if DEBUG && targetEnvironment(simulator)
                recordFrame(start: startedAt)
            #endif
            return false
        #else
            throw PlaybackIssue.unsupported
        #endif
    }

    private func stopMPV() {
        audioSwitch?.cancel()
        audioSwitch = nil
        mpvSeek?.cancel()
        mpvSeek = nil
        mpv?.stop()
        mpv = nil
    }

    private func startAV(
        _ url: URL, selection: Choice, startPaused: Bool, requireLiveVideo: Bool, id: UUID
    ) async throws -> Bool {
        #if os(tvOS) && !KATER_AV_ONLY
            // Removing the previous item can start a second switch back to the
            // system mode. Avoid submitting new AVKit criteria in the middle of
            // that switch. A superseding selection can cancel this wait.
            if let manager = displayController?.viewIfLoaded?.window?.avDisplayManager ?? lastDisplay,
                manager.isDisplayCriteriaMatchingEnabled,
                let transition = DisplaySwitch(switching: manager.isDisplayModeSwitchInProgress)
            {
                try await Self.settle(manager, during: transition)
                try Task.checkCancellation()
            }
        #endif
        // Do not let device locale or a route change reselect a Jellyfin audio track.
        player.appliesMediaSelectionCriteriaAutomatically = selection.isLive || (url.isFileURL && ticket?.audio.isEmpty != false)
        var item = AVPlayerItem(url: url)
        if let original = ticket, original.direct, original.audio.count > 1,
            let track = original.audio.first(where: { $0.id == original.audioIndex })
        {
            // Independent MP4 tracks can play simultaneously if there is no alternate group.
            // Ambiguous/missing language tags also require one explicitly selected server stream.
            let group = try await item.asset.loadMediaSelectionGroup(for: .audible)
            try Task.checkCancellation()
            if let group, group.options.count == original.audio.count, let option = Self.option(group, track) {
                audioGroup = group
                item.select(option, in: group)
            } else if original.supportsMPV {
                ticket = try original.usingMPV()
                return try await startMPV()
            } else {
                guard let client else { throw PlaybackIssue.unavailableAudio }
                let single = try await client.prepare(
                    original.item, audio: track.id,
                    captions: original.captionIndex, requireStream: true, policy: ViewingPreferences.policy,
                    maxBitrate: ViewingPreferences.maxBitrate,
                    mediaSource: original.mediaSource)
                try Task.checkCancellation()
                ticket = single.withVersions(original.versions)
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
        if let ticket, !url.isFileURL || !ticket.captions.isEmpty { loadCaptions(for: ticket, item: item) }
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
        // AVPlayer can be ready with only the video enabled. Check the
        // actual tracks before recording a successful direct play.
        if let ticket, ticket.direct {
            let enabled = item.tracks.filter(\.isEnabled).compactMap { $0.assetTrack?.mediaType }
            guard enabled.contains(.video) else { throw PlaybackIssue.unsupported }
            if ticket.audioIndex != nil && !enabled.contains(.audio) {
                throw PlaybackIssue.unavailableAudio
            }
        }
        // A transport-stream fallback must produce video. A standalone HLS
        // entry can also be a radio station.
        if requireLiveVideo, !item.tracks.contains(where: { $0.isEnabled && $0.assetTrack?.mediaType == .video }) {
            throw PlaybackIssue.unsupported
        }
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
        return beganEarly
    }

    // Fetching a whole WebVTT track must never hold up video startup. Only
    // the most recent request may publish cues or change native selection.
    private func loadCaptions(for ticket: Ticket, item: AVPlayerItem?) {
        cancelReplay()
        alignmentRequest?.cancel()
        aligning = false
        alignmentMessage = nil
        audioDelayMS = mpv == nil ? 0 : savedAudioDelay?(ticket) ?? 0
        mpv?.setAudioDelay(audioDelayMS)
        originalDelay = savedDelay?(ticket) ?? 0
        mpv?.setSubtitleDelay(subtitleDelayMS)
        captionRequest?.cancel()
        captions = nil
        let prepared = openingBitmap
        openingBitmap = nil
        guard !ticket.renderedCaption else { return }
        let track = ticket.captions.first { $0.id == ticket.captionIndex }
        if let mpv, mpv.selectSubtitle(ticket) { return }
        guard ticket.direct || track != nil else { return }
        let id = generation
        captionRequest = Task { [weak self, client] in
            var group: AVMediaSelectionGroup?
            if ticket.direct, let item {
                group = try? await item.asset.loadMediaSelectionGroup(for: .legible)
                guard !Task.isCancelled, self?.generation == id else { return }
                if let group { item.select(nil, in: group) }
            }
            guard let track else { return }
            if track.bitmapFormat != nil, track.IsExternal == true, let client, let player = self?.mpv {
                do {
                    let bitmap: BitmapSubtitle
                    if let prepared { bitmap = prepared }
                    else { bitmap = try await client.bitmapSubtitle(ticket) }
                    guard !Task.isCancelled, self?.generation == id, self?.mpv === player else { return }
                    try await player.selectBitmap(bitmap, index: track.id)
                    return
                } catch {
                    guard !Task.isCancelled, self?.generation == id, self?.mpv === player else { return }
                }
            }
            if track.IsTextSubtitleStream == true, let fetched = try? await client?.subtitles(ticket) {
                guard !Task.isCancelled, self?.generation == id else { return }
                self?.captions = fetched
                return
            }
            guard !Task.isCancelled, self?.generation == id else { return }
            if let item, let group, let option = Self.option(group, track) {
                item.select(option, in: group)
            } else {
                self?.fallback = "These subtitles are unavailable without embedding them in the video."
            }
        }
    }

    private func cancelReplay() {
        if replayEnd != nil, let mpv, let ticket, ticket.captionIndex < 0 { _ = mpv.selectSubtitle(ticket) }
        replayRequest?.cancel()
        replayRequest = nil
        replayText = nil
        replayEnd = nil
    }

    // Temporary WebVTT is display-only. Never change the selected ticket,
    // persist a track preference or post a different track to Jellyfin.
    private func replay(from origin: Double, to target: Double) {
        cancelReplay()
        guard !usingDownloadedSubtitles, UserDefaults.standard.bool(forKey: ViewingPreferences.replayCaptions),
            let client, let ticket, ticket.captionIndex < 0, target < origin,
            !player.isExternalPlaybackActive else { return }
        let audio = ticket.audio.first { $0.id == ticket.audioIndex }
        let tracks = ticket.captions.filter { $0.IsTextSubtitleStream == true && $0.IsForced != true }
        let code = Track.languageCode(audio?.Language)
        let preferred = ViewingPreferences.tracks(ticket.audio, tracks).captions
        guard let track = tracks.first(where: { $0.id == preferred })
            ?? tracks.first(where: { code != nil && Track.languageCode($0.Language) == code })
            ?? tracks.first(where: { $0.IsDefault == true }) ?? (tracks.count == 1 ? tracks.first : nil)
        else { return }
        let temporary = ticket.selecting(audio: ticket.audioIndex, captions: track.id)
        if let mpv, mpv.selectSubtitle(temporary) {
            replayEnd = origin
            return
        }
        replayRequest = Task { [weak self] in
            guard let text = try? await client.subtitles(temporary), !Task.isCancelled, let self else { return }
            self.replayText = text
            self.replayEnd = text.endOfReplay(at: origin)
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

    private func report(_ event: ProgressEvent, saveSelection: Bool = false, restarting: Bool = false) {
        guard let ticket else { return }
        if !restarting, let (session, title) = traktPlayback {
            session.observe(event, id: traktPlayID, title: title, seconds: position, duration: ticket.item.duration, paused: paused)
        }
        if let localOriginal {
            if event != .play && position.isFinite {
                currentHistory?.recordOffline(ticket, seconds: max(0, position), baseline: localOriginal.baseline, downloadID: localOriginal.id)
            }
            return
        }
        if case .file(let file) = choice {
            if event != .play && position.isFinite {
                let ended = ticket.item.duration > 0 && position + 0.5 >= ticket.item.duration
                if let copy = file.download {
                    currentHistory?.recordOffline(ticket, seconds: max(0, position), baseline: copy.baseline, downloadID: copy.id)
                } else { fileProgress?(file, ended ? 0 : max(0, position)) }
            }
            return
        }
        currentHistory?.submit(
            event, ticket: ticket, seconds: position, paused: paused || event == .stop, saveSelection: saveSelection)
    }

    func toggle() {
        run.interacted()
        setPaused(!enginePaused)
    }

    func setPaused(_ value: Bool) {
        guard !retainsVideoSurface else { return }
        if let mpv {
            if value { mpv.pause() } else { mpv.play() }
        } else if value { player.pause() } else if #available(iOS 16, *) { player.play() }
        else { player.playImmediately(atRate: Float(speed)) }
    }

    func setSpeed(_ rate: Float) {
        guard rate.isFinite, (0.25...4).contains(rate) else { return }
        applySpeed(rate)
        if let ticket { didChangeSpeed?(ticket.item, speed) }
    }

    private func applySpeed(_ rate: Float) {
        speed = Double(rate)
        if let mpv { mpv.setRate(Double(rate)) }
        else {
            if #available(iOS 16, *) { player.defaultRate = rate }
            if player.rate > 0 { player.rate = rate }
        }
    }

    func seek(_ delta: Double) {
        guard ready, delta.isFinite else { return }
        let current = currentTime
        let base = pendingSeek ?? (current.isFinite ? current : position)
        seek(to: base + delta)
    }

    func seek(to seconds: Double, automatic: Bool = false) {
        guard ready, let ticket, seconds.isFinite else { return }
        if !automatic { run.interacted() }
        run.resetClock()
        let end = ticket.item.duration > 0 ? ticket.item.duration : (player.currentItem?.duration.seconds ?? .nan)
        guard end.isFinite, end > 0 else { return }
        cancelReplay()
        let origin = position
        let target = min(end, max(0, seconds))
        let request = seekState.begin(at: target)
        let id = generation
        let complete: @MainActor (Double?) -> Void = { [weak self] actual in
            guard let self, self.generation == id, self.seekState.pending == request else { return }
            guard self.seekState.complete(request, actual: actual), let actual else { return }
            if origin - actual >= 2 && origin - actual <= 30.5 { self.replay(from: origin, to: actual) }
            self.position = actual
            #if os(iOS)
                self.controls.update(self)
            #endif
            if self.paused { self.report(.progress) }
        }
        if let mpv {
            mpvSeek?.cancel()
            mpvSeek = Task {
                let actual = try? await mpv.seek(to: target)
                if !Task.isCancelled { complete(actual) }
            }
        } else {
            player.currentItem?.seek(
                to: CMTime(seconds: target, preferredTimescale: 600),
                toleranceBefore: .zero, toleranceAfter: .zero
            ) { [weak self] moved in
                Task { @MainActor in complete(moved ? self?.currentTime : nil) }
            }
        }
    }

    func chooseVersion(_ version: PlaybackVersion, at seconds: Double) {
        guard let choice, version.route != nil,
            (ticket?.versions ?? versionChoice?.versions)?.contains(where: { $0.id == version.id }) == true
        else { return }
        play(choice, at: seconds, startPaused: paused, versionID: version.id)
    }

    var displayedChannel: Channel? {
        guard case .channel(let channel, _) = choice else { return nil }
        return pendingChannel ?? channel
    }

    var canStep: Bool { choice?.isLive == true && channelOrder.canStep }

    func step(forward: Bool, in library: Library) {
        guard let channel = displayedChannel,
            let id = channelOrder.neighbour(of: channel.id, forward: forward),
            let target = library.stations[id], let account = library.account(for: target)
        else { return }
        queueChannel(target, account: account, stepping: true)
    }

    func queueChannel(_ target: Channel, account: Account, stepping: Bool = false) {
        tuneRequest?.cancel()
        tuneRequest = nil
        pendingChannel = nil
        guard case .channel(let current, _) = choice else { return }
        // A provider fallback can change a station's URL. Stepping back to
        // that station keeps its working route. Explicit replay picks use the URL.
        if current.id == target.id && (stepping || current.url == target.url) { return }
        let requestedAt = ContinuousClock.now
        let deadline = requestedAt + Self.channelStepDelay
        guard stepping && ready else {
            play(.channel(target, account), requestedAt: requestedAt, openAfter: stepping ? deadline : nil)
            return
        }
        // Keep the picture and sound until the viewer settles. Reversing back
        // to the current station above cancels the preview without a restart.
        pendingChannel = target
        tuneRequest = Task { [weak self] in
            do { try await Self.wait(until: deadline) } catch { return }
            guard !Task.isCancelled, let self, self.pendingChannel?.id == target.id else { return }
            self.play(.channel(target, account), requestedAt: requestedAt)
        }
    }

    // Only offer start-over when the current HLS timeline has a real
    // date mapping and the programme still fits in the seekable window.
    var programmeStart: Double? {
        guard ready, case .channel(let station, _) = choice, let range = liveWindow,
            let programme = station.current(at: .now), let item = player.currentItem,
            let date = item.currentDate() else { return nil }
        let target = item.currentTime().seconds + programme.start.timeIntervalSince(date)
        return range.contains(target) && position - target >= 2 ? target : nil
    }

    func restartProgramme() {
        guard let programmeStart else { return }
        player.seek(to: CMTime(seconds: programmeStart, preferredTimescale: 600))
        player.play()
    }

    func seekLive(back seconds: Double?) {
        guard ready, choice?.isLive == true, let range = liveWindow else { return }
        if let mpv {
            let target = seconds.map { mpv.position - $0 } ?? (range.upperBound - 0.35)
            let bounded = max(range.lowerBound, min(range.upperBound, target))
            mpvSeek?.cancel()
            mpvSeek = Task {
                _ = try? await mpv.seek(to: bounded)
                if !Task.isCancelled, seconds == nil { mpv.play() }
            }
            return
        }
        guard let item = player.currentItem else { return }
        let now = item.currentTime().seconds
        guard now.isFinite else { return }
        if let seconds {
            let time = max(range.lowerBound, min(range.upperBound, now - seconds))
            player.seek(to: CMTime(seconds: time, preferredTimescale: 600))
        } else {
            player.seek(to: .positiveInfinity)
            player.play()
        }
    }

    func chooseAudio(_ track: Track) {
        guard let choice, let audioChoice, audioChoice.tracks.contains(track) else { return }
        play(choice, audio: track.id, captions: audioChoice.captions, at: requestedPosition, startPaused: paused, explicitSelection: true)
    }

    func retry() {
        if let choice {
            play(
                choice, audio: ticket?.audioIndex, captions: ticket?.captionIndex, at: ticket == nil ? requestedPosition : position,
                startPaused: paused, preferMPV: ticket?.engine == .mpv)
        }
    }

    func changeTracks(audio: Int?, captions: Int) {
        guard ready, let choice, let ticket else { return }
        let selected = ticket.audio.first { $0.id == audio }
        guard selected != nil || ticket.audio.isEmpty,
            captions == -1 || ticket.captions.contains(where: { $0.id == captions })
        else { return }
        if let selected, !ticket.playsOriginalAudio(selected) && !ViewingPreferences.policy.allowsConversion {
            fallback = PlaybackIssue.audioConversionRequired.localizedDescription
            return
        }
        if captions != ticket.captionIndex || audio == ticket.audioIndex { subtitles?.useBuiltIn() }
        if ticket.renderedCaption || (captions != ticket.captionIndex && client?.account.source == .jellyfin &&
            ticket.captions.contains(where: {
                $0.id == captions && $0.bitmapFormat != nil &&
                ((mpv == nil && ticket.supportsMPV) ||
                    (ViewingPreferences.policy == .whenNeeded && (mpv == nil || $0.IsExternal == true)))
            })) {
            play(choice, audio: audio, captions: captions, at: pendingSeek ?? position,
                 startPaused: paused, explicitSelection: true)
            return
        }
        fallback = nil
        if let mpv {
            audioSwitch?.cancel()
            let updated = ticket.selecting(audio: audio, captions: captions)
            audioSwitch = Task { [weak self] in
                do {
                    try await mpv.selectAudio(updated)
                    guard !Task.isCancelled, let self, self.mpv === mpv else { return }
                    self.ticket = updated
                    mpv.setAudioDelay(self.audioDelayMS)
                    if captions != ticket.captionIndex { self.loadCaptions(for: updated, item: nil) }
                    self.didSelectTracks?(updated, audio != ticket.audioIndex)
                    self.report(.progress, saveSelection: true)
                } catch {
                    guard !Task.isCancelled, self?.mpv === mpv else { return }
                    self?.fallback = PlaybackIssue.unavailableAudio.localizedDescription
                }
            }
            return
        }
        guard let item = player.currentItem else { return }
        let native = selected.flatMap { track in audioGroup.flatMap { Self.option($0, track) } }
        let needsMPV = ticket.supportsMPV && (
            (selected.map { !ticket.directAudioCodecs.contains($0.Codec?.lowercased() ?? "") } ?? false)
            || ticket.captions.contains { $0.id == captions && $0.IsExternal != true && $0.IsTextSubtitleStream == false })
        if !needsMPV && (audio == ticket.audioIndex || native != nil) {
            if let native, let audioGroup, audio != ticket.audioIndex { item.select(native, in: audioGroup) }
            let updated = ticket.selecting(audio: audio, captions: captions)
            self.ticket = updated
            if captions != ticket.captionIndex { loadCaptions(for: updated, item: item) }
            didSelectTracks?(updated, audio != ticket.audioIndex)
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

    @discardableResult private func shutdown(sameTitle: Bool = false) -> Task<Void, Never> {
        #if os(tvOS)
            pipOwner = nil
        #endif
        closeTile()
        openingBitmap = nil
        let old = operation
        let lease = if case .file(let file) = choice { file } else { nil as FilePlayback? }
        old?.cancel()
        player.currentItem?.cancelPendingSeeks()
        audioGroup = nil
        audioChoice = nil
        versionChoice = nil
        tuneRequest?.cancel()
        tuneRequest = nil
        pendingChannel = nil
        liveWindow = nil
        liveSeekActions = LiveSeekActions()
        sceneRequest?.cancel()
        sceneRequest = nil
        scenes = nil
        sceneImages = nil
        cancelReplay()
        captionRequest?.cancel()
        captionRequest = nil
        segmentRequest?.cancel()
        segmentRequest = nil
        segments = []
        let requested = pendingSeek
        seekState = PlaybackSeek()
        let live = choice?.isLive == true
        let stream = relay
        let direct = live ? mpv : nil
        let wasPlaying = began
        let playlist: Bool
        if case .channel(_, let account) = choice { playlist = account.source == .playlist }
        else { playlist = false }
        if began || stream != nil || direct != nil, case .channel(_, let account) = choice, account.source == .xtream {
            releasedStream = (account.id, .now + .seconds(25))
        }
        if began {
            if completedCredits, let ticket {
                position = ticket.item.duration
                completedCredits = false
            } else if let requested {
                position = requested
            } else if currentTime.isFinite, currentTime >= 0 {
                position = currentTime
            }
            #if os(tvOS)
                if handoff == nil { report(.stop, restarting: sameTitle) }
            #else
                report(.stop, restarting: sameTitle)
            #endif
            began = false
        }
        traktPlayback = nil
        currentHistory = nil
        localOriginal = nil
        #if os(iOS)
            controls.end()
        #endif
        stopMPV()
        audioDelayMS = 0
        #if os(tvOS) && !KATER_AV_ONLY
            let display = releaseVideo()
        #else
            player.pause()
            player.replaceCurrentItem(with: nil)
        #endif
        if issue == nil { endStream() }
        subtitles?.close()
        subtitles = nil
        originalDelay = 0
        captions = nil
        ticket = nil
        client = nil
        relay = nil
        ready = false
        return Task {
            await old?.value
            #if os(tvOS) && !KATER_AV_ONLY
                await display?.value
            #endif
            await direct?.waitForClose()
            withExtendedLifetime(lease) {}
            await stream?.stop()
            // M3U has no availability endpoint. Allow the origin to observe
            // the disconnect before opening the next continuous response.
            if live && (direct == nil ? (wasPlaying || stream != nil) : playlist) {
                try? await Task.sleep(for: .milliseconds(300))
            }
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
            didStop?(previous)
        }
    }

    func switchEpisode(to next: Film, in catalogue: Catalogue) {
        guard case .film(let current, let account) = choice, current.isEpisode, next.isEpisode,
            let title = catalogue.title(for: current),
            title.id == catalogue.title(for: next)?.id, current.id != next.id,
            next.id.hasPrefix(account.id.uuidString + "/"), nextEpisode == nil
        else { return }
        #if os(tvOS)
            // Back during a failed or cancelled switch restores the playing
            // episode. Choosing another row never completes the outgoing one.
            if let choice, let ticket, ready {
                beginHandoff(from: choice, ticket: ticket, complete: false)
                run = ViewingRun()
                play(.film(next, account), continuing: true)
                return
            }
        #endif
        play(.film(next, account))
    }

    func advance(automatic: Bool = false) {
        guard let next = nextEpisode ?? (ready ? upcoming : nil), case .film(_, let current) = choice,
            let account = owner?(next) ?? (current.owns(next.id) ? current : nil)
        else { return }
        if let sleepDeadline, sleepDeadline <= .now { stop(); return }
        #if os(tvOS)
            if nextEpisode == nil, usesEpisodeControls, let choice, let ticket {
                guard case .next(let marker) = episodeAction(controls: true) else { return }
                beginHandoff(from: choice, ticket: ticket, complete: marker != nil)
            }
            let deferCompletion = handoff != nil
        #else
            let deferCompletion = false
        #endif
        if automatic && !deferCompletion && nextEpisode == nil && creditsNext != nil {
            // Terminal credits advanced by the countdown count as completing this item.
            completedCredits = true
        }
        run.advance(automatic: automatic)
        play(.film(next, account), continuing: true)
    }

    func finish() async {
        let journal = currentHistory
        didStop = nil
        if choice != nil { stop() }
        await operation?.value
        await journal?.flush()
    }

    func stop() {
        #if os(tvOS)
            finishHandoff(started: false)
        #endif
        holdForDoubleSpeed(false)
        setSleepTimer()
        generation = UUID()
        let ended = shutdown()
        let endedItem = if case .film(let film, _) = choice, nextEpisode == nil { film } else { nil as Film? }
        nextEpisode = nil
        choice = nil
        reconnecting = false
        recovery = nil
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
    static let avPlayerOnly = "playback.avPlayerOnly"
    static var enableMPV: Bool {
        #if KATER_AV_ONLY
            false
        #else
            !UserDefaults.standard.bool(forKey: avPlayerOnly)
        #endif
    }
    static let replayCaptions = "playback.replayCaptions"
    static let liveHistory = "playback.liveHistory"
    static let autoplay = ConfigurationSnapshot.Preference.autoplay.rawValue
    static let autoplayByDefault = true
    static let smartResume = ConfigurationSnapshot.Preference.smartResume.rawValue
    static var autoplayEnabled: Bool {
        UserDefaults.standard.object(forKey: autoplay) as? Bool ?? autoplayByDefault
    }
    static let audio = "playback.audio"
    static let subtitles = "playback.subtitles"
    static var forcedOnly: Bool { UserDefaults.standard.string(forKey: subtitles) == "forced" }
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
            guard let code else { return nil }
            let matching = tracks.filter {
                !$0.commentary && !$0.audioDescription && Track.languageCode($0.Language) == code
            }
            if matching.first?.Type == "Audio" {
                let plain = matching.filter { $0.IsHearingImpaired != true }
                return (plain.first { $0.IsDefault == true } ?? plain.first ?? matching.first)?.id
            }
            return matching.first?.id
        }
        let audioID = sound == "original" ? nil : choose(sound, from: audioTracks)
        let subtitleID = text == "off" ? -1 : (["server", "forced"].contains(text) ? nil : choose(text, from: textTracks))
        return (audioID, subtitleID, (sound != "original" && audioID == nil) || (!["server", "forced"].contains(text) && subtitleID == nil))
    }
}
