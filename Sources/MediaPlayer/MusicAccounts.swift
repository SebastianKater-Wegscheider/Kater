// SPDX-License-Identifier: MPL-2.0
import Foundation
import MediaCore
import Observation

/// Owned by Library. Call activate only after the household PIN check, then
/// await restore before choosing the initial destination. Restoration is local.
@MainActor @Observable
final class MusicAccounts {
    #if !os(tvOS) && !KATER_IOS15 && (KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS))))
    let downloads = MusicDownloadController()

    func downloadStore(_ scope: LibraryScope) async throws -> MusicDownloads {
        guard let vault, let source = connections.first(where: { $0.scope == scope }),
              let store = try await vault.downloadLibrary(source, profile: profile, create: true),
              connections.contains(source) else { throw CancellationError() }
        return store
    }
    #endif

    func stream(_ track: MediaCore.MusicTrack, using client: OpenSubsonic) async throws -> ListeningStream {
        #if !os(tvOS) && !KATER_IOS15 && (KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS))))
        if track.localCopy != nil { return try await downloads.play(track, using: client) }
        #endif
        return try await client.stream(track)
    }

    private(set) var connections: [MusicConnection] = []
    private(set) var selectedID: UUID?
    private(set) var loading = false
    private(set) var busy = false
    private(set) var issue: PlaybackIssue?
    private var clients: [UUID: OpenSubsonic] = [:]
    @ObservationIgnored private var profile = HouseholdProfile.primary
    @ObservationIgnored private var vault: Vault?
    @ObservationIgnored private var revision = UUID()
    @ObservationIgnored private var cancelOperation: (() -> Void)?

    var selected: MusicConnection? { connections.first { $0.id == selectedID } }
    var client: OpenSubsonic? { selectedID.flatMap { clients[$0] } }
    func client(for id: UUID) -> OpenSubsonic? { clients[id] }

    #if KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS)))
    @ObservationIgnored private var writers: [LibraryScope: MusicEdits] = [:]
    private(set) var favourites: [LibraryScope: Set<MusicID>] = [:]
    private(set) var listRevisions: [LibraryScope: UUID] = [:]

    struct Selection {
        let list: MusicID
        let index: Int
    }
    private(set) var editedRows: [LibraryScope: Selection] = [:]

    func writer(for scope: LibraryScope) -> MusicEdits? {
        guard let client = clients[scope.id], client.scope == scope else { return nil }
        if let writer = writers[scope] { return writer }
        let writer = MusicEdits(client: client)
        writers[scope] = writer
        return writer
    }

    func recordFavourites(_ tracks: [MediaCore.MusicTrack], for scope: LibraryScope) {
        guard clients[scope.id]?.scope == scope else { return }
        favourites[scope] = Set(tracks.map(\.id).filter { $0.scope == scope })
    }

    func playlistsChanged(_ scope: LibraryScope, selection: Selection? = nil) {
        guard clients[scope.id]?.scope == scope else { return }
        editedRows[scope] = selection
        listRevisions[scope] = UUID()
    }

    private(set) var discovery: MusicDiscovery?

    func openCatalogue(_ connection: MusicConnection) {
        guard let vault, let selected, clients[connection.id] != nil,
              connection.service == .droppedNeedle, connection.scope.profileID == selected.scope.profileID else { return }
        if discovery?.source == connection, discovery?.preferred == selected { return }
        endCatalogue()
        discovery = MusicDiscovery(source: connection, preferred: selected, profile: profile, vault: vault)
    }
    #endif

    private func pruneEditors() {
        #if KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS)))
            let live = Set(clients.values.map(\.scope))
            writers = writers.filter { live.contains($0.key) }
            favourites = favourites.filter { live.contains($0.key) }
            editedRows = editedRows.filter { live.contains($0.key) }
            listRevisions = listRevisions.filter { live.contains($0.key) }
        #endif
    }

    func endCatalogue() {
        #if KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS)))
        discovery?.stop()
        discovery = nil
        #endif
    }

    func select(_ id: UUID) {
        guard clients[id] != nil else { return }
        if selectedID != id { endCatalogue() }
        selectedID = id
    }

    func activate(profile: HouseholdProfile, vault: Vault) {
        if profile.id == self.profile.id, vault === self.vault { return }
        deactivate()
        self.profile = profile
        self.vault = vault
    }

    func deactivate() {
        #if !os(tvOS) && !KATER_IOS15 && (KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS))))
        downloads.reset()
        #endif
        endCatalogue()
        revision = UUID()
        cancelOperation?()
        cancelOperation = nil
        for client in clients.values { client.cancel() }
        clients.removeAll()
        pruneEditors()
        connections.removeAll()
        selectedID = nil
        issue = nil
        loading = false
        busy = false
        vault = nil
        profile = .primary
    }

    func restore() async {
        guard let vault, !busy, !loading else { return }
        let current = revision
        loading = true
        defer { if revision == current { loading = false } }
        do {
            let accounts = try await vault.musicAccounts(for: profile)
            guard revision == current, !Task.isCancelled else {
                for account in accounts { account.client.cancel() }
                return
            }
            // Source replacements rotate the scope. The dedicated named
            // password renewal path also swaps its live client in place.
            var remaining = clients
            var restored = [UUID: OpenSubsonic]()
            for account in accounts {
                let id = account.connection.id
                if let active = remaining.removeValue(forKey: id) {
                    restored[id] = active
                    account.client.cancel()
                } else {
                    restored[id] = account.client
                }
            }
            if !remaining.isEmpty { endCatalogue() }
            for client in remaining.values { client.cancel() }
            clients = restored
            pruneEditors()
            connections = accounts.map(\.connection)
            if selected == nil { selectedID = connections.first?.id }
            #if !os(tvOS) && !KATER_IOS15 && (KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS))))
            await downloads.restore(connections, vault: vault, profile: profile)
            guard revision == current else { return }
            #endif
            issue = nil
        } catch is CancellationError {
            return
        } catch {
            if revision == current { issue = .keychain }
        }
    }

    /// The caller and a profile switch can both cancel a pending sign-in.
    /// Once the Keychain transaction commits, reflect its result for the
    /// active profile even if the sheet closed during the final write.
    private func edit<Value: Sendable>(
        _ operation: @escaping @Sendable (Vault, HouseholdProfile, [UUID]) async throws -> Value
    ) async throws -> Value {
        try Task.checkCancellation()
        guard let vault, !loading, !busy else { throw PlaybackIssue.busy }
        let current = revision
        let expected = connections.map(\.id)
        busy = true
        let task = Task { [profile] in try await operation(vault, profile, expected) }
        cancelOperation = { task.cancel() }
        defer {
            if revision == current {
                busy = false
                cancelOperation = nil
            }
        }
        do {
            let result = try await withTaskCancellationHandler {
                try await task.value
            } onCancel: { task.cancel() }
            guard revision == current else { throw CancellationError() }
            issue = nil
            return result
        } catch {
            guard revision == current else { throw CancellationError() }
            if case PlaybackIssue.keychain = error { issue = .keychain }
            throw error
        }
    }

    @discardableResult
    func save(service: MusicService, address: String, credential: MusicCredential, name: String = "",
              replacing id: UUID? = nil) async throws -> MusicConnection {
        if let id, !connections.contains(where: { $0.id == id && $0.service == service }) {
            throw PlaybackIssue.rejected
        }
        let current = revision
        #if !os(tvOS) && !KATER_IOS15 && (KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS))))
        if let scope = connections.first(where: { $0.id == id })?.scope { await downloads.pause(scope) }
        guard revision == current else { throw CancellationError() }
        #endif
        let account = try await edit { vault, profile, expected in
            try await vault.connectMusic(profile: profile, service: service, address: address, credential: credential,
                                         name: name, replacing: id, expected: expected)
        }
        guard revision == current else {
            account.client.cancel()
            throw CancellationError()
        }
        endCatalogue()
        let connection = account.connection
        if let id, let index = connections.firstIndex(where: { $0.id == id }) {
            clients.removeValue(forKey: id)?.cancel()
            #if !os(tvOS) && !KATER_IOS15 && (KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS))))
            downloads.forget(connections[index].scope)
            #endif
            connections[index] = connection
        } else {
            connections.append(connection)
        }
        clients[connection.id] = account.client
        pruneEditors()
        selectedID = connection.id
        return connection
    }

    func renew(_ account: MusicConnection, secret: String) async throws {
        guard connections.contains(account) else { throw PlaybackIssue.rejected }
        if account.usesAPIKey {
            guard account.service == .navidrome,
                  try await OpenSubsonic.supportsAPIKey(address: account.address, service: account.service)
            else { throw MusicLibraryError.incompatible }
            try Task.checkCancellation()
            try await save(service: account.service, address: account.address, credential: .apiKey(secret),
                           name: account.name, replacing: account.id)
            return
        }

        let fresh = try await edit { vault, profile, expected in
            try await vault.renewMusicPassword(for: account, password: secret, profile: profile, expected: expected)
        }
        guard connections.contains(account) else {
            fresh.client.cancel()
            throw CancellationError()
        }
        #if KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS)))
            // Editors use the authenticated reader with which they were created.
            writers[account.scope] = nil
        #endif
        clients.updateValue(fresh.client, forKey: account.id)?.cancel()
    }

    func remove(_ id: UUID) async throws {
        guard clients[id] != nil else { throw PlaybackIssue.rejected }
        let current = revision
        #if !os(tvOS) && !KATER_IOS15 && (KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS))))
        if let scope = clients[id]?.scope { await downloads.pause(scope) }
        guard revision == current else { throw CancellationError() }
        #endif
        try await edit { vault, profile, expected in
            try await vault.removeMusic(profile: profile, id: id, expected: expected)
        }
        guard revision == current else { throw CancellationError() }
        clients.removeValue(forKey: id)?.cancel()
        endCatalogue()
        #if !os(tvOS) && !KATER_IOS15 && (KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS))))
        if let source = connections.first(where: { $0.id == id }) { downloads.forget(source.scope) }
        #endif
        connections.removeAll { $0.id == id }
        pruneEditors()
        if selectedID == id { selectedID = connections.first?.id }
    }

    func loadSession() async throws -> Data? {
        guard let vault, !connections.isEmpty else { return nil }
        let current = revision
        let expected = connections.map(\.id)
        let bytes = try await vault.loadMusicSession(profile: profile, expected: expected)
        try Task.checkCancellation()
        guard current == revision, expected == connections.map(\.id) else { throw CancellationError() }
        return bytes
    }

    func saveSession(_ data: Data?) async throws {
        guard let vault, !connections.isEmpty else {
            if data == nil { return }
            throw PlaybackIssue.rejected
        }
        let current = revision
        let expected = connections.map(\.id)
        try await vault.saveMusicSession(data, profile: profile, expected: expected)
        guard current == revision, expected == connections.map(\.id) else { throw CancellationError() }
    }
}
