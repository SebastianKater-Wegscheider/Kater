// SPDX-License-Identifier: MPL-2.0
import AVFoundation
import MediaCore
import SwiftUI

enum MusicCollection: Codable, Identifiable, Sendable {
    case album(MusicAlbum), playlist(MusicPlaylist), artist(MusicArtist)
    var id: MusicID {
        switch self {
        case .album(let album): album.id
        case .artist(let artist): artist.id
        case .playlist(let playlist): playlist.id
        }
    }
    var name: String {
        switch self {
        case .album(let album): album.name
        case .artist(let artist): artist.name
        case .playlist(let playlist): playlist.name
        }
    }
    var artwork: MusicID? {
        switch self {
        case .album(let album): album.artwork
        case .artist(let artist): artist.artwork
        case .playlist(let playlist): playlist.artwork
        }
    }
}

@Observable @MainActor
final class MusicPlayback {
    let accounts = MusicAccounts()
    @ObservationIgnored weak var library: Library?
    @ObservationIgnored weak var video: Playback?
    private(set) var queue = MusicQueue()
    private(set) var recent: [MusicCollection] = []
    private(set) var saved: [MediaCore.MusicTrack] = []
    private(set) var savedAlbums: [MusicAlbum] = []
    private(set) var playing = false
    private(set) var loading = false
    private(set) var issue: MusicLibraryError?
    private(set) var elapsed: Double = 0
    private(set) var duration: Double = 0
    private(set) var generation = UUID()
    private(set) var storageIssue = false
    var expanded = false
    var current: MediaCore.MusicTrack? { queue.current?.track }
    var visible: Bool { current != nil && library?.listening.current == nil && video?.choice == nil }
    var rate: Float { player?.rate ?? 0 }
    private let controls = SystemPlayback()
    @ObservationIgnored private var player: AVPlayer?
    @ObservationIgnored private var lease: ListeningStream?
    @ObservationIgnored private var operation: Task<Void, Never>?
    @ObservationIgnored private var tick: Task<Void, Never>?
    @ObservationIgnored private var writing: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    private struct Snapshot: Codable {
        var queue: MusicQueue?
        var recent: [MusicCollection]
        var saved: [MediaCore.MusicTrack]
        var albums: [MusicAlbum]?
        var selected: UUID?
    }

    func restore() async {
        let version = generation
        await accounts.restore()
        guard version == generation else { return }
        do {
            guard let data = try await accounts.loadSession(), generation == version else { return }
            let state = try JSONDecoder().decode(Snapshot.self, from: data)
            let scopes = Set(accounts.connections.map(\.scope))
            recent = state.recent.filter { scopes.contains($0.id.scope) }
            saved = state.saved.filter { scopes.contains($0.id.scope) }
            savedAlbums = (state.albums ?? []).filter { scopes.contains($0.id.scope) }
            if let selected = state.selected { accounts.select(selected) }
            if let snapshot = state.queue, let scope = snapshot.scope, scopes.contains(scope),
               let restored = MusicQueue.restore(try JSONEncoder().encode(snapshot), in: scope) {
                queue = restored
                elapsed = queue.elapsed
                duration = Double(current?.seconds ?? 0)
            }
        } catch { if version == generation { storageIssue = true } }
    }

    func checkpoint() {
        guard !accounts.connections.isEmpty else { return }
        if let id = queue.current?.id { queue.record(elapsed, for: id) }
        let state = Snapshot(queue: current == nil ? nil : queue, recent: recent, saved: saved,
                             albums: savedAlbums, selected: accounts.selectedID)
        let previous = writing
        let target = accounts.connections.map(\.id)
        writing = Task { [weak self] in
            await previous?.value
            guard let self, !Task.isCancelled, accounts.connections.map(\.id) == target else { return }
            do {
                let data = try JSONEncoder().encode(state)
                try await accounts.saveSession(data)
                storageIssue = false
            } catch { if !Task.isCancelled { storageIssue = true } }
        }
    }

    func suspend() async {
        relinquish()
        await writing?.value
        accounts.deactivate()
        queue = MusicQueue()
        saved = []
        savedAlbums = []
        recent = []
        elapsed = 0
        duration = 0
        storageIssue = false
        library = nil
    }

    func renewed(_ account: MusicConnection) {
        if queue.scope == account.scope && issue == .reauthenticate {
            // Keep the queue and elapsed time. Only Play starts another stream.
            issue = nil
        }
        accountsChanged()
    }

    func accountsChanged() {
        let active = Set(accounts.connections.map(\.scope))
        if let scope = queue.scope, !active.contains(scope) { stop() }
        recent.removeAll { !active.contains($0.id.scope) }
        savedAlbums.removeAll { !active.contains($0.id.scope) }
        saved.removeAll { !active.contains($0.id.scope) }
        checkpoint()
    }

    func toggleSaved(_ track: MediaCore.MusicTrack) {
        guard accounts.client(for: track.id.scope.id) != nil else { return }
        if saved.contains(where: { $0.id == track.id }) { saved.removeAll { $0.id == track.id } }
        else { saved.insert(track, at: 0) }
        checkpoint()
    }

    func toggleSaved(_ album: MusicAlbum) {
        guard accounts.client(for: album.id.scope.id) != nil else { return }
        if savedAlbums.contains(where: { $0.id == album.id }) { savedAlbums.removeAll { $0.id == album.id } }
        else { savedAlbums.insert(album, at: 0) }
        checkpoint()
    }

    func start(_ tracks: [MediaCore.MusicTrack], at index: Int, collection: MusicCollection?,
               artist: MusicCollection? = nil, shuffle: Bool = false) {
        guard tracks.indices.contains(index), accounts.client(for: tracks[index].id.scope.id) != nil,
              queue.start(tracks, at: index, shuffle: shuffle) else { return }
        for collection in [artist, collection].compactMap({ $0 }) where queue.scope == collection.id.scope {
            recent.removeAll { $0.id == collection.id }
            recent.insert(collection, at: 0)
            recent = Array(recent.prefix(24))
        }
        open()
    }

    func edit(_ change: (inout MusicQueue) -> Void) {
        change(&queue)
        checkpoint()
    }

    func jump(_ id: UUID) { if queue.select(id) { open() } }
    func previous() {
        if let id = queue.current?.id { queue.record(elapsed, for: id) }
        queue.previous()
        open()
    }

    func next(completed: Bool = false) {
        guard let id = queue.current?.id else { return }
        if queue.advance(from: id, completed: completed) { open() }
        else if completed { reset(); elapsed = 0; checkpoint() }
    }

    func play() {
        guard let player, issue == nil else { open(); return }
        playing = true
        player.play()
        controls.updateMusic(self)
    }

    func pause() {
        if loading { reset() }
        playing = false
        player?.pause()
        controls.updateMusic(self)
        checkpoint()
    }

    func seek(_ seconds: Double) {
        guard seconds.isFinite, duration > 0 else { return }
        elapsed = min(max(seconds, 0), duration)
        player?.seek(to: CMTime(seconds: elapsed, preferredTimescale: 600))
        controls.updateMusic(self)
        checkpoint()
    }

    func perform(_ action: SystemPlayback.Action, seconds: Double? = nil) {
        switch action {
        case .play: play()
        case .pause: pause()
        case .toggle: playing || loading ? pause() : play()
        case .stop: stop()
        case .next: next()
        case .previous: previous()
        case .scrub: if let seconds { seek(seconds) }
        case .skip, .back: break
        }
    }

    func relinquish() {
        expanded = false
        reset()
        if current != nil { checkpoint() }
    }

    func stop() {
        reset()
        queue = MusicQueue()
        elapsed = 0
        duration = 0
        expanded = false
        checkpoint()
    }

    private func reset() {
        generation = UUID()
        operation?.cancel()
        operation = nil
        tick?.cancel()
        tick = nil
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers.removeAll()
        controls.end()
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        #if !os(macOS)
            if player != nil { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        #endif
        player = nil
        lease = nil
        playing = false
        loading = false
        issue = nil
    }

    private func open() {
        guard let track = current, let client = accounts.client(for: track.id.scope.id),
              let library, !library.selectingProfile else { return }
        reset()
        if video?.choice != nil { video?.stop() }
        library.listening.stop()
        loading = true
        elapsed = queue.elapsed
        duration = Double(track.seconds ?? 0)
        checkpoint()
        let version = generation
        operation = Task { [weak self] in
            do {
                let stream = try await client.stream(track)
                guard let self, generation == version, !Task.isCancelled else { return }
                #if !os(macOS)
                    let audio = AVAudioSession.sharedInstance()
                    try audio.setCategory(.playback, mode: .default)
                    try audio.setActive(true)
                    observeInterruptions(audio, version: version)
                #endif
                lease = stream
                let item = AVPlayerItem(url: stream.url)
                let engine = AVPlayer(playerItem: item)
                player = engine
                observers.append(NotificationCenter.default.addObserver(
                    forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main
                ) { [weak self] _ in
                    Task { @MainActor in
                        guard let self, self.generation == version else { return }
                        self.next(completed: true)
                    }
                })
                observers.append(NotificationCenter.default.addObserver(
                    forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: item, queue: .main
                ) { [weak self] _ in
                    Task { @MainActor in
                        guard let self, self.generation == version else { return }
                        self.fail(.offline)
                    }
                })
                controls.startMusic(self)
                loading = false
                if elapsed > 0 { engine.seek(to: CMTime(seconds: elapsed, preferredTimescale: 600)) { _ in } }
                play()
                monitor(engine, version: version)
            } catch {
                guard let self, generation == version else { return }
                fail(error as? MusicLibraryError ?? .offline)
            }
        }
    }

    private func fail(_ error: MusicLibraryError) {
        reset()
        issue = error
        checkpoint()
    }

    private func monitor(_ engine: AVPlayer, version: UUID) {
        tick = Task { [weak self] in
            var lastSave = Date.now
            var lastRate: Float = -1
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self, generation == version, let item = engine.currentItem else { return }
                if item.status == .failed { fail(.incompatible); return }
                if item.status == .readyToPlay {
                    let time = engine.currentTime().seconds
                    if time.isFinite && time >= 0 { elapsed = time }
                    if item.duration.seconds.isFinite { duration = item.duration.seconds }
                }
                if Date.now.timeIntervalSince(lastSave) >= 15 || engine.rate != lastRate {
                    controls.updateMusic(self)
                    lastRate = engine.rate
                    lastSave = .now
                    checkpoint()
                }
            }
        }
    }

    #if !os(macOS)
    private func observeInterruptions(_ session: AVAudioSession, version: UUID) {
        let center = NotificationCenter.default
        for name in [AVAudioSession.interruptionNotification, AVAudioSession.routeChangeNotification] {
            observers.append(center.addObserver(forName: name, object: session, queue: .main) { [weak self] note in
                let began = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue
                let removed = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
                if began || removed {
                    Task { @MainActor in
                        guard let self, self.generation == version else { return }
                        self.pause()
                    }
                }
            })
        }
    }
    #endif
}
