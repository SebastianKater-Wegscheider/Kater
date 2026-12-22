import AppKit
import MediaCore

/// Two local installations against a private in-memory store. No Apple Account required.
private actor Mock: CloudStore {
    var data = CloudDirectory(owner: "A")
    var writes = 0
    var error: CloudFailure?
    func fail(_ value: CloudFailure?) { error = value }
    func fetch(owner: String?) throws -> CloudDirectory {
        if let error { throw error }
        return data
    }
    func save(_ directory: CloudDirectory, replacing previous: CloudDirectory) throws {
        if let error { throw error }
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
            guard let draft = cloud.review(library, profile: profile) else { throw CloudFailure.locked }
            try await act(.confirm(draft))
        }
    }

    static func main() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let db = Mock()
        let key = "playback.audio"
        let one = Device(db)
        let two = Device(db)
        let a = try await one.boot()
        let b = try await two.boot()
        defer {
            a.cancel()
            b.cancel()
            for device in [one, two] { device.defaults.removePersistentDomain(forName: device.suite) }
        }
        one.defaults.set("de", forKey: key)
        two.defaults.set("de", forKey: "language.interface")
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
        two.defaults.set("it", forKey: key)
        try await one.act(.remove)
        try await two.act(.refresh, expecting: .removed)
        guard await db.data.profiles.isEmpty, await db.writes == 4, two.defaults.string(forKey: key) == "it",
            two.defaults.string(forKey: "language.interface") == "de"
        else { throw CloudFailure.changed }
        print("Offline peer retained its local edit without recreating the deleted cloud profile")
    }
}
