// SPDX-License-Identifier: MPL-2.0
#if KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS)))
import Foundation
import MediaCore
import Observation

/// An optional consent boundary, owned by the active music account. The
/// general session is never passed to OpenSubsonic or another library.
@MainActor @Observable
final class MusicDiscovery {
    typealias Hit = MusicCatalogue.Hit
    typealias Failure = DroppedNeedle.Failure
    typealias Activity = DroppedNeedle.Activity

    enum Phase {
        case idle, connecting, consent, waiting(DroppedNeedle.Approval), ready, failed(Failure)
    }

    let source: MusicConnection
    let preferred: MusicConnection
    private let profile: HouseholdProfile
    private let vault: Vault
    private(set) var phase: Phase = .idle
    private(set) var albums: [Hit] = []
    private(set) var artists: [Hit] = []
    private(set) var chartFailure = false
    private(set) var loading = false
    private(set) var searching = false
    private(set) var searched = ""
    var query = ""
    private(set) var results: MusicCatalogue?
    private(set) var searchError: Failure?
    private(set) var activity: [Activity] = []
    private(set) var refreshed = false
    private(set) var revision = 0
    private(set) var activityError: Failure?
    private(set) var accepted: UUID?
    private(set) var sending: DroppedNeedle.RequestID?
    private(set) var client: DroppedNeedle?
    private var credential: DroppedNeedle.Credential?
    private var journal: [Activity] = []
    private var generation = UUID()
    private var refreshID = UUID()
    private var searchID = UUID()
    @ObservationIgnored private var login: Task<Void, Never>?
    @ObservationIgnored private var searchTask: Task<Void, Never>?
    @ObservationIgnored private var write: Task<Void, Never>?

    init(source: MusicConnection, preferred: MusicConnection, profile: HouseholdProfile, vault: Vault) {
        self.source = source
        self.preferred = preferred
        self.profile = profile
        self.vault = vault
    }

    var ready: Bool {
        if case .ready = phase { return true }
        return false
    }

    func stop() {
        generation = UUID()
        refreshID = UUID()
        searchID = UUID()
        login?.cancel()
        searchTask?.cancel()
        write?.cancel()
        login = nil
        searchTask = nil
        write = nil
        client?.cancel()
        client = nil
        credential = nil
        query = ""
        searched = ""
        results = nil
        albums = []
        artists = []
        activity = []
        journal = []
        activityError = nil
        searchError = nil
        sending = nil
        accepted = nil
        refreshed = false
        chartFailure = false
        loading = false
        searching = false
        phase = .idle
    }

    func open() {
        if case .idle = phase { connect(approved: false) }
    }

    func connect(approved: Bool) {
        stop()
        phase = .connecting
        let attempt = generation
        login = Task { [weak self] in
            guard let self else { return }
            do {
                guard let username = source.username else { throw Failure.wrongAccount }
                let account = try await vault.catalogueAccount(source, profile: profile)
                guard generation == attempt, !Task.isCancelled else { return }
                if !approved && account == nil {
                    phase = .consent
                    return
                }
                let session = try DroppedNeedle(scope: source.scope, address: source.address, username: username)
                client = session
                let token: DroppedNeedle.Credential
                if !approved, let account {
                    try await session.restore(account.credential)
                    token = account.credential
                } else {
                    let approval = try await session.begin()
                    guard client === session, !Task.isCancelled else { return }
                    phase = .waiting(approval)
                    token = try await session.finish(approval)
                    guard client === session, !Task.isCancelled else { return }
                    try await vault.setCatalogue(token, connection: source, profile: profile)
                }
                let local = try await vault.catalogueAccount(source, profile: profile)
                guard client === session, !Task.isCancelled else { return }
                credential = token
                journal = local?.submissions ?? []
                activity = journal
                phase = .ready
                async let status: Void = refresh()
                await charts()
                await status
            } catch {
                guard generation == attempt, !Task.isCancelled else { return }
                client?.cancel()
                client = nil
                phase = .failed(error as? Failure ?? .unavailable)
            }
        }
    }

    func cancelApproval() {
        stop()
        phase = .consent
    }

    func disconnect() async {
        stop()
        do {
            try await vault.setCatalogue(nil, connection: source, profile: profile)
            phase = .consent
        } catch { phase = .failed(.unavailable) }
    }

    private func interrupted(_ error: Error) {
        if (error as? Failure) == .reconnect || (error as? Failure) == .wrongAccount {
            stop()
            phase = .failed(.reconnect)
        }
    }

    func charts() async {
        guard ready, let client, !loading else { return }
        loading = true
        chartFailure = false
        defer { if self.client === client { loading = false } }
        await withTaskGroup(of: (Bool, Result<[Hit], Failure>).self) { group in
            for artists in [false, true] {
                group.addTask {
                    do {
                        let hits = try await artists ? client.trendingArtists() : client.popularAlbums()
                        return (artists, .success(hits))
                    } catch { return (artists, .failure(error as? Failure ?? .offline)) }
                }
            }
            for await (showArtists, response) in group {
                guard self.client === client, !Task.isCancelled else { group.cancelAll(); return }
                switch response {
                case .success(let hits):
                    if showArtists { artists = hits } else { albums = hits }
                case .failure(let error):
                    chartFailure = true
                    interrupted(error)
                }
            }
        }
    }

    func search() {
        guard ready, let client else { return }
        searchTask?.cancel()
        searchID = UUID()
        let current = searchID
        results = nil
        searched = query.trimmingCharacters(in: .whitespacesAndNewlines)
        searchError = nil
        searching = !searched.isEmpty
        guard searching else { return }
        searchTask = Task { [weak self, searched] in
            guard let self else { return }
            defer { if current == searchID { searching = false } }
            do {
                let found = try await client.browseSearch(searched)
                guard current == searchID, !Task.isCancelled else { return }
                results = found
            } catch {
                guard current == searchID, !Task.isCancelled else { return }
                searchError = error as? Failure ?? .offline
                interrupted(error)
            }
        }
    }

    func status(_ hit: Hit) -> Activity? {
        guard let id = DroppedNeedle.RequestID(hit) else { return nil }
        return activity.first { $0.id == id }
    }

    func refresh() async {
        guard ready, let client else { return }
        let current = UUID()
        refreshID = current
        do {
            let rows = try await client.myRequests()
            guard current == refreshID, !Task.isCancelled else { return }
            let ids = Set(rows.map(\.id))
            activity = (rows + journal.filter { !ids.contains($0.id) }).sorted { $0.requestedAt > $1.requestedAt }
            refreshed = true
            revision &+= 1
            activityError = nil
        } catch {
            guard current == refreshID, !Task.isCancelled else { return }
            activityError = error as? Failure ?? .offline
            refreshed = false
            interrupted(error)
        }
    }

    func prepare(_ hit: Hit) async throws -> DroppedNeedle.Confirmation {
        guard ready, let client, sending == nil else { throw Failure.unavailable }
        await refresh()
        guard self.client === client, refreshed, status(hit) == nil else { throw Failure.unavailable }
        return try await client.prepare(hit)
    }

    private func remember(_ item: Activity, with token: DroppedNeedle.Credential) async throws {
        try await vault.rememberSubmission(item, credential: token, connection: source, profile: profile)
        try Task.checkCancellation()
        journal.removeAll { $0.id == item.id }
        journal.insert(item, at: 0)
        journal = Array(journal.prefix(8))
        activity.removeAll { $0.id == item.id }
        activity.insert(item, at: 0)
    }

    func send(_ selection: DroppedNeedle.Confirmation) {
        guard ready, let client, let credential, sending == nil, status(selection.hit) == nil else { return }
        accepted = nil
        sending = selection.activity.id
        write = Task { [weak self] in
            guard let self else { return }
            defer { if self.client === client { sending = nil } }
            do {
                // Commit the uncertain state first, including across a forced quit.
                try await remember(selection.activity, with: credential)
                guard self.client === client else { return }
                let answer = try await client.submit(selection)
                guard self.client === client, !Task.isCancelled else { return }
                try await remember(answer, with: credential)
                if self.client === client, answer.status.allowsPlaybackWait {
                    accepted = selection.id
                }
                await refresh()
            } catch {
                guard self.client === client, !Task.isCancelled else { return }
                activityError = error as? Failure ?? .unavailable
                interrupted(error)
            }
        }
    }

    /// Events can be coalesced or lost. Foreground entry and manual refresh
    /// are independent of this stream. Only the detail with an explicit play intent can start playback.
    func observeChanges() async {
        guard let client, ready else { return }
        var retry = 1
        while self.client === client && !Task.isCancelled {
            do {
                try await client.waitForActivity()
                guard !Task.isCancelled, self.client === client else { return }
                await refresh()
                retry = 1
                try await Task.sleep(for: .milliseconds(500))
            } catch {
                guard !Task.isCancelled, self.client === client else { return }
                interrupted(error)
                guard ready else { return }
                do { try await Task.sleep(for: .seconds(retry)) } catch { return }
                retry = min(30, retry * 2)
                await refresh()
            }
        }
    }
}
#endif
