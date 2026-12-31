import AppKit
import MediaCore
import Security

/// Two local installations against a private in-memory store. No Apple Account required.
private actor Mock: CloudStore {
    var data = CloudDirectory(owner: "A")
    private var other = CloudDirectory(owner: "B")
    func switchAccount() { swap(&data, &other) }
    var writes = 0
    var reads = 0
    var full = false
    var error: CloudFailure?
    func fail(_ value: CloudFailure?) { error = value }
    func setFull(_ value: Bool) { full = value }
    func fetch(owner: String?) throws -> CloudDirectory {
        reads += 1
        if let owner, owner != data.owner { throw CloudFailure.account }
        if let error { throw error }
        return data
    }
    func save(_ directory: CloudDirectory, replacing previous: CloudDirectory) throws {
        if let error { throw error }
        if full { throw CloudFailure.storage }
        guard previous == data else { throw CloudFailure.changed }
        data = directory
        writes += 1
    }
}
@main @MainActor
private struct CheckCloud {
    @MainActor struct Device {
        let suite: String
        let vault: Vault
        let defaults: UserDefaults
        let library: Library
        let playback: Playback
        var cloud: CloudSession { library.cloud }
        init(_ mock: Mock) {
            suite = "cloud.kater.review." + UUID().uuidString
            vault = Vault(service: suite)
            defaults = UserDefaults(suiteName: suite)!
            library = Library(vault: vault, defaults: defaults, cloudStore: mock)
            playback = Playback()
        }
        func boot() async throws -> Task<Void, Never> {
            await library.restore()
            let task = Task { await cloud.run(library, playback: playback) }
            try await wait()
            return task
        }
        func cleanup() {
            defaults.removePersistentDomain(forName: suite)
            let services = [suite] + library.profiles.compactMap { profile in
                profile.scopeID.map { suite + ".profile." + $0.uuidString }
            }
            for service in services {
                SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: service] as CFDictionary)
                for root in [URL.applicationSupportDirectory, URL.cachesDirectory] {
                    try? FileManager.default.removeItem(at: root.appending(component: service))
                }
            }
        }
        func wait() async throws {
            for _ in 0..<250 {
                if cloud.loaded && !cloud.working { return }
                try await Task.sleep(for: .milliseconds(25))
            }
            throw CloudFailure.unavailable
        }
        func act(_ action: CloudSession.Action, expecting: CloudFailure? = nil) async throws {
            cloud.start(library, action)
            try await wait()
            guard cloud.failure == expecting else { throw cloud.failure ?? CloudFailure.changed }
        }
        func join(_ profile: CloudProfile) async throws {
            guard let latest = cloud.candidates.first(where: { $0.id == profile.id }),
                let draft = cloud.review(library, profile: latest) else { throw CloudFailure.locked }
            try await act(.confirm(draft))
        }

        func checkPaused() async throws {
            guard !cloud.active, cloud.current == nil, cloud.directory == nil else { throw CloudFailure.changed }
            // Pausing updates the UI synchronously and saves the link in a task.
            for _ in 0..<100 {
                if try await vault.cloudLinks()[library.profile.id]?.suspended == true { return }
                try await Task.sleep(for: .milliseconds(20))
            }
            throw CloudFailure.unavailable
        }
    }

    static func checkHousehold() async throws {
        let db = Mock()
        let device = Device(db)
        defer { device.cleanup() }
        let first = try await device.boot()
        defer { first.cancel() }
        let library = device.library
        let audio = "playback.audio"
        device.defaults.set("de", forKey: audio)
        try await device.act(.preview)
        let candidate = CloudProfile(name: "Robin")
        guard let stale = device.cloud.review(library, profile: candidate) else { throw CloudFailure.locked }
        try await device.act(.preview)
        let reads = await db.reads
        try await device.act(.confirm(stale), expecting: .changed)
        guard await db.reads == reads, await db.writes == 0,
            let initial = device.cloud.review(library, profile: candidate) else { throw CloudFailure.changed }
        try await device.act(.confirm(initial))
        guard let primary = device.cloud.current else { throw CloudFailure.changed }

        try await library.editProfile(existing: false, name: "Casey", currentPIN: "", pin: "")
        guard let other = library.profiles.first(where: { $0 != .primary }) else { throw CloudFailure.locked }
        try await library.switchProfile(to: other, pin: "", playback: device.playback)
        let second = try await device.boot()
        defer { second.cancel() }
        device.defaults.set("en", forKey: audio)
        try await device.act(.preview)
        guard device.cloud.candidates.isEmpty, device.cloud.review(library, profile: primary) == nil,
            let new = device.cloud.review(library, profile: CloudProfile(name: "Robin")) else { throw CloudFailure.locked }
        try await device.act(.confirm(new))
        guard let peer = device.cloud.current, peer.id != primary.id,
            let old = device.cloud.review(library, profile: peer) else { throw CloudFailure.changed }

        try await library.editProfile(existing: true, name: other.name, currentPIN: "", pin: "1234")
        try await device.checkPaused()
        let before = await db.reads
        try await device.act(.preview)
        guard await db.reads == before, try await device.vault.cloudLinks()[HouseholdProfile.primary.id]?.suspended == false
        else { throw CloudFailure.changed }
        try await library.editProfile(existing: true, name: other.name, currentPIN: "1234", pin: "")
        try await device.act(.preview)
        try await device.act(.confirm(old), expecting: .changed)
        try await device.join(peer)

        // Change accounts and switch profiles before the suspension reaches disk.
        let prior = await db.reads
        device.cloud.pause(library, accountChanged: true)
        try await library.switchProfile(to: .primary, pin: "", playback: device.playback)
        let resumed = try await device.boot()
        defer { resumed.cancel() }
        let saved = try await device.vault.cloudLinks()
        guard !device.cloud.active, await db.reads == prior, await db.writes == 2,
            saved.count == 2, saved.values.allSatisfy(\.suspended), device.defaults.string(forKey: audio) == "de"
        else { throw CloudFailure.changed }
        try await device.act(.preview)
        guard device.cloud.candidates == [primary] else { throw CloudFailure.locked }
        try await device.join(primary)
        try await device.act(.remove)
        guard await db.data.profiles == [peer.id: peer], try await device.vault.cloudLinks()[other.id]?.suspended == true
        else { throw CloudFailure.changed }
        print("Two local profiles stayed isolated across protection, stale review, account change and deletion")
    }

    static func checkFileRewind(_ device: Device) async throws {
        enum Failure: Error { case appliedStalePosition(Double?) }
        let url = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString + ".mp4")
        try Data(repeating: 1, count: 8192).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let library = device.library
        var folder = try await FileLibrary(opening: url)
        guard let video = folder.index.videos.first else { throw CloudFailure.unavailable }
        folder.index.choices[video.id, default: .init()].seconds = 1122
        library.store(folder)
        await library.flushFiles()
        let profile = CloudProfile(name: "Robin")
        var link = CloudLink(owner: "A", local: library.profile.id, remote: profile.id, categories: [.files])
        let scope = UUID().uuidString
        link.folders[scope] = folder.id
        let initial = try CloudPlan(local: library.cloudSnapshot(profile, link: link),
            remote: profile, link: link, device: .mac)
        link.acknowledged = initial.applied
        // The peer has moved forward since the last shared position.
        var peer = CloudSnapshot()
        folder.index.choices[video.id]?.seconds = 1250
        peer.readFolder(folder, scope: scope, profile: initial.result)
        let remote = try CloudPlan(local: peer, remote: initial.result, link: link, device: .phone).result
        let snapshot = library.cloudSnapshot(remote, link: link)
        let revision = library.fileRevision
        let plan = try CloudPlan(local: snapshot, remote: remote, link: link, device: .mac)

        // Reproduce a local seek while other categories are still saving.
        library.recordFile(try await folder.open(video), seconds: 370)
        await library.flushFiles()
        do {
            try await library.applyCloudFiles(plan, snapshot: snapshot, revision: revision)
            let position = library.fileLibraries.first?.index.choices[video.id]?.seconds
            library.removeFiles(folder.id)
            await library.flushFiles()
            throw Failure.appliedStalePosition(position)
        } catch CloudFailure.changed {}
        guard library.fileLibraries.first?.index.choices[video.id]?.seconds == 370,
            try await device.vault.fileLibraries().first?.index.choices[video.id]?.seconds == 370
        else { throw CloudFailure.changed }
        let current = library.cloudSnapshot(remote, link: link)
        let currentRevision = library.fileRevision
        let retry = try CloudPlan(local: current, remote: remote, link: link, device: .mac)
        guard retry.conflicts.count == 1, let key = retry.conflicts.first,
            key.kind == .position, remote.records[key]?.value == .position(1250)
        else { throw CloudFailure.changed }
        let resolved = try CloudPlan(local: current, remote: remote, link: link, device: .mac,
            choices: [key: .local])
        guard resolved.uploads == [key], resolved.result.records[key]?.value == .position(370)
        else { throw CloudFailure.changed }
        // The alternative is still available when explicitly chosen on a fresh snapshot.
        let accept = try CloudPlan(local: current, remote: remote, link: link, device: .mac,
            choices: [key: .remote])
        try await library.applyCloudFiles(accept, snapshot: current, revision: currentRevision)
        guard library.fileLibraries.first?.index.choices[video.id]?.seconds == 1250,
            try await device.vault.fileLibraries().first?.index.choices[video.id]?.seconds == 1250
        else { throw CloudFailure.changed }
        library.removeFiles(folder.id)
        await library.flushFiles()
        print("A delayed file update preserved a local rewind for explicit conflict resolution")
    }

    static func main() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        try await checkHousehold()
        let db = Mock()
        let key = "playback.audio"
        let one = Device(db)
        let two = Device(db)
        let a = try await one.boot()
        let b = try await two.boot()
        defer {
            a.cancel()
            b.cancel()
            for device in [one, two] { device.cleanup() }
        }
        one.defaults.set("de", forKey: key)
        two.defaults.set("de", forKey: "language.interface")
        guard await db.reads == 0, await db.writes == 0, !one.cloud.active, !two.cloud.active else {
            throw CloudFailure.changed
        }
        try await checkFileRewind(one)
        try await one.act(.preview)
        guard let draft = one.cloud.review(one.library, profile: CloudProfile(name: "Robin")) else {
            throw CloudFailure.locked
        }
        await db.fail(.offline)
        try await one.act(.confirm(draft), expecting: .offline)
        guard await db.writes == 0 else { throw CloudFailure.changed }
        await db.fail(nil)
        try await one.act(.confirm(draft))
        guard await db.writes == 1, let profile = one.cloud.current else { throw CloudFailure.changed }
        try await two.act(.preview)
        // Backing out before joining must not associate the second device.
        guard two.cloud.review(two.library, profile: profile) != nil, two.cloud.link == nil,
            try await two.vault.cloudLinks().isEmpty, await db.writes == 1 else { throw CloudFailure.changed }
        try await two.act(.preview)
        try await two.join(profile)
        guard two.defaults.string(forKey: key) == "de", await db.writes == 1 else { throw CloudFailure.changed }
        print("Two isolated libraries linked without a second upload")
        two.defaults.set("en", forKey: key)
        await db.fail(.offline)
        try await two.act(.refresh, expecting: .offline)
        guard two.cloud.pending == 1 else { throw CloudFailure.changed }
        await db.fail(nil)
        one.defaults.set("fr", forKey: key)
        try await one.act(.refresh)
        try await two.act(.refresh)
        guard two.cloud.conflicts == 1, let remote = two.cloud.current,
            var compare = two.cloud.review(two.library, profile: remote)
        else { throw CloudFailure.changed }
        compare.choices[.preference(.audio)] = .local
        try await two.act(.confirm(compare))
        try await one.act(.refresh)
        try await two.act(.refresh)
        guard one.defaults.string(forKey: key) == "en", await db.writes == 3 else { throw CloudFailure.changed }
        print("Offline conflict, explicit selection and idempotent retry passed")
        let lastSuccess = two.cloud.link?.lastSuccess
        two.defaults.set("es", forKey: key)
        await db.setFull(true)
        try await two.act(.refresh, expecting: .storage)
        guard two.cloud.pending == 1, two.cloud.link?.lastSuccess == lastSuccess,
            await db.writes == 3 else { throw CloudFailure.changed }
        await db.setFull(false)
        await db.switchAccount()
        try await two.act(.refresh, expecting: .account)
        try await two.checkPaused()
        let reads = await db.reads
        try await two.act(.refresh, expecting: .account)
        guard await db.reads == reads, await db.writes == 3 else { throw CloudFailure.changed }
        try await two.act(.preview)
        guard !two.cloud.active, two.cloud.candidates.isEmpty, await db.writes == 3,
            await db.data.profiles.isEmpty else { throw CloudFailure.changed }
        await db.switchAccount()
        try await two.act(.preview)
        guard !two.cloud.active, await db.writes == 3 else { throw CloudFailure.changed }
        try await two.join(profile)
        try await two.act(.refresh)
        guard two.cloud.active, two.cloud.pending == 0, await db.writes == 4 else { throw CloudFailure.changed }
        try await one.act(.refresh)
        guard one.defaults.string(forKey: key) == "es" else { throw CloudFailure.changed }
        print("Storage failure and account suspension retained the edit until explicit reconnection")

        two.cloud.pause(two.library, accountChanged: false)
        try await two.checkPaused()
        try await two.act(.preview)
        try await two.join(profile)
        guard two.cloud.active, await db.writes == 4 else { throw CloudFailure.changed }
        two.defaults.set("it", forKey: key)
        await db.setFull(true)
        try await one.act(.remove, expecting: .storage)
        guard one.cloud.link?.removing == true, await db.data.profiles.count == 1,
            await db.writes == 4 else { throw CloudFailure.changed }
        await db.setFull(false)
        try await one.act(.remove)
        try await two.act(.refresh, expecting: .removed)
        guard await db.data.profiles.isEmpty, await db.writes == 5, two.defaults.string(forKey: key) == "it",
            two.defaults.string(forKey: "language.interface") == "de"
        else { throw CloudFailure.changed }
        print("Offline peer retained its local edit without recreating the deleted cloud profile")
    }
}
