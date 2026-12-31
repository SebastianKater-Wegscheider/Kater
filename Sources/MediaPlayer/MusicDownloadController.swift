// SPDX-License-Identifier: MPL-2.0
#if !os(tvOS) && !KATER_IOS15 && (KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS))))
import Foundation
import MediaCore
import Observation

/// Keep activity independent of navigation. Only an explicit user action
/// resumes a transfer after relaunch. Browsing local copies never signs in.
@MainActor @Observable
final class MusicDownloadController {
    private(set) var collections: [MusicDownload] = []
    private(set) var running: MusicID?
    private(set) var progress: Int64 = 0
    private(set) var issues: [MusicID: DownloadError] = [:]
    private(set) var interrupted: Set<MusicID> = []
    @ObservationIgnored private var libraries: [LibraryScope: MusicDownloads] = [:]
    @ObservationIgnored private var transfer: Task<Void, Never>?
    @ObservationIgnored private var generation = UUID()

    var availableFiles: Set<UUID> { Set(collections.flatMap(\.available).compactMap(\.localCopy)) }

    func reset() {
        generation = UUID()
        transfer?.cancel()
        transfer = nil
        running = nil
        collections = []
        libraries = [:]
        issues = [:]
        interrupted = []
    }

    func forget(_ scope: LibraryScope) {
        libraries[scope] = nil
        collections.removeAll { $0.id.scope == scope }
        issues = issues.filter { $0.key.scope != scope }
        interrupted = interrupted.filter { $0.scope != scope }
    }

    func restore(_ sources: [MusicConnection], vault: Vault, profile: HouseholdProfile) async {
        let version = generation
        for scope in libraries.keys where !sources.contains(where: { $0.scope == scope }) { forget(scope) }
        for source in sources where libraries[source.scope] == nil {
            guard generation == version, !Task.isCancelled else { return }
            do {
                guard let store = try await vault.downloadLibrary(source, profile: profile, create: false) else { continue }
                try await store.restore()
                guard generation == version, !Task.isCancelled, libraries[source.scope] == nil else { return }
                libraries[source.scope] = store
                await refresh(source.scope)
            } catch {
                // A damaged shelf must never lock a listener out of streaming.
                continue
            }
        }
    }

    private func refresh(_ scope: LibraryScope) async {
        guard let store = libraries[scope] else { return }
        let updated = (try? await store.snapshots()) ?? []
        guard libraries[scope] === store else { return }
        collections = collections.filter { $0.id.scope != scope } + updated
    }

    func play(_ track: MediaCore.MusicTrack, using client: OpenSubsonic) async throws -> ListeningStream {
        guard let store = libraries[client.scope] else { throw MusicLibraryError.missing }
        do {
            let stream = try await store.stream(track, readerID: client.readerID)
            guard libraries[client.scope] === store else { throw CancellationError() }
            return stream
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            await refresh(client.scope)
            throw MusicLibraryError.missing
        }
    }

    func pause(_ scope: LibraryScope) async {
        guard running?.scope == scope else { return }
        transfer?.cancel()
        await transfer?.value
    }

    private func report(_ bytes: Int64, for id: MusicID, version: UUID) async {
        guard generation == version, running == id else { return }
        progress = bytes
        await refresh(id.scope)
    }

    func begin(_ selection: MusicDownload.Selection, music: MusicPlayback) {
        let accounts = music.accounts
        let id = selection.id
        guard running == nil, !accounts.busy, !accounts.loading,
              let client = accounts.client(for: id.scope.id), client.scope == id.scope else { return }
        running = id
        progress = 0
        issues[id] = nil
        interrupted.remove(id)
        let version = generation
        transfer = Task {
            defer {
                if generation == version {
                    running = nil
                    transfer = nil
                }
            }
            do {
                if libraries[id.scope] == nil {
                    let store = try await accounts.downloadStore(id.scope)
                    try await store.restore()
                    try Task.checkCancellation()
                    guard generation == version else { return }
                    libraries[id.scope] = store
                }
                guard let store = libraries[id.scope] else { return }
                try await store.saveOwnRecordings(selection, using: client) { [weak self] bytes in
                    await self?.report(bytes, for: id, version: version)
                }
            } catch {
                guard generation == version else { return }
                if let failure = error as? DownloadError { issues[id] = failure }
                else if !Task.isCancelled { interrupted.insert(id) }
            }
            if generation == version {
                await refresh(id.scope)
                if generation == version, issues[id] == .permission { pruneQueue(id.scope, in: music) }
            }
        }
    }

    private func pruneQueue(_ scope: LibraryScope, in music: MusicPlayback) {
        guard music.queue.scope == scope else { return }
        music.edit { $0.retainDownloads(availableFiles) }
        if music.queue.current == nil { music.stop() }
    }

    /// Check only after an ordinary online browse succeeds. An offline
    /// launch or an unavailable server never cancels a personal grant.
    func checkAccess(_ source: MusicConnection, client: OpenSubsonic, music: MusicPlayback) async {
        guard let id = collections.first(where: { $0.id.scope == source.scope })?.id,
              (try? await client.downloadPermission(for: source)) == false, !Task.isCancelled,
              client.readerID == music.accounts.client(for: source.id)?.readerID else { return }
        await remove(id, from: music, revoke: true)
    }

    func remove(_ id: MusicID, from music: MusicPlayback, revoke: Bool = false) async {
        guard let store = libraries[id.scope] else { return }
        await pause(id.scope)
        guard libraries[id.scope] === store else { return }
        do {
            if revoke { try await store.revoke() }
            else { try await store.remove(id) }
            await refresh(id.scope)
            guard libraries[id.scope] === store else { return }
            issues[id] = nil
            interrupted.remove(id)
            pruneQueue(id.scope, in: music)
        } catch {
            if libraries[id.scope] === store {
                interrupted.insert(id)
                await refresh(id.scope)
            }
        }
    }
}
#endif
