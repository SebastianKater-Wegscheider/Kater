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

/// One short-lived transfer can move from a collection to the player even
/// when the user taps before the server has sent the first bytes.
@MainActor final class MusicWarmup {
    private let reader: UUID
    private let id: MusicID
    private var opening: Task<ListeningStream?, Never>?

    init(_ track: MediaCore.MusicTrack, client: OpenSubsonic) {
        reader = client.readerID
        id = track.id
        #if !KATER_IOS15 && (KATER_TEST || DEBUG || KATER_WARMUP_PROBE)
        opening = Task {
            await withTaskGroup(of: ListeningStream?.self) { group in
                group.addTask { try? await client.prepareFirst(track) }
                group.addTask { try? await Task.sleep(for: .seconds(2)); return nil }
                defer { group.cancelAll() }
                return await group.next() ?? nil
            }
        }
        #endif
    }

    func discard() {
        opening?.cancel()
        opening = nil
    }

    fileprivate func take(_ track: MediaCore.MusicTrack, reader: UUID) -> Task<ListeningStream?, Never>? {
        guard id == track.id, self.reader == reader else { return nil }
        defer { opening = nil }
        return opening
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
    private(set) var savedGroups: [MusicCollection] = []
    private(set) var playing = false
    private(set) var loading = false
    private(set) var issue: MusicLibraryError?
    private(set) var elapsed: Double = 0
    private(set) var duration: Double = 0
    private(set) var generation = UUID()
    // Changes even when a transport command leaves the current item in place.
    private(set) var command = UUID()
    private(set) var storageIssue = false
    var expanded = false
    var current: MediaCore.MusicTrack? { queue.current?.track }
    var visible: Bool { current != nil && library?.listening.current == nil && video?.choice == nil }
    var canAdvance: Bool { current != nil && (!queue.upcoming.isEmpty || queue.repeatMode == .all) }
    var rate: Float { player?.timeControlStatus == .playing ? player?.rate ?? 0 : 0 }
    private let controls = SystemPlayback()
    private let makePlayer: @MainActor () -> AVQueuePlayer
    @ObservationIgnored private var player: AVQueuePlayer?
    @ObservationIgnored private var transition: NSKeyValueObservation?
    @ObservationIgnored private var active: Item?
    @ObservationIgnored private var prepared: Item?
    @ObservationIgnored private var preparing: UUID?
    @ObservationIgnored private var albumContext: Task<Void, Never>?
    @ObservationIgnored private var preparation: Task<Void, Never>?
    @ObservationIgnored private var operation: Task<Void, Never>?
    @ObservationIgnored private var tick: Task<Void, Never>?
    @ObservationIgnored private var writing: Task<Void, Never>?
    @ObservationIgnored private var restoring: UUID?
    @ObservationIgnored private var pendingQueue: MusicQueue?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    /// The relay is scoped to the lifetime of this occurrence in AVFoundation.
    private struct Item {
        let id: UUID
        let stream: ListeningStream
        let item: AVPlayerItem

        init(_ id: UUID, stream: ListeningStream) {
            self.id = id
            self.stream = stream
            item = AVPlayerItem(url: stream.url)
            item.preferredForwardBufferDuration = 8
        }
    }

    init(makePlayer: @escaping @MainActor () -> AVQueuePlayer = { AVQueuePlayer() }) {
        self.makePlayer = makePlayer
    }

    private struct Snapshot: Codable {
        var queue: MusicQueue?
        var recent: [MusicCollection]
        var saved: [MediaCore.MusicTrack]
        var albums: [MusicAlbum]?
        var groups: [MusicCollection]?
        var selected: UUID?
    }

    func restore() async {
        let version = generation
        guard restoring != version else { return }
        restoring = version
        defer { if restoring == version { restoring = nil } }
        await accounts.restore()
        guard version == generation else { return }
        do {
            guard let data = try await accounts.loadSession(), generation == version else { return }
            let state = try JSONDecoder().decode(Snapshot.self, from: data)
            let scopes = Set(accounts.connections.map(\.scope))
            recent = state.recent.filter { scopes.contains($0.id.scope) }
            saved = state.saved.filter { scopes.contains($0.id.scope) }
            savedAlbums = (state.albums ?? []).filter { scopes.contains($0.id.scope) }
            savedGroups = (state.groups ?? []).filter { scopes.contains($0.id.scope) }
            if let selected = state.selected { accounts.select(selected) }
            if let snapshot = state.queue, let scope = snapshot.scope, scopes.contains(scope),
               let restored = MusicQueue.restore(try JSONEncoder().encode(snapshot), in: scope) {
                #if !os(tvOS) && !KATER_IOS15 && (KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS))))
                if restored.order.contains(where: { $0.track.localCopy != nil }) {
                    // Preserve the saved queue during validation, but never
                    // expose an unverified file or overwrite newer playback.
                    pendingQueue = restored
                    Task { [weak self, accounts] in
                        await accounts.downloads.whenChecked()
                        guard let self, version == generation, var pending = pendingQueue,
                              pending.current?.id == restored.current?.id else { return }
                        pendingQueue = nil
                        guard accounts.connections.contains(where: { $0.scope == scope }) else { return }
                        pending.retainDownloads(accounts.downloads.availableFiles)
                        queue = pending
                        elapsed = queue.elapsed
                        duration = Double(current?.seconds ?? 0)
                    }
                    return
                }
                #endif
                queue = restored
                elapsed = queue.elapsed
                duration = Double(current?.seconds ?? 0)
            }
        } catch { if version == generation { storageIssue = true } }
    }

    func checkpoint() {
        // App backgrounding can race local file verification. Connections are
        // visible then, but the queue and chosen source have not loaded yet.
        guard restoring != generation, !accounts.connections.isEmpty else { return }
        if let id = queue.current?.id { queue.record(elapsed, for: id) }
        var snapshot = current == nil ? pendingQueue : queue
        #if !KATER_IOS15 && (KATER_TEST || DEBUG)
        if queue.order.contains(where: { $0.track.catalogueOnly == true }) { snapshot = nil }
        #endif
        let state = Snapshot(queue: snapshot, recent: recent, saved: saved,
                             albums: savedAlbums, groups: savedGroups, selected: accounts.selectedID)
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
        #if KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS)))
        cover = nil
        #endif
        queue = MusicQueue()
        saved = []
        savedAlbums = []
        savedGroups = []
        recent = []
        elapsed = 0
        duration = 0
        storageIssue = false
        library = nil
    }

    func renewed(_ account: MusicConnection) {
        if queue.scope == account.scope {
            adoptSuccessor()
            if issue == .reauthenticate { issue = nil }
            if loading || player != nil {
                // A named renewal retires the old reader. Drop any affected
                // lease, including an outstanding probe, and return paused.
                // A verified local recording needs no reader to keep playing.
                #if !os(tvOS) && !KATER_IOS15 && (KATER_TEST || DEBUG)
                if current?.localCopy != nil {
                    if queue.successor?.track.localCopy == nil { discardSuccessor() }
                } else { reset() }
                #else
                reset()
                #endif
            }
        }
        accountsChanged()
    }

    func accountsChanged() {
        let active = Set(accounts.connections.map(\.scope))
        if let scope = pendingQueue?.scope, !active.contains(scope) { pendingQueue = nil }
        if let scope = queue.scope, !active.contains(scope) { stop() }
        recent.removeAll { !active.contains($0.id.scope) }
        savedAlbums.removeAll { !active.contains($0.id.scope) }
        savedGroups.removeAll { !active.contains($0.id.scope) }
        saved.removeAll { !active.contains($0.id.scope) }
        checkpoint()
    }

    func toggleSaved(_ track: MediaCore.MusicTrack) {
        guard accounts.client(for: track.id.scope.id) != nil else { return }
        if saved.contains(where: { $0.id == track.id }) { saved.removeAll { $0.id == track.id } }
        else {
            #if !os(tvOS) && !KATER_IOS15 && (KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS))))
            saved.insert(track.libraryReference, at: 0)
            #else
            saved.insert(track, at: 0)
            #endif
        }
        checkpoint()
    }

    func isSaved(_ collection: MusicCollection) -> Bool {
        savedAlbums.contains { $0.id == collection.id } || savedGroups.contains { $0.id == collection.id }
    }

    func toggleSaved(_ collection: MusicCollection) {
        guard accounts.client(for: collection.id.scope.id) != nil else { return }
        if case .album(let album) = collection {
            if isSaved(collection) { savedAlbums.removeAll { $0.id == album.id } }
            else { savedAlbums.insert(album, at: 0) }
        } else {
            if isSaved(collection) { savedGroups.removeAll { $0.id == collection.id } }
            else { savedGroups.insert(collection, at: 0) }
        }
        checkpoint()
    }

    func start(_ tracks: [MediaCore.MusicTrack], at index: Int, collection: MusicCollection?,
               artist: MusicCollection? = nil, shuffle: Bool = false, prepared: ListeningStream? = nil,
               warmup: MusicWarmup? = nil) {
        guard tracks.indices.contains(index), let client = accounts.client(for: tracks[index].id.scope.id),
              prepared == nil || (!shuffle && prepared?.matches(tracks[index], readerID: client.readerID) == true)
        else { return }
        #if !os(tvOS) && !KATER_IOS15 && (KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS))))
        if let file = tracks[index].localCopy, !accounts.downloads.availableFiles.contains(file) { return }
        #endif
        guard queue.start(tracks, at: index, shuffle: shuffle) else { return }
        #if KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS)))
        cover = nil
        #endif
        for collection in [artist, collection].compactMap({ $0 }) where queue.scope == collection.id.scope {
            recent.removeAll { $0.id == collection.id }
            recent.insert(collection, at: 0)
            recent = Array(recent.prefix(24))
        }
        let opening = !shuffle && prepared == nil ? warmup?.take(tracks[index], reader: client.readerID) : nil
        open(prepared: prepared, opening: opening)
    }

    #if KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS)))
    @ObservationIgnored private weak var artworkSession: MusicDiscovery?
    private var cover: MusicCatalogue.Hit?

    var catalogueArtwork: (MusicDiscovery, MusicCatalogue.Hit)? {
        guard let cover, let artworkSession, artworkSession === accounts.discovery, artworkSession.ready,
              current?.catalogueOnly == true, current?.id.scope == artworkSession.source.scope else { return nil }
        return (artworkSession, cover)
    }

    func useCatalogueArtwork(_ hit: MusicCatalogue.Hit, via model: MusicDiscovery) {
        guard current?.catalogueOnly == true, current?.musicBrainzID == hit.identity else { return }
        artworkSession = model
        cover = hit
    }

    func loadAlbumContext(for song: MediaCore.MusicTrack, hit: MusicCatalogue.Hit, via model: MusicDiscovery) {
        guard let entry = queue.current, entry.track.id == song.id, queue.order.count == 1,
              let client = accounts.client(for: song.id.scope.id), let catalogue = model.client else { return }
        let version = generation
        albumContext?.cancel()
        albumContext = Task { [weak self, weak model] in
            let upcoming: [MediaCore.MusicTrack]
            if let album = song.album {
                guard let tracks = try? await client.tracks(in: album),
                      let index = tracks.firstIndex(where: { $0.id == song.id }),
                      tracks.lastIndex(where: { $0.id == song.id }) == index,
                      tracks[index].musicBrainzID == song.musicBrainzID else { return }
                upcoming = tracks.dropFirst(index + 1).filter { $0.album == album }
            } else if song.catalogueOnly == true, let source = model?.source,
                      let rows = try? await catalogue.continuation(of: hit) {
                upcoming = rows.compactMap { row in
                    CatalogueListening(row.hit, via: source)?.tracks.first
                }
            } else { return }
            guard !Task.isCancelled, !upcoming.isEmpty, let self, generation == version,
                  model?.client === catalogue, accounts.client(for: client.scope.id)?.readerID == client.readerID,
                  queue.current?.id == entry.id else { return }
            queue.continueAlbum(after: entry.id, with: upcoming)
            prepareSuccessor()
            controls.updateMusic(self)
            checkpoint()
        }
    }
    #endif

    func edit(_ change: (inout MusicQueue) -> Void) {
        command = UUID()
        adoptSuccessor()
        albumContext?.cancel()
        change(&queue)
        prepareSuccessor()
        controls.updateMusic(self)
        checkpoint()
    }

    func jump(_ id: UUID) { if queue.select(id) { open() } }
    func previous() {
        adoptSuccessor()
        if let id = queue.current?.id { queue.record(elapsed, for: id) }
        queue.previous()
        open()
    }

    func next() {
        command = UUID()
        adoptSuccessor()
        if let id = queue.current?.id, queue.advance(from: id) { open() }
    }

    func play() {
        command = UUID()
        guard !loading else { return }
        adoptSuccessor()
        guard let player, issue == nil else { open(); return }
        playing = true
        player.play()
        controls.updateMusic(self)
    }

    func pause() {
        command = UUID()
        adoptSuccessor()
        if loading { reset() }
        playing = false
        player?.pause()
        controls.updateMusic(self)
        checkpoint()
    }

    func seek(_ seconds: Double) {
        command = UUID()
        adoptSuccessor()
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
        adoptSuccessor()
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

    private func endItem() {
        command = UUID()
        generation = UUID()
        albumContext?.cancel()
        albumContext = nil
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers.removeAll()
        controls.end()
    }

    private func reset() {
        pendingQueue = nil
        endItem()
        operation?.cancel()
        operation = nil
        tick?.cancel()
        tick = nil
        transition = nil
        player?.pause()
        discardSuccessor()
        player?.removeAllItems()
        #if !os(macOS)
            if player != nil { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        #endif
        player = nil
        active = nil
        playing = false
        loading = false
        issue = nil
    }

    private func open(prepared: ListeningStream? = nil, opening: Task<ListeningStream?, Never>? = nil) {
        guard let entry = queue.current, let client = accounts.client(for: entry.track.id.scope.id),
              let library, !library.selectingProfile else { opening?.cancel(); return }
        let track = entry.track
        reset()
        if video?.choice != nil { video?.stop() }
        library.listening.stop()
        loading = true
        elapsed = queue.elapsed
        duration = Double(track.seconds ?? 0)
        checkpoint()
        let version = generation
        operation = Task { [weak self, accounts] in
            do {
                let stream: ListeningStream
                var candidate = prepared
                if let opening {
                    let result = await withTaskCancellationHandler {
                        await opening.value
                    } onCancel: { opening.cancel() }
                    try Task.checkCancellation()
                    if let result, result.canReuse, result.matches(track, readerID: client.readerID) {
                        candidate = result
                    }
                }
                if let candidate { stream = candidate }
                else { stream = try await accounts.stream(track, using: client) }
                guard let self, generation == version, !Task.isCancelled else { return }
                #if !os(macOS)
                    let audio = AVAudioSession.sharedInstance()
                    try audio.setCategory(.playback, mode: .default)
                    try audio.setActive(true)
                #endif
                let current = Item(entry.id, stream: stream)
                let engine = makePlayer()
                engine.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
                engine.insert(current.item, after: nil)
                player = engine
                transition = engine.observe(\.currentItem) { [weak self] _, _ in
                    Task { @MainActor in self?.adoptSuccessor() }
                }
                observe(current)
                loading = false
                if elapsed > 0 { engine.seek(to: CMTime(seconds: elapsed, preferredTimescale: 600)) { _ in } }
                play()
                monitor(engine)
            } catch {
                guard let self, generation == version else { return }
                if error is CancellationError, accounts.client(for: track.id.scope.id)?.readerID != client.readerID {
                    return
                }
                fail(error as? MusicLibraryError ?? .offline)
            }
        }
    }

    private func observe(_ current: Item) {
        active = current
        let version = generation
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: current.item, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.generation == version else { return }
                self.completed()
            }
        })
        observers.append(center.addObserver(
            forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: current.item, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.generation == version else { return }
                await self.checkStream(fallback: .offline)
            }
        })
        #if !os(macOS)
            observeInterruptions(AVAudioSession.sharedInstance(), version: version)
        #endif
        controls.startMusic(self)
    }

    private func discardSuccessor() {
        preparation?.cancel()
        preparation = nil
        preparing = nil
        if let prepared { player?.remove(prepared.item) }
        prepared = nil
    }

    /// Limit speculation to the last few seconds of one playing song. A
    /// rejected probe is retried visibly only when the listener reaches it.
    private func prepareSuccessor() {
        let next = queue.successor
        if preparing != next?.id { discardSuccessor() }
        // Open just one successor after audible progress. Progressive
        // responses need not supply a duration for preloading to work.
        guard preparation == nil, playing, elapsed > 0, rate > 0,
              let next, let player, let active, player.currentItem === active.item,
              let client = accounts.client(for: next.track.id.scope.id) else { return }
        preparing = next.id
        preparation = Task { [weak self, accounts] in
            guard let stream = try? await accounts.stream(next.track, using: client), !Task.isCancelled,
                  let self, self.player === player, player.currentItem === active.item,
                  queue.successor?.id == next.id else { return }
            let candidate = Item(next.id, stream: stream)
            guard player.canInsert(candidate.item, after: active.item) else { return }
            player.insert(candidate.item, after: active.item)
            prepared = candidate
        }
    }

    /// AVQueuePlayer may have crossed the boundary before the main queue
    /// receives its end notification. Bind commands and edits to the new
    /// occurrence first. A new generation also protects Repeat One.
    private func adoptSuccessor() {
        guard let prepared, player?.currentItem === prepared.item, let active,
              queue.successor?.id == prepared.id,
              queue.advance(from: active.id, completed: true) else { return }
        self.prepared = nil
        discardSuccessor()
        endItem()
        elapsed = 0
        let seconds = prepared.item.duration.seconds
        duration = seconds.isFinite ? seconds : Double(current?.seconds ?? 0)
        observe(prepared)
        checkpoint()
    }

    private func completed() {
        let version = generation
        adoptSuccessor()
        guard generation == version, let active else { return }
        // The end notification can precede AVQueuePlayer's change of item.
        // Leave the handoff to currentItem observation in either order.
        if prepared != nil, player?.currentItem === active.item { return }
        // No prepared item. Resolve normally so a revoked credential, missing
        // track or network outage is attributed to the correct occurrence.
        if queue.advance(from: active.id, completed: true), playing {
            open()
        } else {
            reset()
            elapsed = 0
            duration = Double(current?.seconds ?? 0)
            checkpoint()
        }
    }

    /// Recheck the occurrence after reading the relay actor. A late error
    /// from a discarded lease must never interrupt the current recording.
    private func checkStream(fallback: MusicLibraryError?) async {
        guard let active else { return }
        let failure = await active.stream.failure
        guard self.active?.item === active.item else { return }
        switch failure {
        case .rejected: fail(.reauthenticate)
        case .missing: fail(.missing)
        case .offline: fail(.offline)
        default: if let fallback { fail(fallback) }
        }
    }

    private func fail(_ error: MusicLibraryError) {
        reset()
        issue = error
        checkpoint()
    }

    private func monitor(_ engine: AVQueuePlayer) {
        tick = Task { [weak self] in
            var lastSave = Date.now
            var lastRate: Float = -1
            var lastHeard: UUID?
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self, self.player === engine, !Task.isCancelled else { return }
                adoptSuccessor()
                guard let item = active?.item else { return }
                let failed = item.status == .failed || engine.status == .failed
                if failed || engine.currentItem == nil || engine.timeControlStatus == .waitingToPlayAtSpecifiedRate {
                    await checkStream(fallback: failed ? .incompatible : nil)
                    guard self.player === engine, engine.currentItem === item else { continue }
                }
                if item.status == .readyToPlay {
                    let time = engine.currentTime().seconds
                    if time.isFinite && time >= 0 { elapsed = time }
                    if time > 0, rate > 0, let active, lastHeard != active.id {
                        queue.markHeard(active.id)
                        lastHeard = active.id
                    }
                    if item.duration.seconds.isFinite { duration = item.duration.seconds }
                    prepareSuccessor()
                }
                if Date.now.timeIntervalSince(lastSave) >= 15 || rate != lastRate {
                    controls.updateMusic(self)
                    lastRate = rate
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
