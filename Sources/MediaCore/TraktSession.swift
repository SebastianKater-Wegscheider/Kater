import Foundation
#if KATER_IOS15
import Combine
#else
import Observation
#endif

struct TraktRecord: Codable, Sendable {
    var account: TraktAccount
    var playback = false
    var localFiles = false
    var queue = [TraktTransfer]()
    var finished = [UUID]()
    var retryAfter: Date?

    @discardableResult
    mutating func removeTMDBMatches(all: Bool = false, at now: Date = .now) -> Bool {
        let count = queue.count
        queue.removeAll { $0.title.discardMatch(all: all, at: now) }
        return count != queue.count
    }

    func retryDelay(at now: Date) -> Int? {
        guard let retryAfter, retryAfter > now else { return nil }
        // A server-provided Retry-After can round past Int.max in a Date.
        return Int(exactly: ceil(retryAfter.timeIntervalSince(now))) ?? Int.max
    }
}

/// A session lives in exactly one household profile. Remote reads are display
/// only. Neither this session nor its delivery queue has access to a server
/// journal, account, resume position, or the library's watched flags.
#if !KATER_IOS15
@Observable
#endif
@MainActor
public final class TraktSession {
    private let vault: Vault
    private let client: TraktClient
    #if KATER_IOS15
    @Published
    #endif
    private var record: TraktRecord?
    private var generation = UUID()
    private var stopped = false
    #if KATER_IOS15
    @Published
    #endif
    private var worker: Task<Void, Never>?
    private var writes: Task<Void, Error>?
    private var resolved = [TraktTitle: Int]()
    // Playback and a rating sheet can outlive a manual clear in Files.
    private var clearedThrough: Date?
    private var lastWrite: ContinuousClock.Instant?
    private var lastPlayback: (id: UUID, paused: Bool, percent: Double)?
    #if KATER_IOS15
    @Published
    #endif
    public private(set) var code: TraktCode?
    // Keep retry intervals structured so a view can format them in the chosen app language.
    #if KATER_IOS15
    @Published
    #endif
    public private(set) var issue: TraktIssue?
    #if KATER_IOS15
    @Published
    #endif
    private var detail: String?
    public private(set) var message: String? {
        get { issue?.localizedDescription ?? detail }
        set { issue = nil; detail = newValue }
    }
    #if KATER_IOS15
    @Published
    #endif
    public private(set) var activity: [TraktActivity] = []
    #if KATER_IOS15
    @Published
    #endif
    public private(set) var selectedList: TraktList?
    #if KATER_IOS15
    @Published
    #endif
    public private(set) var page = 1
    #if KATER_IOS15
    @Published
    #endif
    public private(set) var reading = false
    #if KATER_IOS15
    @Published
    #endif
    public private(set) var disconnecting = false
    public var linked: Bool { record != nil }
    public var working: Bool { worker != nil || disconnecting }
    public var pending: Int { record?.queue.count ?? 0 }
    public var awaitingReview: Int { record?.queue.filter { $0.needsReview == true }.count ?? 0 }
    public var sharing: Bool { record?.playback == true }
    public var includesLocal: Bool { record?.localFiles == true }

    public convenience init(vault: Vault) { self.init(vault: vault, client: TraktClient()) }
    init(vault: Vault, client: TraktClient) {
        self.vault = vault
        self.client = client
    }

    public func restore() async {
        guard !working, !linked, !stopped else { return }
        do {
            let restored = try await vault.traktRecord()
            guard !stopped, !working, !linked else { return }
            record = restored
            // Do not announce a session that ended when the app quit.
            record?.queue.removeAll { $0.action == .start }
            retry(review: true)
        } catch { message = PlaybackIssue.keychain.localizedDescription }
    }

    @discardableResult
    private func save() -> Task<Void, Error> {
        let previous = writes
        let task = Task { [vault, record] in
            _ = await previous?.result
            do { try await vault.saveTrakt(record) }
            catch { throw PlaybackIssue.keychain }
        }
        writes = task
        return task
    }

    public func flush() async {
        do { try await writes?.value }
        catch { message = PlaybackIssue.keychain.localizedDescription }
    }

    public func link(clientID: String, redirectURI: String) {
        guard !linked else { return }
        let key = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        let redirect = redirectURI.trimmingCharacters(in: .whitespacesAndNewlines)
        perform {
            let code = try await self.client.code(client: key, redirect: redirect)
            try Task.checkCancellation()
            self.code = code
            let account = try await self.client.approve(code, client: key, redirect: redirect)
            try Task.checkCancellation()
            self.record = TraktRecord(account: account)
            try await self.save().value
        }
    }

    public func setSharing(_ value: Bool, local: Bool) {
        guard linked, !disconnecting, !stopped else { return }
        if !value || (includesLocal && !local) {
            interrupt()
            record?.queue.removeAll { !$0.action.rating && (!value || $0.title.local) }
            lastPlayback = nil
        }
        record?.playback = value
        record?.localFiles = value && local
        save()
        retry()
    }

    public func observe(_ event: ProgressEvent, id: UUID, title: TraktTitle, seconds: Double, duration: Double, paused: Bool) {
        guard sharing, !title.discardMatch(clearedThrough: clearedThrough), !stopped, !disconnecting, !title.local || includesLocal,
              seconds.isFinite, seconds >= 0, duration.isFinite, duration > 0,
              record?.finished.contains(id) == false else { return }
        let percent = (min(seconds / duration, 1) * 10000).rounded() / 100
        let previous = lastPlayback
        let action: TraktTransfer.Action
        switch event {
        case .stop:
            guard previous?.id == id else { return }
            lastPlayback = nil
            record?.finished.append(id)
            if let count = record?.finished.count, count > 128 { record?.finished.removeFirst(count - 128) }
            if previous?.paused == true && previous?.percent == percent && percent < 80 {
                save()
                return
            }
            // Trakt rejects a stop below one percent. Pause a previously
            // announced start to clear the live watching status.
            action = percent < 1 ? .pause : .stop
        case .play, .progress:
            if event == .progress && previous?.id != id { return }
            if previous?.id == id && previous?.paused == paused && (!paused || previous?.percent == percent) { return }
            lastPlayback = (id, paused, percent)
            if paused && percent < 1 { return }
            action = paused ? .pause : .start
        }
        // Collapse stale starts and pauses while offline. Never modify a
        // transfer that has already crossed the local delivery boundary.
        record?.queue.removeAll { $0.play == id && $0.attempted == nil }
        enqueue(TraktTransfer(play: id, title: title, action: action, progress: percent))
    }

    public func rate(_ title: TraktTitle, value: Int?) {
        guard linked, !title.discardMatch(clearedThrough: clearedThrough), !stopped, !disconnecting, value.map({ (1...10).contains($0) }) ?? true else { return }
        let action: TraktTransfer.Action = value.map(TraktTransfer.Action.rate) ?? .removeRating
        if record?.queue.last(where: { $0.title == title && $0.action.rating })?.action == action { return }
        record?.queue.removeAll { $0.title == title && $0.action.rating && $0.attempted == nil }
        enqueue(TraktTransfer(title: title, action: action))
    }

    private func enqueue(_ item: TraktTransfer) {
        guard pending < 500 else { message = "The Trakt queue is full. Retry or discard pending transfers."; return }
        record?.queue.append(item)
        save()
        retry()
    }

    public func load(_ list: TraktList, page: Int = 1) {
        guard linked, !working, !stopped, (1...10000).contains(page) else { return }
        reading = true
        perform {
            let account = try await self.currentAccount()
            let rows = try await self.client.list(list, account: account, page: page)
            try Task.checkCancellation()
            self.activity = rows
            self.selectedList = list
            self.page = page
        }
    }

    public var hasTMDBTransfers: Bool {
        record?.queue.contains { $0.title.discardMatch(all: true) } == true
    }

    public func removeTMDBMatches(all: Bool = false) {
        let now = Date()
        if all { clearedThrough = now }
        resolved = resolved.filter { !$0.key.discardMatch(all: all, at: now) }
        let active = record?.queue.first?.title.discardMatch(all: all, at: now) == true
        guard record?.removeTMDBMatches(all: all, at: now) == true else { return }
        if active && working && !disconnecting { interrupt() }
        save()
    }

    public func retry(review: Bool = false) {
        removeTMDBMatches()
        guard linked, pending > 0, !working, !stopped else { return }
        if review {
            for index in 0..<pending { record?.queue[index].needsReview = nil }
        }
        guard pending > awaitingReview else { return }
        perform {}
    }

    public func discardUnconfirmed() {
        guard !working, !stopped, linked else { return }
        record?.queue.removeAll { $0.needsReview == true }
        message = nil
        save()
        retry()
    }

    private func currentAccount() async throws -> TraktAccount {
        guard var account = record?.account else { throw CancellationError() }
        if let delay = record?.retryDelay(at: .now) {
            throw TraktIssue.throttled(delay)
        }
        if account.expires.timeIntervalSinceNow < 60 {
            account = try await client.renew(account)
            try Task.checkCancellation()
            record?.account = account
            try await save().value
        }
        try Task.checkCancellation()
        return account
    }

    private func deliver() async throws {
        while let next = record?.queue.firstIndex(where: { $0.needsReview != true }) {
            try Task.checkCancellation()
            if next != 0, let transfer = record?.queue.remove(at: next) {
                record?.queue.insert(transfer, at: 0)
            }
            guard let item = record?.queue.first else { return }
            do {
                try await deliver(item)
            } catch let issue as TraktIssue where issue == .notFound || issue == .uncertain {
                try Task.checkCancellation()
                guard record?.queue.first?.id == item.id else { continue }
                // An unidentifiable title or missing receipt must not stall
                // the other titles in the profile.
                record?.queue[0].needsReview = true
                self.issue = issue
                try await save().value
                continue
            }
            try Task.checkCancellation()
            guard record?.queue.first?.id == item.id else { continue }
            record?.queue.removeFirst()
            if item.action.rating && awaitingReview == 0 {
                message = item.action == .removeRating ? "Trakt rating removed." : "Trakt rating saved."
            }
            try await save().value
        }
    }

    private func deliver(_ transfer: TraktTransfer) async throws {
        var item = transfer
        let account = try await currentAccount()
        guard !item.title.discardMatch() else { return }
        if item.attempted != nil {
            if item.action != .start {
                guard try await client.confirmed(item, account: account) else { throw TraktIssue.uncertain }
            }
        } else {
            if let number = resolved[item.title] { item.number = number }
            else {
                let number = try await client.resolve(item.title, account: account)
                try Task.checkCancellation()
                resolved[item.title] = number
                item.number = number
            }
            if let lastWrite {
                let delay = lastWrite.duration(to: .now)
                if delay < .seconds(1) {
                    let value = delay.components
                    try await client.sleep(1 - Double(value.seconds) - Double(value.attoseconds) / 1e18)
                }
            }
            try Task.checkCancellation()
            guard record?.queue.first?.id == item.id else { return }
            item.historical = item.complete && Date().timeIntervalSince(item.created) > 120
            item.attempted = Date()
            record?.queue[0] = item
            try await save().value
            try Task.checkCancellation()
            guard !item.title.discardMatch() else { return }
            lastWrite = .now
            do { try await client.publish(item, account: account) }
            catch {
                try Task.checkCancellation()
                // Only an explicit rejection or a known pre-send failure
                // permits another POST. A timeout may have committed.
                switch error {
                case TraktIssue.throttled, TraktIssue.access, TraktIssue.denied, TraktIssue.notFound,
                     URLError.notConnectedToInternet, URLError.cannotFindHost, URLError.cannotConnectToHost:
                    record?.queue[0].attempted = nil
                    try await save().value
                    throw error
                default: throw TraktIssue.uncertain
                }
            }
        }
    }

    private func perform(_ operation: @escaping @MainActor () async throws -> Void) {
        guard !working, !stopped else { return }
        message = nil
        let current = UUID()
        generation = current
        worker = Task {
            defer {
                if generation == current { worker = nil; code = nil; reading = false }
            }
            do {
                try Task.checkCancellation()
                try await operation()
                try Task.checkCancellation()
                try await deliver()
            } catch {
                guard generation == current, !Task.isCancelled else { return }
                if let issue = error as? TraktIssue {
                    self.issue = issue
                    if case .throttled(let delay) = issue, linked {
                        record?.retryAfter = Date().addingTimeInterval(Double(delay))
                        save()
                    }
                } else if let issue = error as? PlaybackIssue { message = issue.localizedDescription }
                else { message = TraktIssue.offline.localizedDescription }
            }
        }
    }

    private func interrupt() {
        generation = UUID()
        worker?.cancel()
        worker = nil
        code = nil
        reading = false
        message = nil
    }

    public func cancel() {
        guard !disconnecting else { return }
        interrupt()
        if linked {
            lastPlayback = nil
            record?.queue.removeAll()
            save()
        }
    }

    public func suspend() async {
        stopped = true
        interrupt()
        await flush()
        record = nil
        activity = []
        resolved = [:]
    }

    public func unlink() async {
        guard !disconnecting, !stopped else { return }
        disconnecting = true
        defer { disconnecting = false }
        interrupt()
        let account = record?.account
        record = nil
        lastPlayback = nil
        activity = []
        selectedList = nil
        resolved = [:]
        do { try await save().value }
        catch { message = PlaybackIssue.keychain.localizedDescription; return }
        if let account {
            do { try await client.revoke(account) }
            catch { message = "Removed locally. Check connected apps on Trakt to revoke remote access." }
        }
    }

    func settle() async {
        await worker?.value
        await flush()
    }
}

#if KATER_IOS15
extension TraktSession: ObservableObject {}
#endif
