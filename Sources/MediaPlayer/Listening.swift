// SPDX-License-Identifier: MPL-2.0
import AVFoundation
import MediaCore
import SwiftUI

#if os(macOS)
    typealias BookImage = NSImage
#else
    typealias BookImage = UIImage
#endif

/// Owned by one household profile. No player or server work before opt-in.
#if !KATER_IOS15
@Observable
#endif
@MainActor
final class Listening {
    #if !KATER_IOS15
        @ObservationIgnored weak var music: MusicPlayback?
    #endif
    #if KATER_IOS15
    @Published
    #endif
    private(set) var connection: Vault.ListeningState?
    #if KATER_IOS15
    @Published
    #endif
    private(set) var enabled = false
    #if KATER_IOS15
    @Published
    #endif
    private(set) var books: [Audiobook] = [] {
        didSet {
            shelf = AudiobookShelf(books: books)
            #if KATER_IOS15
                // A playback tick republishes Listening even when no book changed.
                compactResume = Array(books.filter { ($0.progress?.resume ?? 0) > 0 }
                    .sorted { ($0.progress?.updated ?? .distantPast) > ($1.progress?.updated ?? .distantPast) }
                    .prefix(3))
            #endif
        }
    }
    #if KATER_IOS15
    @Published
    #endif
    private(set) var shelf = AudiobookShelf(books: [])
    #if KATER_IOS15
    @Published
    #endif
    private(set) var refreshing = false
    #if KATER_IOS15
        private(set) var compactResume = [Audiobook]()
    #endif
    #if KATER_IOS15
    @Published
    #endif
    private(set) var catalogueIssue: PlaybackIssue?
    #if KATER_IOS15
    @Published
    #endif
    private(set) var saveIssue = false
    #if KATER_IOS15
    @Published
    #endif
    private(set) var downloads: [String: BookDownload] = [:]
    #if KATER_IOS15
    @Published
    #endif
    private(set) var downloadedBytes: [String: Int64] = [:]
    #if KATER_IOS15
    @Published
    #endif
    private(set) var downloadIssues: [String: String] = [:]
    #if KATER_IOS15
    @Published
    #endif
    private(set) var transfers: [String: Task<Void, Never>] = [:]
    private var localPlayback = false
    private var remotePositions: [String: ListeningPosition] = [:]
    private var syncing = Set<String>()
    private var pausedDownload = false
    private var checkpoints: [String: ListeningCheckpoint] = [:]
    private var provider: (any AudiobookProvider)? { connection?.client }
    private var vault: Vault?
    private var defaults: UserDefaults?
    private var refreshed: Date?
    private var retrySync: Task<Void, Never>?
    private var retryDelay = 5
    private var revision = UUID() {
        didSet {
            retrySync?.cancel()
            retrySync = nil
            retryDelay = 5
            syncing.removeAll()
        }
    }
    private var writes: Task<Void, Never>?
    private var journal: Task<Void, Never>?

    func restore(vault: Vault, defaults: UserDefaults) async {
        self.vault = vault
        self.defaults = defaults
        guard defaults.bool(forKey: "browse.listening.connected") else { return }
        do {
            let visible = defaults.bool(forKey: "browse.listening.visible")
            connection = try await vault.listeningState(includeBooks: visible)
            enabled = visible && connection != nil
            checkpoints = connection?.checkpoints ?? [:]
            await restoreDownloads()
            apply(connection?.books ?? [], cached: true)
            if !books.isEmpty, let updated = connection?.booksUpdated, updated <= .now { refreshed = updated }
            resumePendingSync()
        } catch { catalogueIssue = .keychain }
    }

    func suspend() async {
        revision = UUID()
        stop()
        await stopTransfers()
        await journal?.value
    }

    func connect(_ client: Audiobookshelf, catalogue: [Audiobook]) async throws {
        guard let vault, let defaults else { throw PlaybackIssue.keychain }
        let previous = connection
        let saved = if let previous { try await vault.bookDownloads(previous.connection) } else { [String: BookDownload]() }
        let checked = try await client.identifyDownloads(in: catalogue, saved: saved, checkpoints: checkpoints)
        try Task.checkCancellation()
        stop()
        await stopTransfers()
        await writes?.value
        _ = try await client.save(in: vault, books: checked, replacing: previous?.connection)
        revision = UUID()
        defaults.set(true, forKey: "browse.listening.connected")
        defaults.set(true, forKey: "browse.listening.visible")
        try await reload()
        refreshed = .now
        if let previous { Task { await previous.client.logout() } }
    }

    private func reload() async throws {
        connection = try await vault?.listeningState(includeBooks: true)
        guard let connection else { throw PlaybackIssue.keychain }
        checkpoints = connection.checkpoints
        enabled = true
        catalogueIssue = nil
        await restoreDownloads()
        apply(connection.books, cached: true)
        resumePendingSync()
    }

    func setVisible(_ active: Bool) async throws {
        guard connection != nil else { return }
        revision = UUID()
        refreshed = nil
        if active {
            await writes?.value
            try await reload()
        } else {
            stop()
            enabled = false
            await stopTransfers()
            books = []
            catalogueIssue = nil
        }
        defaults?.set(active, forKey: "browse.listening.visible")
    }

    func remove() async throws {
        guard let connection, let vault else { return }
        revision = UUID()
        stop()
        await writes?.value
        await stopTransfers()
        try await vault.disconnectListening(connection.connection)
        Task { await connection.client.logout() }
        self.connection = nil
        enabled = false
        books = []
        checkpoints = [:]
        catalogueIssue = nil
        saveIssue = false
        defaults?.removeObject(forKey: "browse.listening.connected")
        defaults?.removeObject(forKey: "browse.listening.visible")
    }

    func listed(_ book: Audiobook) -> Bool {
        books.contains { $0.recording.matches(book.recording) }
    }

    func copy(for book: Audiobook) -> BookDownload? {
        guard let copy = downloads[book.id], copy.matches(book) else { return nil }
        return copy
    }

    /// Keep a download reachable under its original metadata while the item
    /// remains authorised. A missing source or item still cannot play.
    func savedBook(_ copy: BookDownload) -> Audiobook {
        if let matching = books.first(where: { copy.matches($0) }) { return matching }
        var saved = copy.savedBook
        if let local = checkpoint(for: saved) { saved.progress = local.position }
        return saved
    }

    // Keep the original provider key for the common case and old vaults. Only
    // collisions use a second slot. Provider IDs cannot contain a colon.
    private func checkpointKey(for book: Audiobook) -> String? {
        guard let first = checkpoints[book.id] else { return nil }
        if first.recording?.matches(book.recording) != false { return book.id }
        return checkpoints.first {
            $0.key.hasPrefix(book.id + ":") && $0.value.recording?.matches(book.recording) == true
        }?.key
    }

    private func checkpoint(for book: Audiobook) -> ListeningCheckpoint? {
        checkpointKey(for: book).flatMap { checkpoints[$0] }
    }

    private func apply(_ catalogue: [Audiobook], cached: Bool = false) {
        // A pre-upgrade checkpoint belongs to its downloaded files, even when
        // the first new catalogue already describes another edition.
        for (id, copy) in downloads {
            if let point = checkpoints[id], point.recording == nil, point.fromDownload == true,
               abs(point.duration - copy.book.duration) < 2 {
                checkpoints[id]?.recording = copy.savedBook.recording
            }
        }
        remotePositions = [:]
        for book in catalogue {
            remotePositions[book.id] = book.progress
            // The catalogue can predate our last successful offline sync. Keep a
            // more recent server edit so that reopening still offers both choices.
            if cached, let checkpoint = checkpoint(for: book), checkpoint.fromDownload == true,
                let confirmed = checkpoint.baseline,
                (book.progress?.updated ?? .distantPast) <= confirmed.updated {
                remotePositions[book.id] = confirmed
            }
        }
        books = catalogue.map { original in
            var book = original
            if let local = checkpoint(for: book),
               abs(local.duration - book.duration) < 2,
               local.choice(remote: book.progress, duration: book.duration) != .server ||
               current?.recording.matches(book.recording) == true ||
               (cached && local.position.updated > (book.progress?.updated ?? .distantPast)) {
                book.progress = local.position
            }
            return book
        }
    }

    func refresh(force: Bool = false) async {
        guard enabled, !refreshing, let connection, let provider, let vault,
            force || refreshed.map({ $0.timeIntervalSinceNow < -120 }) != false else { return }
        let request = revision
        refreshing = true
        defer { refreshing = false }
        do {
            let catalogue = try await provider.catalogue()
            guard request == revision else { return }
            let updated = try await connection.client.identifyDownloads(in: catalogue, saved: downloads, checkpoints: checkpoints)
            try Task.checkCancellation()
            guard request == revision else { return }
            try await vault.saveBooks(updated, connection: connection.connection)
            guard request == revision else { return }
            apply(updated)
            await syncLocalPositions()
            guard request == revision else { return }
            refreshed = .now
            catalogueIssue = nil
        } catch {
            if !Task.isCancelled, request == revision { catalogueIssue = error as? PlaybackIssue ?? .offline }
        }
    }

    func cover(_ book: Audiobook) async -> BookImage? {
        let request = revision
        guard enabled, catalogueIssue != .rejected else { return nil }
        if let copy = copy(for: book), let client = connection?.client,
            let image = try? await client.downloadedCover(copy) {
            return request == revision && catalogueIssue != .rejected ? BookImage(data: image) : nil
        }
        guard request == revision, book.hasCover, listed(book), let bytes = try? await provider?.cover(book),
            request == revision, catalogueIssue != .rejected, !Task.isCancelled else { return nil }
        return BookImage(data: bytes)
    }

    func chapters(for book: Audiobook) async throws -> [ListeningSession.Chapter] {
        guard enabled, let client = connection?.client else { throw PlaybackIssue.offline }
        if let copy = copy(for: book), copy.finished { return copy.chapters }
        guard listed(book) else { throw PlaybackIssue.missing }
        return try await client.chapters(for: book)
    }

    static let advanceKey = "playback.listening.advance"

    var nextEpisode: Audiobook? {
        guard let current, let session, position >= session.duration, let id = current.series?.id else { return nil }
        let next = shelf.series.first { $0.id == id }?.after(current)
        if catalogueIssue != nil, let next, copy(for: next)?.finished != true { return nil }
        return next
    }

    #if KATER_IOS15
    @Published
    #endif
    private(set) var current: Audiobook?
    #if KATER_IOS15
    @Published
    #endif
    var expanded = false
    #if KATER_IOS15
    @Published
    #endif
    private(set) var session: ListeningSession?
    #if KATER_IOS15
    @Published
    #endif
    private(set) var conflict: ListeningCheckpoint?
    #if KATER_IOS15
    @Published
    #endif
    private(set) var position = 0.0
    #if KATER_IOS15
    @Published
    #endif
    private(set) var playing = false
    #if KATER_IOS15
    @Published
    #endif
    private(set) var loading = false
    #if KATER_IOS15
    @Published
    #endif
    private(set) var issue: PlaybackIssue?
    #if KATER_IOS15
    @Published
    #endif
    private(set) var speed: Float = 1
    #if KATER_IOS15
    @Published
    #endif
    private(set) var timerEnd: Date?
    #if KATER_IOS15
    @Published
    #endif
    private(set) var chapterEnd: Double?
    var chapter: ListeningSession.Chapter? { session?.chapter(at: position) }
    var duration: Double { session?.duration ?? current?.duration ?? 0 }

    private var baseline: ListeningPosition?
    private var queue: ListeningQueue?
    private var chapterRead: Task<Void, Never>?
    private var requestedChapter: ListeningSession.Chapter?
    private var listened = 0.0
    private var started = false
    private(set) var generation = UUID()
    private var operation: Task<Void, Never>?
    private var ticker: Task<Void, Never>?
    private var sleep: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []
    private let controls = SystemPlayback()
    private var player: AVQueuePlayer? { queue?.player }
    var effectiveRate: Float {
        guard playing, !loading, player?.timeControlStatus == .playing else { return 0 }
        return player?.rate ?? 0
    }

    func retry() {
        guard let current, issue != nil else { return }
        start(current, at: requestedChapter)
    }

    // A verified file list keeps a reused provider ID from moving the saved
    // edition. Bound the wait so a stalled connection still permits local play.
    private func downloadProgress(_ copy: BookDownload, client: Audiobookshelf) async -> ListeningPosition? {
        let book = copy.savedBook
        let request = generation
        let previous = checkpoint(for: book)
        do {
            let progress = try await withThrowingTaskGroup(of: ListeningPosition?.self) { group in
                group.addTask {
                    let latest = try await client.downloadInfo(book)
                    guard copy.matches(latest.savedBook) else { throw DownloadError.changed }
                    try Task.checkCancellation()
                    return try await client.remotePosition(book.id)
                }
                group.addTask {
                    try await Task.sleep(for: .seconds(2))
                    throw PlaybackIssue.offline
                }
                defer { group.cancelAll() }
                return try await group.next() ?? nil
            }
            guard request == generation, !Task.isCancelled, listed(book) else { return nil }
            // A concurrent upload can finish between the server read and
            // this continuation. Keep its confirmation over an older reply.
            if let local = checkpoint(for: book), previous != local, !local.pending {
                return local.baseline ?? local.position
            }
            remotePositions[book.id] = progress
            return progress
        } catch DownloadError.changed {
            return checkpoint(for: book) == nil ? book.progress : nil
        } catch {
            return listed(book) ? remotePositions[book.id] : nil
        }
    }

    func start(_ book: Audiobook, at chapter: ListeningSession.Chapter? = nil) {
        guard enabled, catalogueIssue != .rejected, books.contains(where: { $0.id == book.id }),
            let provider else { return }
        let copy = copy(for: book)
        guard listed(book) || copy?.finished == true else { return }
        if current?.recording.matches(book.recording) == true, issue == nil {
            expanded = true
            if let chapter {
                requestedChapter = chapter
                guard let session else { return } // The pending open will pick up the selection.
                guard chapter.start < session.duration else { return }
                if conflict != nil {
                    begin(at: chapter.start)
                } else {
                    seek(chapter.start)
                    if !playing { play() }
                }
            } else if !playing, conflict == nil {
                play()
            }
            return
        }
        #if !KATER_IOS15
            music?.relinquish()
        #endif
        stop()
        current = copy?.finished == true ? copy?.savedBook : book
        current?.progress = book.progress
        requestedChapter = chapter
        expanded = true
        loading = true
        let request = generation
        let offline = copy?.finished == true && catalogueIssue != .rejected
        operation = Task {
            if offline { await journal?.value } else { await writes?.value }
            guard request == generation else { return }
            do {
                let opened: ListeningSession
                let separate = offline && !listed(book)
                if offline, let copy, let client = connection?.client {
                    do {
                        // The live progress belongs to the replacement. Prefer
                        // our checkpoint, then the position saved with the files.
                        let progress = separate
                            ? (checkpoint(for: book) == nil ? copy.book.progress : nil)
                            : await downloadProgress(copy, client: client)
                        guard request == generation else { return }
                        opened = try await client.downloadedSession(copy, progress: progress)
                    } catch {
                        await restoreDownloads()
                        throw PlaybackIssue.missing
                    }
                } else {
                    opened = try await provider.open(book)
                }
                guard request == generation else {
                    if !offline { Task { try? await provider.report(opened, position: nil, listened: 0, close: true) } }
                    return
                }
                localPlayback = offline
                session = opened
                let local = checkpoint(for: book)
                if separate, let local { baseline = local.baseline }
                else { baseline = opened.progress }
                // A chapter tap explicitly chooses a position. Ordinary resume still
                // reconciles progress from this device and the server below.
                if let requestedChapter, requestedChapter.start < opened.duration {
                    begin(at: requestedChapter.start)
                    return
                }
                resume(local, remote: opened.progress)
            } catch {
                if request == generation { fail(error) }
            }
        }
    }

    private func resume(_ local: ListeningCheckpoint?, remote: ListeningPosition?) {
        switch local?.choice(remote: remote, duration: duration) ?? .server {
        case .local: begin(at: local?.position.resume)
        case .server: begin(at: remote?.resume)
        case .ask:
            if let remote { session = session?.withProgress(remote) }
            started = false
            loading = false
            conflict = local
        }
    }

    func begin(at seconds: Double?) {
        guard let session else { return }
        conflict = nil
        let value = seconds ?? 0
        if queue != nil {
            playing = true
            seek(value < session.duration ? value : 0)
            return
        }
        #if !os(macOS)
            let audio = AVAudioSession.sharedInstance()
            do {
                try audio.setCategory(.playback, mode: .spokenAudio)
                try audio.setActive(true)
            } catch { fail(error); return }
            observe(audio)
        #endif
        queue = ListeningQueue(session: session)
        if #available(iOS 16, *) { player?.defaultRate = speed }
        controls.startListening(self)
        playing = true
        seek(value < session.duration ? value : 0)
    }

    #if !os(macOS)
        private func observe(_ audio: AVAudioSession) {
            let center = NotificationCenter.default
            observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: audio, queue: .main) {
                [weak self] note in
                if note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue {
                    Task { @MainActor in self?.pause() }
                }
            })
            observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: audio, queue: .main) {
                [weak self] note in
                if note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                    Task { @MainActor in self?.pause() }
                }
            })
        }
    #endif

    func seek(_ seconds: Double) {
        guard let session, let queue, issue == nil, seconds.isFinite else { return }
        pausedDownload = false
        let target = min(max(seconds, 0), session.duration)
        if let chapterEnd, session.chapter(at: target)?.end != chapterEnd { cancelTimer() }
        position = target
        if target == session.duration {
            operation?.cancel()
            ticker?.cancel()
            loading = false
            pause()
            return
        }
        operation?.cancel()
        ticker?.cancel()
        queue.player.pause()
        loading = true
        controls.updateListening(self)
        operation = Task {
            do {
                try await queue.seek(to: target, stoppingAt: chapterEnd)
                try Task.checkCancellation()
                requestedChapter = nil
                loading = false
                started = true
                if playing { queue.player.playImmediately(atRate: speed) }
                controls.updateListening(self)
                tick(queue)
                if session.chapters.isEmpty, chapterRead == nil, let asset = queue.player.currentItem?.asset as? AVURLAsset {
                    chapterRead = Task {
                        let updated = await session.readingChapters(from: asset.url)
                        guard !Task.isCancelled, self.queue === queue, !updated.chapters.isEmpty else { return }
                        self.session = updated
                        controls.updateListening(self)
                    }
                }
            } catch {
                if !Task.isCancelled { fail(error) }
            }
        }
    }

    private func tick(_ queue: ListeningQueue) {
        ticker = Task {
            var stalled = 0
            var lastChapter = chapter?.id
            var lastPosition = position
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
                guard playing else { continue }
                let sample: ListeningQueue.Sample
                do { sample = try queue.sample() }
                catch { fail(error); return }
                let next: Double
                switch sample {
                case .playing(let time): next = time
                case .boundary(let end): next = end
                case .finished: next = duration
                case .retry(let offset): seek(offset); return
                }
                let delta = next - position
                listened += min(1, max(0, delta / Double(speed)))
                position = next
                switch sample {
                case .boundary, .finished:
                    ticker = nil
                    queue.player.pause()
                    // A sleep boundary always wins, even at the end of the last chapter.
                    if case .finished = sample, timerEnd == nil, chapterEnd == nil,
                       defaults?.bool(forKey: Self.advanceKey) == true, let nextEpisode {
                        let presented = expanded
                        start(nextEpisode)
                        expanded = presented
                        return
                    }
                    cancelTimer()
                    pause()
                    return
                default: break
                }
                stalled = delta < 0.001 ? stalled + 1 : 0
                if stalled > 100 { fail(PlaybackIssue.offline); return }
                if controls.listeningRate != effectiveRate || lastChapter != chapter?.id || abs(position - lastPosition) >= 10 {
                    controls.updateListening(self)
                    lastChapter = chapter?.id
                    lastPosition = position
                }
                if listened >= 10 { checkpoint() }
            }
        }
    }

    func play() {
        guard let player, issue == nil, conflict == nil else { return }
        #if !os(macOS)
            do { try AVAudioSession.sharedInstance().setActive(true) }
            catch { fail(error); return }
        #endif
        // An explicit seek or chapter selection wins. An unchanged paused
        // download may have been played on another client in the meantime.
        if pausedDownload, loading { return }
        if pausedDownload, let current,
           listed(current), let copy = copy(for: current), let client = connection?.client {
            loading = true
            ticker?.cancel()
            operation = Task {
                let progress = await downloadProgress(copy, client: client)
                guard !Task.isCancelled else { return }
                loading = false
                guard let progress, let local = checkpoint(for: current) else {
                    begin(at: position)
                    return
                }
                baseline = progress
                resume(local, remote: progress)
            }
            return
        }
        pausedDownload = false
        playing = true
        guard !loading else { return }
        if position >= duration { seek(0) }
        else if ticker?.isCancelled != false || player.currentItem?.status != .readyToPlay { seek(position) }
        else { player.playImmediately(atRate: speed) }
        controls.updateListening(self)
    }

    func pause() {
        if pausedDownload, loading {
            operation?.cancel()
            loading = false
        }
        playing = false
        player?.pause()
        checkpoint()
        if started, localPlayback, !loading { pausedDownload = true }
        controls.updateListening(self)
    }

    /// Both the lock screen and Control Center seek on the whole-book timeline.
    func perform(_ action: SystemPlayback.Action, seconds: Double? = nil) {
        guard session != nil, conflict == nil, issue == nil else { return }
        switch action {
        case .play: play()
        case .pause: pause()
        case .toggle: toggle()
        case .stop: stop()
        case .skip: seek(position + 30)
        case .back: seek(position - 15)
        case .scrub: if let seconds { seek(seconds) }
        case .next, .previous: break
        }
    }

    func toggle() { playing ? pause() : play() }

    func changeSpeed(_ value: Float) {
        speed = value
        if #available(iOS 16, *) { player?.defaultRate = value }
        if playing, !loading { player?.rate = speed }
        controls.updateListening(self)
    }

    func cancelTimer() {
        sleep?.cancel()
        sleep = nil
        timerEnd = nil
        chapterEnd = nil
        queue?.stopAt(chapterEnd)
    }

    func sleepAtChapterEnd() {
        cancelTimer()
        chapterEnd = chapter?.end
        queue?.stopAt(chapterEnd)
    }

    func sleepAfter(_ minutes: Int) {
        cancelTimer()
        timerEnd = .now.addingTimeInterval(Double(minutes * 60))
        sleep = Task {
            do { try await Task.sleep(for: .seconds(minutes * 60)) } catch { return }
            timerEnd = nil
            pause()
        }
    }

    func checkpoint(close: Bool = false) {
        guard let session, let current, let provider, let id = connection?.connection, let vault else { return }
        guard started else {
            if close && !localPlayback { Task { try? await provider.report(session, position: nil, listened: 0, close: true) } }
            return
        }
        // Preserve the original pause checkpoint through Stop and backgrounding.
        if pausedDownload { return }
        let saved = ListeningPosition(seconds: position, finished: position >= session.duration)
        let seconds = listened
        listened = 0
        let key = checkpointKey(for: current) ??
            (checkpoints[current.id] == nil ? current.id : current.id + ":" + UUID().uuidString)
        checkpoints[key] = ListeningCheckpoint(position: saved, baseline: baseline, duration: session.duration, pending: true)
        checkpoints[key]?.fromDownload = localPlayback
        checkpoints[key]?.recording = current.recording
        if let index = books.firstIndex(where: { $0.recording.matches(current.recording) }) { books[index].progress = saved }
        // A slow server must never hold up a later local pause or profile switch.
        let priorSave = journal
        let local = Task {
            await priorSave?.value
            do { try await vault.saveCheckpoints(checkpoints, connection: id) }
            catch { saveIssue = true }
        }
        journal = local
        if localPlayback {
            let request = revision
            Task {
                await local.value
                if request == revision, connection?.connection == id { await syncLocalPositions() }
            }
            return
        }
        let previous = writes
        writes = Task {
            await previous?.value
            await local.value
            do {
                try await provider.report(session, position: saved.seconds, listened: seconds, close: close)
                guard connection?.connection == id else { return }
                if listed(current) { remotePositions[current.id] = saved }
                if self.session?.id == session.id { self.baseline = saved }
                if checkpoints[key]?.position == saved { checkpoints[key]?.pending = false }
                checkpoints[key]?.baseline = saved
                try await vault.saveCheckpoints(checkpoints, connection: id)
                saveIssue = false
            } catch { saveIssue = true }
        }
    }

    private func fail(_ error: Error) {
        pause()
        loading = false
        issue = error as? PlaybackIssue ?? .offline
        controls.end()
    }

    func stop() {
        guard current != nil else { return }
        generation = UUID()
        operation?.cancel()
        ticker?.cancel()
        ticker = nil
        chapterRead?.cancel()
        chapterRead = nil
        player?.pause()
        cancelTimer()
        checkpoint(close: true)
        for token in observers { NotificationCenter.default.removeObserver(token) }
        observers.removeAll()
        controls.end()
        if let queue {
            queue.stop()
            self.queue = nil
            #if !os(macOS)
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            #endif
        }
        current = nil
        localPlayback = false
        pausedDownload = false
        requestedChapter = nil
        session = nil
        issue = nil
        conflict = nil
        baseline = nil
        expanded = false
        playing = false
        loading = false
        started = false
        position = 0
        listened = 0
    }
}

extension Listening {
    func downloadInfo(_ book: Audiobook) async throws -> BookDownload {
        guard enabled, let connection, listed(book), downloads[book.id] == nil
        else { throw PlaybackIssue.missing }
        let plan = try await connection.client.downloadInfo(book)
        guard self.connection?.connection == connection.connection, downloads[book.id] == nil,
              let index = books.firstIndex(where: { $0.recording.matches(book.recording) }) else { throw DownloadError.changed }
        if book.needsFileCheck {
            // A previous expanded request failed. The retry now has the file list.
            books[index] = plan.savedBook
        } else if !plan.matches(book) { throw DownloadError.changed }
        return plan
    }

    var availableBooks: [Audiobook] {
        guard enabled, catalogueIssue != .rejected else { return [] }
        return books.compactMap { book in
            guard let copy = downloads[book.id], copy.finished else { return nil }
            return copy.matches(book) ? book : savedBook(copy)
        }
    }

    func checkDownloads() async {
        guard enabled, let connection, let vault else { return }
        let request = revision
        let completed = downloads.filter { $0.value.finished }
        guard !completed.isEmpty else { return }
        do {
            let checked = try await vault.bookDownloads(connection.connection)
            guard request == revision else { return }
            for (key, original) in completed where downloads[key]?.id == original.id && transfers[key] == nil {
                if checked[key]?.id == original.id, let copy = checked[key], !copy.finished {
                    downloads[key] = copy
                    let bytes = try? await connection.client.receivedBytes(copy)
                    guard request == revision else { return }
                    if downloads[key]?.id == copy.id && transfers[key] == nil { downloadedBytes[key] = bytes }
                } else if checked[key] == nil {
                    downloads[key] = nil
                }
            }
        } catch { saveIssue = true }
    }

    private func restoreDownloads() async {
        guard enabled, let connection, let vault else { return }
        let request = revision
        do {
            let saved = try await vault.bookDownloads(connection.connection)
            guard request == revision else { return }
            downloads = saved
            for (key, copy) in saved where !copy.finished {
                let bytes = try? await connection.client.receivedBytes(copy)
                guard request == revision else { return }
                if transfers[key] == nil { downloadedBytes[key] = bytes }
            }
        } catch { saveIssue = true }
    }

    private func stopTransfers() async {
        let jobs = Array(transfers.values)
        for task in jobs { task.cancel() }
        for task in jobs { await task.value }
        downloads.removeAll()
        downloadedBytes.removeAll()
        downloadIssues.removeAll()
    }

    private func reportTransfer(_ copy: BookDownload, bytes: Int64, connection id: UUID) {
        guard connection?.connection == id, enabled else { return }
        downloads[copy.book.id] = copy
        downloadedBytes[copy.book.id] = bytes
    }

    func download(_ info: BookDownload) {
        let key = info.book.id
        guard enabled, let connection, transfers[key] == nil, catalogueIssue != .rejected,
            books.contains(where: { info.matches($0) }), downloads[key]?.finished != true,
            downloads[key]?.id == nil || downloads[key]?.id == info.id else { return }
        let copy = downloads[key] ?? info
        let client = connection.client, id = connection.connection
        downloadIssues[key] = nil
        transfers[key] = Task {
            defer { transfers[key] = nil }
            do {
                let completed = try await client.download(copy) { [weak self] value, bytes in
                    await self?.reportTransfer(value, bytes: bytes, connection: id)
                }
                reportTransfer(completed, bytes: completed.bytes, connection: id)
            } catch {
                if !Task.isCancelled {
                    downloadIssues[key] = (error as? DownloadError)?.localizedDescription
                        ?? (error as? PlaybackIssue)?.localizedDescription ?? "Download interrupted. Try again."
                }
                if let partial = downloads[key] {
                    downloadedBytes[key] = try? await client.receivedBytes(partial)
                }
            }
        }
    }

    func pauseDownload(_ key: String) { transfers[key]?.cancel() }

    func removeDownload(_ copy: BookDownload) async {
        let key = copy.book.id
        guard let connection, let vault, downloads[key]?.id == copy.id,
              current?.recording.matches(copy.savedBook.recording) != true else { return }
        pauseDownload(key)
        await transfers[key]?.value
        guard downloads[key]?.id == copy.id, self.connection?.connection == connection.connection,
              current?.recording.matches(copy.savedBook.recording) != true else { return }
        do {
            try await vault.removeBookDownload(copy, connection: connection.connection)
            guard downloads[key]?.id == copy.id else { return }
            downloads[key] = nil
            downloadedBytes[key] = nil
            downloadIssues[key] = nil
        } catch { downloadIssues[key] = "Could not remove the download. Try again." }
    }

    private var hasPendingDownloads: Bool {
        checkpoints.values.contains { $0.pending && $0.fromDownload == true }
    }

    private func resumePendingSync() {
        guard enabled, hasPendingDownloads else { return }
        let request = revision
        Task { if revision == request { await syncLocalPositions() } }
    }

    private func retryPendingSync() {
        guard retrySync == nil else { return }
        let delay = retryDelay
        retryDelay = min(delay * 2, 120)
        retrySync = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            guard !Task.isCancelled, let self else { return }
            retrySync = nil
            await syncLocalPositions()
        }
    }

    // Only one upload per recording. A pause, seek or stop can replace the
    // checkpoint during any await, including the final acknowledgement.
    private func syncLocalPositions() async {
        guard enabled, let connection, let vault else { return }
        let request = revision
        for slot in checkpoints.keys {
            guard request == revision else { return }
            guard let first = checkpoints[slot], first.pending, first.fromDownload == true else { continue }
            let key = first.recording?.id ?? slot
            guard syncing.insert(key).inserted else { continue }
            defer { if request == revision { syncing.remove(key) } }
            while request == revision, let pending = checkpoints[slot],
                  let target = pending.downloadTarget(for: key, in: books) {
                do {
                    try await syncPosition(pending, slot: slot, target: target, connection: connection,
                                           vault: vault, request: request)
                } catch {
                    if request == revision, let issue = error as? PlaybackIssue, issue == .offline || issue == .busy {
                        retryPendingSync()
                    }
                }
                if checkpoints[slot] == pending { break }
            }
        }
        if request == revision, !hasPendingDownloads {
            retrySync?.cancel()
            retrySync = nil
            retryDelay = 5
        }
    }

    private func syncPosition(_ pending: ListeningCheckpoint, slot: String, target: Audiobook,
                              connection: Vault.ListeningState, vault: Vault, request: UUID) async throws {
        let key = target.id
        // The server may have changed since this cached catalogue was saved.
        if let recording = pending.recording {
            let latest = try await connection.client.downloadInfo(target)
            guard recording.matches(latest.savedBook.recording),
                  revision == request, checkpoints[slot] == pending else { return }
        }
        let remote = try await connection.client.remotePosition(key)
        guard revision == request, checkpoints[slot] == pending,
              let book = pending.downloadTarget(for: key, in: books) else { return }
        let choice = pending.choice(remote: remote, duration: book.duration)
        switch choice {
        case .ask:
            remotePositions[key] = remote
            return
        case .server:
            // The provider already has the same position. Keep its timestamp.
            break
        case .local:
            try await connection.client.syncDownloaded(key, checkpoint: pending)
            guard revision == request else { return }
        }
        let acknowledged = choice == .server
            ? remote ?? pending.position : pending.position
        guard checkpoints[slot]?.acknowledgeDownload(pending, at: acknowledged, for: key, in: books) == true
        else { return }
        remotePositions[key] = acknowledged
        if localPlayback, current?.recording.matches(book.recording) == true, session?.duration == pending.duration {
            baseline = acknowledged
        }
        try await vault.saveCheckpoints(checkpoints, connection: connection.connection)
    }
}

#if DEBUG && targetEnvironment(simulator) && !KATER_IOS15
    extension Listening {
        func installMixedPreview(dated: Bool, empty: Bool, illustrated: Bool) async throws {
            if empty { enabled = true; books = []; return }
            let data = Data(#"{"id":"ferry","title":"The Glass Ferry","author":"Elin West","duration":12000,"hasCover":false}"#.utf8)
            var book = try JSONDecoder().decode(Audiobook.self, from: data)
            book.progress = ListeningPosition(seconds: 3210, finished: false)
            if dated {
                let items = ["The Glass Ferry", "A Second Crossing", "Night Windows", "Harbour Lights", "Nightfall"]
                var recent = try items.enumerated().map { index, title -> Audiobook in
                    let item: [String: Any] = [
                        "id": index == 0 ? book.id : "book-\(index)", "title": title,
                        "author": index == 0 ? "Elin West" : "Kai Lee", "hasCover": illustrated, "duration": 12000,
                        "addedAt": 780_000_000 - index * 1000,
                    ]
                    return try JSONDecoder().decode(Audiobook.self, from: JSONSerialization.data(withJSONObject: item))
                }
                if !ProcessInfo.processInfo.arguments.contains("--fresh-home") { recent[0].progress = book.progress }
                books = recent
                if illustrated {
                    let preview = Vault(service: "test.kater.ui.mixed-books")
                    let client = try await Audiobookshelf.login(address: "http://127.0.0.1:18957/books",
                                                               username: "demo", password: "demo")
                    let previous = try await preview.listeningState(includeBooks: false)
                    _ = try await client.save(in: preview, books: recent, replacing: previous?.connection)
                    connection = try await preview.listeningState(includeBooks: false)
                }
            } else {
                books = [book]
            }
            enabled = true
        }
    }
#endif
