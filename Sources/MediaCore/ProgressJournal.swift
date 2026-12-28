import Foundation
#if !KATER_IOS15
import Observation
#endif

/// An immutable copy of the user's Jellyfin watch state. A seek backwards is a real
/// change too, so comparing only the furthest position would lose that choice.
public struct WatchState: Codable, Equatable, Sendable {
    let PlaybackPositionTicks: Int64
    let LastPlayedDate: String?
    let PlayCount: Int
    public let Played: Bool
    public var seconds: Double { Double(PlaybackPositionTicks) / 10_000_000 }
}

/// Persist only fields used to submit progress. A Ticket includes a signed URL and
/// a full media description, neither of which belongs in the pending update.
struct ProgressRecord: Codable, Identifiable, Sendable {
    let id: UUID
    let item: String
    let mediaSource: String
    let session: String
    let method: String
    let ticks: Int64
    var durationMS: Int64?
    let audio: Int?
    let captions: Int
    let created: Date
    var baseline: WatchState?
    var downloadID: UUID?

    init(ticket: Ticket, seconds: Double, baseline: WatchState?) throws {
        guard seconds.isFinite, seconds >= 0, seconds < 1e10 else { throw PlaybackIssue.invalidData }
        id = UUID()
        item = ticket.item.itemID
        mediaSource = ticket.mediaSource
        session = ticket.session
        method = ticket.method
        ticks = Int64((seconds * 10_000_000).rounded())
        let length = ticket.item.duration
        if length.isFinite, length > 0, length < 1e10 { durationMS = Int64((length * 1000).rounded()) }
        audio = ticket.audioIndex
        captions = ticket.captionIndex
        created = .now
        self.baseline = baseline
    }

    var seconds: Double { Double(ticks) / 10_000_000 }
}

/// Store pending writes and their acknowledgements in the same encrypted
/// document so a restart cannot restore only half of a successful sync.
struct ProgressArchive: Codable, Sendable {
    var pending: [String: ProgressRecord] = [:]
    var acknowledged: [UUID: WatchState] = [:]

    static func decode(_ data: Data) throws -> Self {
        let decoder = JSONDecoder()
        if let archive = try? decoder.decode(Self.self, from: data) { return archive }
        return try Self(pending: decoder.decode([String: ProgressRecord].self, from: data))
    }
}

public struct PendingPosition: Identifiable, Sendable {
    public let id: UUID
    public let accountID: UUID
    public let item: String
    public let local: Double
    public let remote: WatchState?
}

/// One instance per connected Jellyfin identity. Network requests are ordered,
/// but a stalled request must never block saving the newest position to disk.
#if !KATER_IOS15
@Observable
#endif
@MainActor
public final class ProgressJournal {
    private let server: any ProgressServer
    private let accountID: UUID
    private let vault: Vault?
    private var records: [String: ProgressRecord] = [:]
    private var acknowledged: [UUID: WatchState] = [:]
    private var conflicts: [String: WatchState] = [:]
    private var confirmed: [String: WatchState] = [:]
    private var activeItem: String?
    private var pausedAt: Int64?
    private var disconnected = false
    private var sending = Set<UUID>()
    private var recovering = Set<String>()
    private var writes: Task<Void, Never>?
    private var reports: Task<Void, Never>?
    public private(set) var storageFailed = false
    public private(set) var networkFailed = false

    public var positions: [PendingPosition] {
        records.values.filter { $0.item != activeItem && !sending.contains($0.id) }
            .sorted { $0.created > $1.created }
            .map { PendingPosition(id: $0.id, accountID: accountID, item: $0.item, local: $0.seconds, remote: conflicts[$0.item]) }
    }

    public var keepsOnDisk: Bool { vault != nil && !storageFailed }
    public var needsRetry: Bool { positions.contains { $0.remote == nil } }
    public var protectedItems: Set<String> {
        var items = Set(records.keys)
        if let activeItem { items.insert(activeItem) }
        return items
    }

    public convenience init(account: Account, vault: Vault?) {
        self.init(server: account.source == .plex ? PlexServer(account) : Jellyfin(account), accountID: account.id, vault: vault)
    }

    init(server: any ProgressServer, accountID: UUID, vault: Vault?) {
        self.server = server
        self.accountID = accountID
        self.vault = vault
    }

    /// Only transfer saved positions after a fresh login proves the same server and user.
    /// Write the new encrypted files before the Keychain replacement removes the old key.
    public static func connect(
        _ account: Account, shelf: Shelf, vault: Vault, remember: Bool, replacing old: ProgressJournal?
    ) async throws -> ProgressJournal {
        guard account.source.isMediaServer, !account.userID.isEmpty else { throw PlaybackIssue.rejected }
        await old?.flush()
        try Task.checkCancellation()
        let journal = ProgressJournal(account: account, vault: remember ? vault : nil)
        if let old, !old.records.isEmpty {
            guard let prior = (old.server as? Jellyfin)?.account ?? (old.server as? PlexServer)?.account,
                prior.sameJellyfinUser(as: account)
            else { throw PlaybackIssue.unsynced }
            journal.records = old.records
            journal.conflicts = old.conflicts
        }
        if let old, old.accountID == account.id { journal.acknowledged = old.acknowledged }
        if remember {
            try await vault.save(account, shelf: shelf, transferring: journal.records,
                replacing: old?.vault == nil ? nil : old?.accountID)
        } else if let old, old.vault != nil {
            try await vault.remove(connection: old.accountID)
        }
        old?.disconnect()
        return journal
    }

    public func restore() async throws {
        guard let vault, !disconnected else { return }
        let saved = try await vault.progress(accountID)
        guard !disconnected else { return }
        records = saved.pending
        acknowledged = saved.acknowledged
    }

    /// Check the authoritative position immediately before opening a title.
    /// Never start a new session over a pending conflict.
    public func lastPlayed(_ item: String) -> String? { confirmed[item]?.LastPlayedDate }

    public func startingPosition(_ item: String) async throws -> Double {
        await reports?.value
        try Task.checkCancellation()
        guard conflicts[item] == nil else { throw PlaybackIssue.progressConflict }
        if let record = records[item] { try await recover(record, replacing: nil) }
        guard !disconnected, records[item] == nil else { throw PlaybackIssue.progressConflict }
        let state = try await server.watchState(item)
        guard !disconnected else { throw CancellationError() }
        confirmed[item] = state
        return state.seconds
    }

    public func submit(
        _ event: ProgressEvent, ticket: Ticket, seconds: Double, paused: Bool,
        saveSelection: Bool = false
    ) {
        guard !disconnected, ticket.item.id.hasPrefix(accountID.uuidString + "/"),
            let record = try? ProgressRecord(ticket: ticket, seconds: seconds, baseline: confirmed[ticket.item.itemID])
        else { return }
        let item = record.item
        if event == .play {
            activeItem = item
            pausedAt = nil
            networkFailed = false
        } else {
            if event == .stop { activeItem = nil }
            records[item] = record
            persist()
        }
        let previous = reports
        sending.insert(record.id)
        reports = Task {
            await previous?.value
            defer { sending.remove(record.id) }
            guard !disconnected else { return }
            // Coalesce waiting interval reports. A final stop supersedes them.
            if event == .progress, !saveSelection, records[item]?.id != record.id { return }
            do {
                if let pausedAt, event != .play, !networkFailed {
                    // A second device can take over while this one stays paused. A heartbeat
                    // or close at the same time mustn't undo the other device's viewing.
                    let remote = try await server.watchState(item)
                    guard !disconnected, saveSelection || records[item]?.id == record.id else { return }
                    if remote != confirmed[item] {
                        if paused && abs(pausedAt - record.ticks) < 1_000_000 {
                            if records[item]?.id == record.id { clear(item) }
                        } else {
                            conflicts[item] = remote
                            networkFailed = true
                        }
                        return
                    }
                }
                if networkFailed, event != .play {
                    if event == .stop {
                        if let latest = records[item] { try await recover(latest, replacing: nil) }
                        return
                    }
                    // Catch up while paused, but don't overwrite a different device after an outage.
                    guard conflicts[item] == nil else { return }
                    let remote = try await server.watchState(item)
                    guard !disconnected, records[item]?.id == record.id else { return }
                    guard remote == record.baseline || matchesReportedPosition(remote, record) else {
                        conflicts[item] = remote
                        return
                    }
                }
                try await server.send(event, record: record, paused: paused)
                guard !disconnected else { return }
                // Jellyfin persists an explicit track change on Progress. Keep
                // this with Play so an immediate Stop cannot coalesce it away.
                if event == .play, saveSelection {
                    try await server.send(.progress, record: record, paused: paused)
                    guard !disconnected else { return }
                }
                if event == .stop {
                    if records[item]?.id == record.id { clear(item) }
                    confirmed[item] = nil
                } else {
                    let state = try await server.watchState(item)
                    guard !disconnected else { return }
                    confirmed[item] = state
                    pausedAt = paused ? record.ticks : nil
                    if records[item]?.id == record.id {
                        clear(item)
                    } else if records[item] != nil {
                        records[item]?.baseline = state
                        persist()
                    }
                }
                networkFailed = false
            } catch {
                networkFailed = true
            }
        }
    }

    /// Local copies never request a server session. On reconnect the normal
    /// recovery path compares the remote state against the acknowledged baseline.
    public func discardAcknowledgement(for id: UUID) {
        if acknowledged.removeValue(forKey: id) != nil { persist() }
    }

    public func recordOffline(_ ticket: Ticket, seconds: Double, baseline: WatchState, downloadID: UUID) {
        let item = ticket.item.itemID
        guard !disconnected, ticket.url.isFileURL, ticket.item.id.hasPrefix(accountID.uuidString + "/"),
            var record = try? ProgressRecord(ticket: ticket, seconds: seconds,
                baseline: records[item]?.baseline ?? confirmed[item] ?? acknowledged[downloadID] ?? baseline)
        else { return }
        record.downloadID = downloadID
        records[item] = record
        persist()
    }

    public func retryPending() async throws {
        guard !disconnected else { return }
        for position in positions where position.remote == nil {
            guard let record = records[position.item], record.id == position.id else { continue }
            do { try await recover(record, replacing: nil) } catch PlaybackIssue.missing { continue }
        }
    }

    public func resolve(_ position: PendingPosition, preferLocal: Bool) async throws {
        guard !disconnected, let record = records[position.item], record.id == position.id,
            !recovering.contains(position.item)
        else { return }
        if preferLocal {
            guard let previouslyShown = position.remote else { return }
            try await recover(record, replacing: previouslyShown)
        } else {
            if let id = record.downloadID { acknowledged[id] = position.remote }
            clear(position.item)
        }
        await writes?.value
    }

    private func matchesReportedPosition(_ state: WatchState, _ record: ProgressRecord) -> Bool {
        // Plex sends whole milliseconds. Compare the exact time on the wire,
        // so a neighbouring millisecond still counts as a separate edit.
        if state.PlaybackPositionTicks == record.ticks { return true }
        // A watched title at zero is distinct from a sub-millisecond stop.
        guard server is PlexServer, !state.Played else { return false }
        return state.PlaybackPositionTicks == record.ticks / 10_000 * 10_000
    }

    private func recover(_ record: ProgressRecord, replacing approved: WatchState?) async throws {
        let item = record.item
        guard !disconnected, !recovering.contains(item), records[item]?.id == record.id else { return }
        recovering.insert(item)
        defer { recovering.remove(item) }
        let remote = try await server.watchState(item)
        try Task.checkCancellation()
        guard !disconnected, records[item]?.id == record.id else { return }
        if matchesReportedPosition(remote, record) {
            // The server received the report but the connection dropped before the reply.
            if let id = record.downloadID { acknowledged[id] = remote }
            clear(item)
            if activeItem == nil && records.isEmpty { networkFailed = false }
            return
        }
        guard remote == (approved ?? record.baseline) else {
            conflicts[item] = remote
            return
        }
        try await server.send(.stop, record: record, paused: true)
        guard !disconnected else { return }
        if let id = record.downloadID {
            // Jellyfin also changes the play count and date. Capture the full
            // server state before removing the pending write.
            let state = try await server.watchState(item)
            guard !disconnected, records[item]?.downloadID == id else { return }
            if matchesReportedPosition(state, record) || (state.Played && state.seconds == 0) {
                acknowledged[id] = state
                if records[item]?.id != record.id {
                    records[item]?.baseline = state
                    persist()
                    return
                }
            } else {
                // A stale read after Stop is not an acknowledgement.
                if state != remote { conflicts[item] = state }
                return
            }
        }
        guard records[item]?.id == record.id else { return }
        clear(item)
        networkFailed = false
    }

    private func clear(_ item: String) {
        records[item] = nil
        conflicts[item] = nil
        if activeItem != item { confirmed[item] = nil }
        persist()
    }

    private func persist() {
        guard let vault, !disconnected else { return }
        let current = ProgressArchive(pending: records, acknowledged: acknowledged)
        let previous = writes
        writes = Task {
            await previous?.value
            guard !disconnected else { return }
            do {
                try await vault.saveProgress(current, accountID: accountID)
                storageFailed = false
            } catch {
                storageFailed = true
            }
        }
    }

    public func flush() async {
        await reports?.value
        await writes?.value
    }

    public func disconnect() {
        disconnected = true
        reports?.cancel()
        writes?.cancel()
        records.removeAll()
        confirmed.removeAll()
        acknowledged.removeAll()
        conflicts.removeAll()
    }
}
