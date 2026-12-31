import AVFoundation
import MediaCore
import MediaPlayer

/// Only media labels belong on a shared display. Some providers use the
/// entire stream address as a fallback channel name.
struct DisplayLabels: Equatable {
    let title: String
    let detail: String

    init(_ choice: Playback.Choice, at date: Date = .now) {
        switch choice {
        case .channel(let channel, _):
            title = Self.label(channel.name, fallback: "Live TV")
            detail = Self.label(channel.current(at: date)?.title, fallback: "Live")
        case .file(let file):
            title = Self.label(file.item.name, fallback: "Video")
            detail = Self.label(file.item.subtitle, fallback: "Video")
        case .film(let film, _):
            title = Self.label(film.name, fallback: film.series == nil ? "Film" : "Series")
            detail = Self.label(film.subtitle, fallback: film.episode ?? "Film")
        }
    }

    static func label(_ text: String?, fallback: String) -> String {
        guard let text, !text.isEmpty else { return fallback }
        let lower = (text.removingPercentEncoding ?? text).lowercased()
        let sensitive = ["://", "api_key=", "token=", "username=", "password=", "/live/", "?key="]
        guard !sensitive.contains(where: lower.contains) else { return fallback }
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return line.isEmpty ? fallback : String(line.prefix(180))
    }
}

/// System media commands operate the active session.
/// No second MPNowPlayingSession is attached to AVKit's player.
@MainActor
final class SystemPlayback {
    enum Action: Sendable { case play, pause, toggle, stop, next, previous, skip, back, scrub }
    private static weak var owner: SystemPlayback?

    private func claim() {
        Self.owner?.end()
        Self.owner = self
    }

    private var targets: [(MPRemoteCommand, Any)] = []
    private var labels: DisplayLabels?
    private var artwork: MPMediaItemArtwork?
    private var artworkRequest: Task<Void, Never>?
    private(set) var listeningRate: Float?
    private(set) var videoRate: Float?

    #if os(iOS)
        func prepare(_ item: AVPlayerItem, for choice: Playback.Choice) {
            let display = DisplayLabels(choice)
            labels = display
            item.externalMetadata = [
                metadata(.commonIdentifierTitle, display.title),
                metadata(.commonIdentifierArtist, display.detail),
            ]
        }

        private func metadata(_ key: AVMetadataIdentifier, _ value: String) -> AVMetadataItem {
            let field = AVMutableMetadataItem()
            field.identifier = key
            field.value = value as NSString
            field.extendedLanguageTag = "und"
            return field
        }

        func start(_ playback: Playback) {
            claim()
            let center = MPRemoteCommandCenter.shared()
            let start = playback.startedAt
            func register(_ command: MPRemoteCommand, _ action: Action) {
                let token = command.addTarget { @Sendable [weak self, weak playback] event in
                    let seconds = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime
                    Task { @MainActor in
                        guard let self, let playback, Self.owner === self, playback.startedAt == start, playback.ready else { return }
                        playback.controls.perform(action, on: playback, seconds: seconds)
                    }
                    return .success
                }
                command.isEnabled = true
                targets.append((command, token))
            }
            register(center.playCommand, .play)
            register(center.pauseCommand, .pause)
            register(center.togglePlayPauseCommand, .toggle)
            if playback.choice?.isLive == true {
                // Stop releases Now Playing, so a later Play can start another
                // app. Live TV can pause in place. Close still ends the stream.
                center.stopCommand.isEnabled = false
            } else {
                register(center.stopCommand, .stop)
            }
            if playback.canStep {
                register(center.nextTrackCommand, .next)
                register(center.previousTrackCommand, .previous)
            }
            if playback.ticket != nil {
                center.skipBackwardCommand.preferredIntervals = [10]
                center.skipForwardCommand.preferredIntervals = [10]
                register(center.skipBackwardCommand, .back)
                register(center.skipForwardCommand, .skip)
                register(center.changePlaybackPositionCommand, .scrub)
            }
            update(playback)
        }

        func perform(_ action: Action, on playback: Playback, seconds: Double? = nil) {
            guard playback.ready else { return }
            switch action {
            case .play: playback.setPaused(false)
            case .pause: playback.setPaused(true)
            case .toggle: playback.toggle()
            case .stop: playback.stop()
            case .next, .previous:
                if let library = playback.library { playback.step(forward: action == .next, in: library) }
            case .skip: playback.seek(10)
            case .back: playback.seek(-10)
            case .scrub:
                guard let seconds else { return }
                playback.seek(to: seconds)
            }
        }

        func update(_ playback: Playback) {
            guard Self.owner === self, playback.ready, let choice = playback.choice else { return }
            let display = DisplayLabels(choice)
            if display != labels, let item = playback.player.currentItem { prepare(item, for: choice) }
            let rate = playback.playingRate
            videoRate = rate
            var info: [String: Any] = [
                MPMediaItemPropertyTitle: display.title,
                MPMediaItemPropertyArtist: display.detail,
                MPNowPlayingInfoPropertyIsLiveStream: choice.isLive,
                MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
                MPNowPlayingInfoPropertyPlaybackRate: rate,
            ]
            if let film = playback.ticket?.item {
                info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = playback.position
                if film.duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = film.duration }
            }
            MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        }
    #endif

    #if !KATER_IOS15
        func startMusic(_ music: MusicPlayback) {
            claim()
            let center = MPRemoteCommandCenter.shared()
            let generation = music.generation
            func register(_ command: MPRemoteCommand, _ action: Action) {
                let token = command.addTarget { @Sendable [weak self, weak music] event in
                    let seconds = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime
                    Task { @MainActor in
                        guard let self, let music, Self.owner === self, music.generation == generation else { return }
                        music.perform(action, seconds: seconds)
                    }
                    return .success
                }
                command.isEnabled = true
                targets.append((command, token))
            }
            register(center.playCommand, .play)
            register(center.pauseCommand, .pause)
            register(center.togglePlayPauseCommand, .toggle)
            register(center.stopCommand, .stop)
            register(center.nextTrackCommand, .next)
            register(center.previousTrackCommand, .previous)
            register(center.changePlaybackPositionCommand, .scrub)
            updateMusic(music)
            guard let id = music.current?.artwork, let client = music.accounts.client(for: id.scope.id) else { return }
            artworkRequest = Task { [weak self, weak music] in
                guard let data = try? await client.artwork(id), !Task.isCancelled,
                      let music, music.generation == generation, let self, let image = BookImage(data: data) else { return }
                artwork = MPMediaItemArtwork(boundsSize: image.size) { @Sendable _ in image }
                updateMusic(music)
            }
        }

        func updateMusic(_ music: MusicPlayback) {
            guard Self.owner === self, let track = music.current, !targets.isEmpty else { return }
            var info: [String: Any] = [
                MPMediaItemPropertyTitle: DisplayLabels.label(track.title, fallback: Languages.current.label("Music")),
                MPMediaItemPropertyArtist: DisplayLabels.label(track.artist, fallback: ""),
                MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
                MPNowPlayingInfoPropertyIsLiveStream: false,
                MPNowPlayingInfoPropertyPlaybackRate: music.rate,
                MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
                MPNowPlayingInfoPropertyElapsedPlaybackTime: music.elapsed,
                MPNowPlayingInfoPropertyPlaybackQueueIndex: music.queue.index,
                MPNowPlayingInfoPropertyPlaybackQueueCount: music.queue.order.count
            ]
            if music.duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = music.duration }
            if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
            MPNowPlayingInfoCenter.default().nowPlayingInfo = info
            #if os(macOS)
                MPNowPlayingInfoCenter.default().playbackState = music.playing ? .playing : .paused
            #endif
        }
    #endif

    func startListening(_ audio: Listening) {
        claim()
        let center = MPRemoteCommandCenter.shared()
        let generation = audio.generation
        func register(_ command: MPRemoteCommand, _ action: Action) {
            let token = command.addTarget { @Sendable [weak self, weak audio] event in
                let seconds = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime
                Task { @MainActor in
                    guard let self, let audio, Self.owner === self, audio.generation == generation else { return }
                    audio.perform(action, seconds: seconds)
                }
                return .success
            }
            command.isEnabled = true
            targets.append((command, token))
        }
        center.skipBackwardCommand.preferredIntervals = [15]
        center.skipForwardCommand.preferredIntervals = [30]
        register(center.playCommand, .play)
        register(center.pauseCommand, .pause)
        register(center.togglePlayPauseCommand, .toggle)
        register(center.stopCommand, .stop)
        register(center.skipBackwardCommand, .back)
        register(center.skipForwardCommand, .skip)
        register(center.changePlaybackPositionCommand, .scrub)
        guard let book = audio.current, book.hasCover else { return }
        artworkRequest = Task { [weak self, weak audio] in
            guard let audio, let image = await audio.cover(book),
                  !Task.isCancelled, audio.generation == generation, let self else { return }
            // MediaPlayer requests the cover on its own queue, outside MainActor.
            artwork = MPMediaItemArtwork(boundsSize: image.size) { @Sendable _ in image }
            updateListening(audio)
        }
    }

    func updateListening(_ audio: Listening) {
        guard Self.owner === self, let book = audio.current, !targets.isEmpty else { return }
        let rate = audio.effectiveRate
        listeningRate = rate
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: DisplayLabels.label(book.title, fallback: Languages.current.label("Audiobook")),
            MPMediaItemPropertyArtist: DisplayLabels.label(book.author, fallback: ""),
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyIsLiveStream: false,
            MPNowPlayingInfoPropertyPlaybackRate: rate,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: audio.speed,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: audio.position,
            MPMediaItemPropertyPlaybackDuration: audio.duration,
        ]
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        if let chapter = audio.chapter, let chapters = audio.session?.chapters,
           let index = chapters.firstIndex(where: { $0.id == chapter.id }) {
            info[MPNowPlayingInfoPropertyChapterNumber] = index
            info[MPNowPlayingInfoPropertyChapterCount] = chapters.count
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        #if os(macOS)
            MPNowPlayingInfoCenter.default().playbackState = audio.playing ? .playing : .paused
        #endif
    }

    func end() {
        labels = nil
        artworkRequest?.cancel()
        artworkRequest = nil
        artwork = nil
        videoRate = nil
        listeningRate = nil
        guard Self.owner === self else { return }
        Self.owner = nil
        for (command, token) in targets {
            command.removeTarget(token)
            command.isEnabled = false
        }
        targets.removeAll()
        #if os(macOS)
            MPNowPlayingInfoCenter.default().playbackState = .stopped
        #endif
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }
}
