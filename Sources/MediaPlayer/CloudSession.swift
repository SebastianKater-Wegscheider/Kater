import CloudKit
import MediaCore
import SwiftUI

@MainActor struct CloudReview {
    fileprivate let generation: UUID
    let directory: CloudDirectory
    let profile: CloudProfile
    var snapshot: CloudSnapshot
    var link: CloudLink
    var choices: [CloudKey: CloudPlan.Choice] = [:]

    var plan: CloudPlan? {
        try? CloudPlan(local: snapshot, remote: profile, link: link,
            device: CloudSession.device, choices: choices)
    }
}

@Observable @MainActor
final class CloudSession {
    static var device: CloudDevice {
        #if os(tvOS)
            .tv
        #elseif os(macOS)
            .mac
        #else
            UIDevice.current.userInterfaceIdiom == .pad ? .pad : .phone
        #endif
    }

    private weak var player: Playback?
    private let store: (any CloudStore)?
    private var generation = UUID()
    private var operation: Task<Void, Never>?
    private struct Suspension {
        let local: UUID?
        let saved: Task<Bool, Never>
    }
    private var suspensions: [Suspension] = []
    private var links: [UUID: CloudLink] = [:]
    private(set) var link: CloudLink?
    private(set) var directory: CloudDirectory?
    private(set) var current: CloudProfile?
    private(set) var working = false
    private(set) var failure: CloudFailure?
    private(set) var pending = 0
    private(set) var conflicts = 0
    private(set) var unavailable = 0
    private(set) var loaded = false
    private(set) var removed = false

    var enabled: Bool { store != nil }
    var active: Bool { link?.suspended == false }
    var candidates: [CloudProfile] {
        guard let directory else { return [] }
        return directory.profiles.values.filter { profile in
            !links.values.contains { $0.owner == directory.owner && $0.remote == profile.id && $0.local != link?.local }
        }.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    init(store: (any CloudStore)? = nil) {
        #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("--cloud-review") {
                self.store = SimulatedCloud()
                return
            }
        #endif
        #if KATER_ICLOUD
            self.store = store ?? PrivateCloud(container: CKContainer(identifier: "iCloud.cloud.kater.player"))
        #else
            self.store = store
        #endif
    }

    private func invalidate() {
        generation = UUID()
        operation?.cancel()
        working = false
        directory = nil
        current = nil
    }

    func changingProfile() -> CloudSession {
        invalidate()
        let next = CloudSession(store: store)
        next.suspensions = suspensions
        return next
    }

    func pause(_ library: Library, accountChanged: Bool) {
        invalidate()
        guard enabled else { return }
        link?.suspended = true
        failure = accountChanged ? .account : nil
        let vault = library.rootVault
        let local = accountChanged ? nil : library.profile.id
        let token = generation
        let saved = Task {
            do {
                try await vault.suspendCloudLinks(local: local)
                return true
            } catch {
                if token == generation { failure = .unavailable }
                return false
            }
        }
        suspensions.append(Suspension(local: local, saved: saved))
    }

    // A profile switch or a new preview can race the asynchronous vault write.
    // Retry an unavailable vault before allowing any further transfer.
    private func finishSuspensions(_ vault: Vault) async throws {
        let token = generation
        for suspension in suspensions {
            if !(await suspension.saved.value) {
                try await vault.suspendCloudLinks(local: suspension.local)
            }
        }
        if token == generation { suspensions.removeAll() }
    }

    func run(_ library: Library, playback: Playback) async {
        guard enabled, library.restored, !library.profile.protected else { return }
        player = playback
        let id = library.profile.id
        do {
            while !loaded {
                let token = generation
                try await finishSuspensions(library.rootVault)
                let saved = try await library.rootVault.cloudLinks()
                guard !Task.isCancelled, library.profile.id == id, library.cloud === self else { return }
                guard token == generation else { continue }
                links = saved
                link = saved[id]
                loaded = true
                if link?.removing == true { failure = .unavailable }
            }
        } catch { failure = .unavailable; return }
        while !Task.isCancelled, library.cloud === self, library.profile.id == id, !library.profile.protected {
            if active, link?.removing == false, playback.choice == nil, !working {
                start(library, .refresh)
            }
            do { try await Task.sleep(for: .seconds(30)) } catch { break }
        }
    }

    func review(_ library: Library, profile: CloudProfile) -> CloudReview? {
        guard let directory, library.cloud === self, library.readyForCloud, link?.removing != true else { return nil }
        if let existing = directory.profiles[profile.id] {
            guard existing == profile, candidates.contains(where: { $0.id == profile.id }) else { return nil }
        } else if !profile.records.isEmpty || profile.id == link?.remote { return nil }
        var target = CloudLink(owner: directory.owner, local: library.profile.id,
            remote: profile.id, categories: CloudCategory.initial)
        if let link, link.owner == directory.owner, link.remote == profile.id {
            target = link
            guard !target.removing else { return nil }
            target.suspended = false
        }
        let snapshot = library.cloudSnapshot(profile, link: target)
        return CloudReview(generation: generation, directory: directory, profile: profile, snapshot: snapshot, link: target)
    }

    enum Action { case preview, confirm(CloudReview), refresh, remove }

    func start(_ library: Library, _ action: Action) {
        guard let store, loaded, library.cloud === self, library.readyForCloud, !working else { return }
        if case .preview = action { generation = UUID() }
        working = true
        removed = false
        failure = nil
        let token = generation
        let local = library.profile.id
        operation = Task {
            defer { if token == generation { working = false } }
            @MainActor func validate() throws {
                guard token == generation, !Task.isCancelled, library.cloud === self, player?.choice == nil,
                    library.readyForCloud, library.profile.id == local else { throw CloudFailure.changed }
            }
            do {
                try await finishSuspensions(library.rootVault)
                try validate()
                if case .preview = action {
                    directory = nil
                    let data = try await store.fetch(owner: nil)
                    try validate()
                    if var interrupted = link, interrupted.removing {
                        guard interrupted.owner == data.owner else { throw CloudFailure.account }
                        interrupted.suspended = false
                        link = interrupted
                    }
                    directory = data
                    return
                }

                var target: CloudLink
                var draft: CloudReview?
                if case .confirm(let review) = action {
                    guard review.generation == token, directory == review.directory,
                        review.link.owner == review.directory.owner, review.link.remote == review.profile.id,
                        link?.removing != true else { throw CloudFailure.changed }
                    guard review.link.local == local, !review.link.categories.isEmpty else { throw CloudFailure.locked }
                    target = review.link
                    draft = review
                } else {
                    guard let link, !link.suspended else { throw CloudFailure.account }
                    target = link
                }
                if case .remove = action {
                    target.removing = true
                    link = target
                    try await library.rootVault.saveCloudLink(target, local: local)
                    try validate()
                } else if target.removing { throw CloudFailure.locked }

                if !target.removing, draft == nil {
                    let baseline = current ?? CloudProfile(acknowledgedBy: target)
                    let snapshot = library.cloudSnapshot(baseline, link: target)
                    let delta = try CloudPlan(local: snapshot, remote: baseline, link: target, device: Self.device)
                    pending = delta.uploads.count + delta.conflicts.count
                }
                let data = try await store.fetch(owner: target.owner)
                try validate()
                guard data.owner == target.owner, data.revision >= target.revision else { throw CloudFailure.changed }
                var updated = data
                if target.removing {
                    updated.remove(target.remote)
                    if updated != data { try await store.save(updated, replacing: data) }
                    try validate()
                    try await unlink(library, local: local)
                    return
                }
                let profile: CloudProfile
                if let draft {
                    guard data == draft.directory else { throw CloudFailure.changed }
                    profile = draft.profile
                } else if let creation = target.creating, creation.id == target.remote,
                    data.profiles[target.remote] == nil, data.revision == target.revision {
                    profile = creation
                } else {
                    try target.check(data, localID: local)
                    guard let saved = data.profiles[target.remote] else { throw CloudFailure.removed }
                    profile = saved
                }
                let snapshot = library.cloudSnapshot(profile, link: target)
                if let draft, draft.snapshot != snapshot { throw CloudFailure.changed }
                let plan = try CloudPlan(local: snapshot, remote: profile, link: target,
                    device: Self.device, choices: draft?.choices ?? [:])
                pending = plan.uploads.count + plan.conflicts.count
                let creating = data.profiles[profile.id] == nil
                if draft != nil {
                    if creating {
                        target.creating = profile
                        target.revision = data.revision
                    }
                    try await library.rootVault.saveCloudLink(target, local: local)
                    try validate()
                    link = target
                }
                if creating || plan.result != profile {
                    try updated.replace(plan.result, creating: creating)
                    try await store.save(updated, replacing: data)
                }
                try validate()
                guard snapshot == library.cloudSnapshot(profile, link: target) else { throw CloudFailure.changed }
                // A rewind or rescan can land while another category is saving.
                let fileRevision = library.fileRevision
                try await library.applyCloudLibrary(plan, snapshot: snapshot)
                try validate()
                try await library.applyCloudFiles(plan, snapshot: snapshot, revision: fileRevision)
                try validate()
                var preferences = CloudSnapshot()
                if target.categories.contains(.preferences) {
                    preferences.readPreferences(library.defaults)
                    guard preferences.values == snapshot.values.filter({ $0.key.kind == .preference }) else {
                        throw CloudFailure.changed
                    }
                    plan.applyPreferences(to: library.defaults)
                }
                target.acknowledged.merge(plan.applied) { _, latest in latest }
                target.creating = nil
                target.lastSuccess = Date()
                target.revision = updated.revision
                try await library.rootVault.saveCloudLink(target, local: local)
                try validate()
                link = target
                links[local] = target
                directory = updated
                current = plan.result
                pending = plan.conflicts.count
                conflicts = plan.conflicts.count
                unavailable = plan.unavailable.count
            } catch {
                guard token == generation else { return }
                let problem = error as? CloudFailure ?? .unavailable
                if problem == .account { pause(library, accountChanged: true) }
                if problem == .removed {
                    do { try await unlink(library, local: local) }
                    catch { failure = .unavailable; return }
                }
                failure = problem
            }
        }
    }

    private func unlink(_ library: Library, local: UUID) async throws {
        try await library.rootVault.saveCloudLink(nil, local: local)
        link = nil
        links[local] = nil
        current = nil
        directory = nil
        pending = 0
        conflicts = 0
        unavailable = 0
        removed = true
    }
}

extension Library {
    var readyForCloud: Bool {
        restored && !profile.protected && !selectingProfile && !switching && busy.isEmpty
    }

    func cloudSnapshot(_ profile: CloudProfile, link: CloudLink) -> CloudSnapshot {
        var snapshot = CloudSnapshot()
        let allowed = ordered.filter { account in
            !isTemporary(account.id) && failures[account.id] != .rejected && failures[account.id] != .keychain
                && libraries[account.id].map { $0.accessRevoked != true } == true
        }
        snapshot.sources(allowed, profile: profile, link: link)
        if link.categories.contains(.preferences) { snapshot.readPreferences(defaults) }
        if link.categories.contains(.files) {
            for (scope, id) in link.folders {
                if let folder = fileLibraries.first(where: { $0.id == id }) {
                    snapshot.readFolder(folder, scope: scope, profile: profile)
                }
            }
        }
        for (scope, id) in snapshot.matches {
            guard let account = connections[id], let shelf = libraries[id] else { continue }
            if account.source.isMediaServer {
                if link.categories.contains(.library) { snapshot.readTitles(scope: scope, shelf: shelf, profile: profile) }
            } else if link.categories.contains(.sources) {
                snapshot.readLive(scope: scope, account: account, shelf: shelf, live: live, profile: profile)
            }
        }
        return snapshot
    }

}

#if DEBUG && targetEnvironment(simulator)
    /// Only for disposable UI test devices. No CloudKit calls or provider access.
    private actor SimulatedCloud: CloudStore {
        private var directory = CloudDirectory(owner: "Fixture")

        init() {
            let profile = CloudProfile(name: "Robin")
            let link = CloudLink(owner: "Fixture", local: UUID(), remote: profile.id, categories: CloudCategory.initial)
            var snapshot = CloudSnapshot()
            snapshot.set(.preference(.audio), .preference(.text("de")))
            snapshot.set(.preference(.subtitles), .preference(.text("off")))
            if let plan = try? CloudPlan(local: snapshot, remote: profile, link: link, device: .mac) {
                try? directory.replace(plan.result, creating: true)
            }
        }

        func fetch(owner: String?) -> CloudDirectory { directory }

        func save(_ directory: CloudDirectory, replacing previous: CloudDirectory) throws {
            guard self.directory == previous else { throw CloudFailure.changed }
            self.directory = directory
        }
    }
#endif
