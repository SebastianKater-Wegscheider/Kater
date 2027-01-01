import CryptoKit
import Foundation
import Security

/// One key per connection and profile. Only encrypted listings (including signed channel URLs) go to disk.
public actor Vault {
    private struct Entry: Codable {
        let account: Account
        let key: Data
        // Missing on earlier installs, which store the shelf at the original URL.
        var alternateShelf: Bool?
    }
    private let service: String
    private let directory: URL
    private var artworkFiles = [UUID: (Account, ArtworkFiles)]()
    private var audioFiles = [String: ArtworkFiles]()

    public init(service: String = "cloud.kater.player.sources") {
        #if KATER_TEST && os(macOS)
            // The login keychain can outlive the app sandbox.
            let service = service + ".test"
        #endif
        self.service = service
        #if os(tvOS)
            self.directory = URL.cachesDirectory.appending(component: service)
        #else
            self.directory = URL.applicationSupportDirectory.appending(component: service)
        #endif
    }

    private var migrated = false
    private var base: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
    }

    private func slot(_ id: UUID) -> String { "connection/" + id.uuidString }
    private func query(_ name: String) -> [String: Any] {
        var request = base
        request[kSecAttrAccount as String] = name
        return request
    }

    private func data(_ name: String) throws -> Data? {
        var request = query(name)
        request[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let bytes = item as? Data else { throw PlaybackIssue.keychain }
        return bytes
    }

    private func decode(_ bytes: Data) throws -> Entry {
        guard let entry = try? JSONDecoder().decode(Entry.self, from: bytes),
            entry.key.count == 32, entry.account.scope.id == entry.account.id
        else { throw PlaybackIssue.keychain }
        return entry
    }

    private func put(_ bytes: Data, in name: String, updating: Bool) throws {
        var request = query(name)
        let attrs: [String: Any] = [
            kSecValueData as String: bytes,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status: OSStatus
        if updating {
            status = SecItemUpdate(request as CFDictionary, attrs as CFDictionary)
        } else {
            request.merge(attrs) { _, rhs in rhs }
            status = SecItemAdd(request as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw PlaybackIssue.keychain }
    }

    private func delete(_ name: String) throws {
        let status = SecItemDelete(query(name) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw PlaybackIssue.keychain }
    }

    enum MigrationStep: CaseIterable { case read, copied, verified, retired }

    // The old record is the recovery copy until its exact bytes have been read back.
    // The UUID and encryption key stay unchanged. No cache or journal needs rewriting.
    func migrate(checkpoint: @Sendable (MigrationStep) throws -> Void = { _ in }) throws {
        guard !migrated else { return }
        for source in Source.allCases {
            guard let legacy = try data(source.rawValue) else { continue }
            let old = try decode(legacy)
            guard old.account.source == source else { throw PlaybackIssue.keychain }
            try checkpoint(.read)
            let destination = slot(old.account.id)
            let existing = try data(destination)
            if existing != legacy {
                // A readable, different record must never be overwritten.
                if let existing, (try? decode(existing)) != nil { throw PlaybackIssue.keychain }
                try put(legacy, in: destination, updating: existing != nil)
            }
            try checkpoint(.copied)
            guard let copy = try data(destination), copy == legacy,
                try decode(copy).account == old.account else { throw PlaybackIssue.keychain }
            try checkpoint(.verified)
            try delete(source.rawValue)
            try checkpoint(.retired)
        }
        migrated = true
        retryDownloadRemoval()
    }

    public func connectionIDs() throws -> [UUID] {
        try migrate()
        var request = base
        request[kSecReturnAttributes as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitAll
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess, let items = result as? [[String: Any]] else { throw PlaybackIssue.keychain }
        return items.compactMap { item in
            guard let name = item[kSecAttrAccount as String] as? String, name.hasPrefix("connection/") else { return nil }
            return UUID(uuidString: String(name.dropFirst("connection/".count)))
        }.sorted { $0.uuidString < $1.uuidString }
    }

    private func entry(_ id: UUID) throws -> Entry? {
        try migrate()
        guard let bytes = try data(slot(id)) else { return nil }
        let entry = try decode(bytes)
        guard entry.account.id == id else { throw PlaybackIssue.keychain }
        return entry
    }

    private func unique(_ source: Source) throws -> UUID? {
        let ids = try connectionIDs().filter { try entry($0)?.account.source == source }
        guard ids.count <= 1 else { throw PlaybackIssue.invalidData }
        return ids.first
    }

    public func restore(_ source: Source) throws -> (Account, Shelf)? {
        guard let id = try unique(source) else { return nil }
        return try restore(connection: id)
    }

    public func restore(connection id: UUID) throws -> (Account, Shelf)? {
        guard let entry = try entry(id) else { return nil }
        let source = entry.account.source
        let url = shelfURL(for: entry)
        var shelf = (try? Self.open(Data(contentsOf: url), key: entry.key)) ?? Shelf()
        if !source.isMediaServer, let data = try? Data(contentsOf: cache(id).appendingPathExtension("stars")),
            let box = try? AES.GCM.SealedBox(combined: data),
            let clear = try? AES.GCM.open(
                box, using: SymmetricKey(data: entry.key), authenticating: Data("stars".utf8)),
            let ids = try? JSONDecoder().decode(Set<String>.self, from: clear)
        {
            shelf.favourites = ids
        }
        return (entry.account, shelf)
    }

    /// Changing one star must not re-encode or re-encrypt an entire guide.
    public func saveFavourites(_ ids: Set<String>, for account: Account) throws {
        guard !account.source.isMediaServer else { throw PlaybackIssue.invalidData }
        let secret = try matchingEntry(for: account).key
        let box = try AES.GCM.seal(
            JSONEncoder().encode(ids), using: SymmetricKey(data: secret),
            authenticating: Data("stars".utf8))
        guard let data = box.combined else { throw PlaybackIssue.keychain }
        try store(data, at: cache(account.id).appendingPathExtension("stars"))
    }

    private func cache(_ accountID: UUID) -> URL {
        directory.appending(component: accountID.uuidString)
    }

    private func shelfURL(for entry: Entry) -> URL {
        let url = cache(entry.account.id)
        return entry.alternateShelf == true ? url.appendingPathExtension("alternate") : url
    }

    public func downloadDirectory(_ id: UUID) throws -> URL {
        guard try entry(id) != nil else { throw PlaybackIssue.rejected }
        return cache(id).appendingPathExtension("downloads")
    }

    // An original file or interrupted transfer can outlive a failed directory
    // removal. Journal only an opaque ID, never the media name or credentials.
    private func removalMarker(_ id: UUID) -> URL {
        cache(id).appendingPathExtension("pending-removal")
    }

    private func discardDownloads(_ id: UUID) {
        let files = FileManager.default
        do {
            try files.removeItem(at: cache(id).appendingPathExtension("downloads"))
        } catch CocoaError.fileNoSuchFile {
            // A previous attempt may already have removed the folder.
        } catch {
            try? store(Data(), at: removalMarker(id))
            return
        }
        try? files.removeItem(at: removalMarker(id))
    }

    private func retryDownloadRemoval() {
        guard let paths = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        else { return }
        for marker in paths where marker.pathExtension == "pending-removal" {
            guard let id = UUID(uuidString: marker.deletingPathExtension().lastPathComponent) else { continue }
            do {
                // Never infer that a connection is gone from a failed Keychain read.
                if try data(slot(id)) == nil {
                    discardDownloads(id)
                } else {
                    try? FileManager.default.removeItem(at: marker)
                }
            } catch { continue }
        }
    }

    private func discard(_ account: Account) {
        removeSubtitles(owner: account.id)
        discardDownloads(account.id)
        try? FileManager.default.removeItem(at: cache(account.id))
        try? FileManager.default.removeItem(at: cache(account.id).appendingPathExtension("alternate"))
        try? FileManager.default.removeItem(at: cache(account.id).appendingPathExtension("stars"))
        try? FileManager.default.removeItem(at: artworkURL(account.id))
        artworkFiles[account.id] = nil
        try? FileManager.default.removeItem(at: artworkURL(account.id).appendingPathExtension("images"))
        try? FileManager.default.removeItem(at: cache(account.id).appendingPathExtension("progress"))
    }

    private func artworkURL(_ id: UUID) -> URL {
        URL.cachesDirectory.appending(component: service).appending(component: id.uuidString + ".art")
    }

    private func images(for account: Account) throws -> ArtworkFiles {
        guard account.source.isMediaServer else { throw PlaybackIssue.unsupported }
        if let (owner, files) = artworkFiles[account.id], owner == account { return files }
        let files = try ArtworkFiles(folder: artworkURL(account.id).appendingPathExtension("images"),
            secret: matchingEntry(for: account).key)
        artworkFiles[account.id] = (account, files)
        return files
    }

    func cachedImage(_ key: ArtworkKey, for account: Account) throws -> Data? {
        try images(for: account).read(key, maxAge: key.tag?.isEmpty == false ? nil : 86_400)
    }

    func needsImage(_ key: ArtworkKey, for account: Account) throws -> Bool {
        try images(for: account).shouldPreload(key)
    }

    func saveImage(_ data: Data, key: ArtworkKey, for account: Account) throws {
        try Task.checkCancellation()
        try images(for: account).write(data, key: key, expiring: true)
    }

    func artwork(for account: Account) throws -> [ArtworkKey: Data] {
        let id = account.id
        let url = artworkURL(id)
        guard FileManager.default.fileExists(atPath: url.path) else { return [:] }
        let secret = try matchingEntry(for: account).key
        let box = try AES.GCM.SealedBox(combined: Data(contentsOf: url))
        let clear = try AES.GCM.open(
            box, using: SymmetricKey(data: secret),
            authenticating: Data(("art/" + id.uuidString).utf8))
        let saved = try PropertyListDecoder().decode([ArtworkKey: Data].self, from: clear)
        let modified = try url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        if let modified, (0..<86_400).contains(Date().timeIntervalSince(modified)) { return saved }
        return saved.filter { $0.key.tag?.isEmpty == false }
    }

    func saveArtwork(_ artwork: [ArtworkKey: Data], for account: Account) throws {
        try Task.checkCancellation()
        let id = account.id
        let secret = try matchingEntry(for: account).key
        let url = artworkURL(id)
        let box = try AES.GCM.seal(
            PropertyListEncoder().encode(artwork), using: SymmetricKey(data: secret),
            authenticating: Data(("art/" + id.uuidString).utf8))
        guard let data = box.combined else { throw PlaybackIssue.keychain }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    private func store(_ data: Data, at url: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
        var excluded = url
        var policy = URLResourceValues()
        policy.isExcludedFromBackup = true
        try? excluded.setResourceValues(policy)
    }

    private func serverKey(_ id: UUID) throws -> Data {
        guard let entry = try entry(id), entry.account.source.isMediaServer else { throw PlaybackIssue.keychain }
        return entry.key
    }

    private func matchingEntry(for account: Account) throws -> Entry {
        guard let entry = try entry(account.id) else { throw PlaybackIssue.keychain }
        // A refresh can outlive a credential renewal with the same UUID.
        // A local rename does not invalidate requests already in flight.
        var current = entry.account
        current.name = account.name
        guard current == account else { throw PlaybackIssue.rejected }
        return entry
    }

    func progress(_ id: UUID) throws -> ProgressArchive {
        let secret = try serverKey(id)
        let url = cache(id).appendingPathExtension("progress")
        guard FileManager.default.fileExists(atPath: url.path) else { return ProgressArchive() }
        let box = try AES.GCM.SealedBox(combined: Data(contentsOf: url))
        let clear = try AES.GCM.open(box, using: SymmetricKey(data: secret), authenticating: Data(id.uuidString.utf8))
        return try ProgressArchive.decode(clear)
    }

    func saveProgress(_ records: ProgressArchive, accountID id: UUID) throws {
        try write(records, id: id, key: serverKey(id))
    }

    private func write(_ records: ProgressArchive, id: UUID, key: Data) throws {
        let url = cache(id).appendingPathExtension("progress")
        if records.pending.isEmpty && records.acknowledged.isEmpty {
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            return
        }
        let box = try AES.GCM.seal(
            JSONEncoder().encode(records), using: SymmetricKey(data: key),
            authenticating: Data(id.uuidString.utf8))
        guard let encrypted = box.combined else { throw PlaybackIssue.keychain }
        try store(encrypted, at: url)
    }

    /// A delayed refresh cannot recreate a removed account or overwrite a replacement.
    public func update(_ account: Account, shelf: Shelf) throws {
        let current = try matchingEntry(for: account)
        try store(Self.seal(shelf, key: current.key), at: shelfURL(for: current))
    }

    public func save(_ account: Account, shelf: Shelf, replacing id: UUID? = nil) throws {
        try save(account, shelf: shelf, transferring: [:], replacing: id)
    }

    func save(
        _ account: Account, shelf: Shelf, transferring records: [String: ProgressRecord], replacing id: UUID?
    ) throws {
        if let current = try entry(account.id) {
            guard id == nil || id == account.id,
                current.account.canRenew(with: account) else { throw PlaybackIssue.rejected }
            // Stage the encrypted shelf without touching the active copy. One Keychain
            // update commits both the credentials and the choice of shelf. An interrupted
            // edit can leave only an unused file, overwritten on the next edit.
            let next = Entry(account: account, key: current.key, alternateShelf: current.alternateShelf != true)
            let bytes = try JSONEncoder().encode(next)
            let destination = shelfURL(for: next)
            try store(Self.seal(shelf, key: current.key), at: destination)
            do {
                try put(bytes, in: slot(account.id), updating: true)
            } catch {
                try? FileManager.default.removeItem(at: destination)
                throw error
            }
            artworkFiles[account.id] = nil
            try? FileManager.default.removeItem(at: shelfURL(for: current))
            return
        }
        let previous = try id.flatMap { try entry($0)?.account }
        guard id == nil || previous?.source == account.source else { throw PlaybackIssue.rejected }
        let key = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        let value = try JSONEncoder().encode(Entry(account: account, key: key))
        try store(Self.seal(shelf, key: key), at: cache(account.id))
        do {
            if !records.isEmpty { try write(ProgressArchive(pending: records), id: account.id, key: key) }
            try put(value, in: slot(account.id), updating: false)
        } catch {
            discard(account)
            throw error
        }
        if let previous {
            do {
                try remove(connection: previous.id)
            } catch {
                try remove(connection: account.id)
                throw error
            }
        }
    }

    public func rename(connection id: UUID, to name: String?) throws {
        guard let current = try entry(id) else { throw PlaybackIssue.keychain }
        var account = current.account
        account.name = name
        let value = try JSONEncoder().encode(Entry(account: account, key: current.key,
                                                   alternateShelf: current.alternateShelf))
        try put(value, in: slot(id), updating: true)
    }

    public func remove(_ source: Source) throws {
        if let id = try unique(source) { try remove(connection: id) }
    }

    public func remove(connection id: UUID) throws {
        guard let account = try entry(id)?.account else { return }
        // A crash between removing the credential and deleting the unencrypted
        // originals must leave enough information to retry on the next launch.
        if FileManager.default.fileExists(atPath: cache(id).appendingPathExtension("downloads").path) {
            try? store(Data(), at: removalMarker(id))
        }
        #if !KATER_IOS15 && (KATER_TEST || DEBUG)
        if account.source == .jellyfin { try delete(requestSlot(id)) }
        #endif
        try delete(slot(id))
        discard(account)
    }

    public func tmdbToken() throws -> String? {
        try data("tmdb/v1").flatMap { String(data: $0, encoding: .utf8) }
    }

    public func saveTMDBToken(_ token: String?) throws {
        let name = "tmdb/v1"
        guard let token else { try delete(name); return }
        _ = try TMDB(token: token)
        try put(Data(token.utf8), in: name, updating: data(name) != nil)
    }

    // Bookmarks and paths can reveal private filenames. Keep the whole file
    // catalogue in an authenticated box with a dedicated device-only key.
    private func documentKey(create: Bool, name: String = "files/v1") throws -> SymmetricKey? {
        if let key = try data(name) {
            guard key.count == 32 else { throw PlaybackIssue.keychain }
            return SymmetricKey(data: key)
        }
        guard create else { return nil }
        let key = SymmetricKey(size: .bits256)
        try put(key.withUnsafeBytes { Data($0) }, in: name, updating: false)
        return key
    }

    public func livePreferences() throws -> LivePreferences {
        let url = directory.appending(component: "live.v1")
        guard FileManager.default.fileExists(atPath: url.path) else { return .init() }
        guard let key = try documentKey(create: false, name: "live/v1") else { throw PlaybackIssue.keychain }
        let box = try AES.GCM.SealedBox(combined: Data(contentsOf: url))
        let clear = try AES.GCM.open(box, using: key, authenticating: Data("live/v1".utf8))
        return try JSONDecoder().decode(LivePreferences.self, from: clear)
    }

    public func saveLivePreferences(_ state: LivePreferences) throws {
        let url = directory.appending(component: "live.v1")
        if state == LivePreferences() {
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            try delete("live/v1")
            return
        }
        guard let key = try documentKey(create: true, name: "live/v1") else { throw PlaybackIssue.keychain }
        let sealed = try AES.GCM.seal(JSONEncoder().encode(state), using: key, authenticating: Data("live/v1".utf8))
        guard let data = sealed.combined else { throw PlaybackIssue.keychain }
        try store(data, at: url)
    }

    public func fileLibraries() throws -> [FileLibrary] {
        let url = directory.appending(component: "files.v1")
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        guard let key = try documentKey(create: false) else { throw PlaybackIssue.keychain }
        let box = try AES.GCM.SealedBox(combined: Data(contentsOf: url))
        let clear = try AES.GCM.open(box, using: key, authenticating: Data("files/v1".utf8))
        var libraries = try PropertyListDecoder().decode([FileLibrary].self, from: clear)
        var changed = false
        for index in libraries.indices where libraries[index].index.removeTMDBMatches() { changed = true }
        if changed { try saveFileLibraries(libraries) }
        return libraries
    }

    public func saveFileLibraries(_ libraries: [FileLibrary]) throws {
        let url = directory.appending(component: "files.v1")
        if libraries.isEmpty {
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            try delete("files/v1")
            return
        }
        guard let key = try documentKey(create: true) else { throw PlaybackIssue.keychain }
        let box = try AES.GCM.seal(PropertyListEncoder().encode(libraries), using: key,
            authenticating: Data("files/v1".utf8))
        guard let bytes = box.combined else { throw PlaybackIssue.keychain }
        try store(bytes, at: url)
    }

    // Keep the encoder's working set small on accounts with hundreds of
    // thousands of programmes. Only the single authenticated box reaches disk.
    private struct PackedGuide: Codable {
        var metadata: Shelf
        var blocks = [Data]()

        init(_ shelf: Shelf) throws {
            metadata = shelf
            metadata.channels = []
            var start = 0
            var listings = 0
            for i in shelf.channels.indices {
                listings += shelf.channels[i].programmes.count
                let end = i + 1
                guard listings >= 8192 || end - start >= 1024 || end == shelf.channels.count else { continue }
                let block: Data = try autoreleasepool {
                    let json = try JSONEncoder().encode(Array(shelf.channels[start..<end]))
                    return try (json as NSData).compressed(using: .lzfse) as Data
                }
                blocks.append(block)
                start = end
                listings = 0
            }
        }

        func unpack() throws -> Shelf {
            var shelf = metadata
            for block in blocks {
                try autoreleasepool {
                    let json = try (block as NSData).decompressed(using: .lzfse) as Data
                    shelf.channels += try JSONDecoder().decode([Channel].self, from: json)
                }
            }
            return shelf
        }
    }

    static func seal(_ shelf: Shelf, key: Data) throws -> Data {
        let clear: Data
        if shelf.channels.reduce(0, { $0 + $1.programmes.count }) > 65_536 {
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            clear = try encoder.encode(PackedGuide(shelf))
        } else {
            clear = try JSONEncoder().encode(shelf)
        }
        guard let result = try AES.GCM.seal(clear, using: SymmetricKey(data: key)).combined
        else { throw PlaybackIssue.keychain }
        return result
    }
    static func open(_ data: Data, key: Data) throws -> Shelf {
        let clear = try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: SymmetricKey(data: key))
        if clear.starts(with: "bplist00".utf8) {
            return try PropertyListDecoder().decode(PackedGuide.self, from: clear).unpack()
        }
        return try JSONDecoder().decode(Shelf.self, from: clear)
    }
}

public struct HouseholdProfile: Identifiable, Codable, Equatable, Sendable {
    public static let primary = HouseholdProfile(id: UUID(uuid: (0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0)), name: "Main", protected: false)
    public let id: UUID
    public let name: String
    public let protected: Bool
    public var scopeID: UUID? { id == Self.primary.id ? nil : id }
}

public enum ProfileError: LocalizedError {
    case invalid, incorrect, locked
    public var errorDescription: String? {
        switch self {
        case .invalid: "Use a unique name and an optional PIN of four to eight digits."
        case .incorrect: "Incorrect PIN."
        case .locked: "Too many attempts. Try again in a minute."
        }
    }
}

extension Vault {
    /// The profile selector only returns names and lock state. Verifiers and
    /// failed attempt counters stay in a device-only Keychain record.
    private struct HouseholdEntry: Codable {
        var profile: HouseholdProfile
        var secret: Data?
        var failures = 0
        var retry: Date?
    }
    private var profileSlot: String { "household/v1" }

    private func household() throws -> [HouseholdEntry] {
        guard let raw = try data(profileSlot) else { return [HouseholdEntry(profile: .primary)] }
        guard let entries = try? JSONDecoder().decode([HouseholdEntry].self, from: raw),
            entries.first?.profile.id == HouseholdProfile.primary.id,
            Set(entries.map(\.profile.id)).count == entries.count,
            entries.allSatisfy({ $0.profile.protected == ($0.secret != nil) })
        else { throw PlaybackIssue.keychain }
        return entries
    }

    private func storeHousehold(_ entries: [HouseholdEntry]) throws {
        try put(JSONEncoder().encode(entries), in: profileSlot, updating: data(profileSlot) != nil)
    }

    public func profiles() throws -> [HouseholdProfile] { try household().map(\.profile) }

    private func verifier(_ pin: String, _ id: UUID) -> Data {
        Data(SHA256.hash(data: Data((id.uuidString + "/" + pin).utf8)))
    }

    private func authenticate(_ id: UUID, pin: String) throws -> HouseholdProfile {
        var entries = try household()
        guard let index = entries.firstIndex(where: { $0.profile.id == id }) else { throw ProfileError.invalid }
        let profile = entries[index].profile
        guard let expected = entries[index].secret else { return profile }
        if let retry = entries[index].retry, retry > .now { throw ProfileError.locked }
        guard expected == verifier(pin, id) else {
            entries[index].failures += 1
            if entries[index].failures >= 5 {
                entries[index].retry = Date().addingTimeInterval(60)
                entries[index].failures = 0
            }
            try storeHousehold(entries)
            throw ProfileError.incorrect
        }
        if entries[index].failures != 0 || entries[index].retry != nil {
            entries[index].failures = 0
            entries[index].retry = nil
            try storeHousehold(entries)
        }
        return profile
    }

    public func editProfile(id: UUID? = nil, name: String, currentPIN: String = "", pin: String = "") throws -> HouseholdProfile {
        if let id { _ = try authenticate(id, pin: currentPIN) }
        let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var entries = try household()
        guard !label.isEmpty, label.count <= 48,
            !entries.contains(where: { $0.profile.id != id && $0.profile.name.searchKey == label.searchKey }),
            pin.isEmpty || ((4...8).contains(pin.count) && pin.allSatisfy { $0.isASCII && $0.isNumber })
        else { throw ProfileError.invalid }
        let profile = HouseholdProfile(id: id ?? UUID(), name: label, protected: !pin.isEmpty)
        let entry = HouseholdEntry(profile: profile, secret: pin.isEmpty ? nil : verifier(pin, profile.id))
        if let index = entries.firstIndex(where: { $0.profile.id == profile.id }) { entries[index] = entry }
        else { entries.append(entry) }
        try storeHousehold(entries)
        return profile
    }

    public func openProfile(_ id: UUID, pin: String) throws -> Vault {
        let selected = try authenticate(id, pin: pin)
        guard let scope = selected.scopeID else { return self }
        return Vault(service: service + ".profile." + scope.uuidString)
    }
}

extension Vault {
    private var subtitleSlot: String { "opensubtitles/access/v1" }

    func subtitleAccess() throws -> SubtitleAccess? {
        try data(subtitleSlot).map { try JSONDecoder().decode(SubtitleAccess.self, from: $0) }
    }

    func saveSubtitleAccess(_ access: SubtitleAccess?) throws {
        guard let access else { try delete(subtitleSlot); return }
        try put(JSONEncoder().encode(access), in: subtitleSlot, updating: data(subtitleSlot) != nil)
    }

    public func hasSubtitleAccess() throws -> Bool { try subtitleAccess() != nil }

    public func disconnectSubtitles() async throws {
        // Clear legacy credentials locally without sending the old application key.
        try saveSubtitleAccess(nil)
    }

    private func subtitleFolder(_ owner: UUID) -> URL {
        directory.appending(component: "captions-v1").appending(component: owner.uuidString)
    }

    private func subtitleKey(_ owner: UUID, create: Bool) throws -> SymmetricKey {
        let slot = "captions/v1/" + owner.uuidString
        if let bytes = try data(slot) {
            guard bytes.count == 32 else { throw PlaybackIssue.keychain }
            return SymmetricKey(data: bytes)
        }
        guard create else { throw PlaybackIssue.keychain }
        let key = SymmetricKey(size: .bits256)
        try put(key.withUnsafeBytes { Data($0) }, in: slot, updating: false)
        return key
    }

    /// A removal marker keeps automatic lookup from immediately spending
    /// another download on the next play. It contains no subtitle data.
    struct SavedSubtitle: Codable, Sendable {
        let track: SubtitleDownload?
        let removed: Bool
    }

    func subtitle(_ edition: SubtitleEdition) throws -> SavedSubtitle? {
        let file = subtitleFolder(edition.owner).appending(component: edition.key)
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        let box = try AES.GCM.SealedBox(combined: Data(contentsOf: file))
        let value = try AES.GCM.open(box, using: subtitleKey(edition.owner, create: false),
                                     authenticating: Data(edition.key.utf8))
        return try PropertyListDecoder().decode(SavedSubtitle.self, from: value)
    }

    func saveSubtitle(_ value: SavedSubtitle, for edition: SubtitleEdition) throws {
        try Task.checkCancellation()
        let folder = subtitleFolder(edition.owner)
        let url = folder.appending(component: edition.key)
        if value.track == nil && !value.removed {
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            return
        }
        let bytes = try PropertyListEncoder().encode(value)
        let box = try AES.GCM.seal(bytes, using: subtitleKey(edition.owner, create: true),
                                   authenticating: Data(edition.key.utf8))
        guard let data = box.combined else { throw PlaybackIssue.keychain }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try store(data, at: url)
    }

    public func removeSubtitles(owner: UUID) {
        try? FileManager.default.removeItem(at: subtitleFolder(owner))
        try? delete("captions/v1/" + owner.uuidString)
        if var access = try? subtitleAccess(), access.automatic.removeValue(forKey: owner) != nil { try? saveSubtitleAccess(access) }
    }
}

extension Vault {
    private var traktSlot: String { "trakt/key/v1" }
    private var traktURL: URL { directory.appending(component: "trakt.v1") }

    // Store the rotating token pair and the delivery journal atomically.
    // Only this profile's device-only Keychain key can reopen the snapshot.
    func traktRecord() throws -> TraktRecord? {
        guard FileManager.default.fileExists(atPath: traktURL.path) else { return nil }
        guard let key = try data(traktSlot), key.count == 32 else { throw PlaybackIssue.keychain }
        let box = try AES.GCM.SealedBox(combined: Data(contentsOf: traktURL))
        let bytes = try AES.GCM.open(box, using: SymmetricKey(data: key))
        var record = try PropertyListDecoder().decode(TraktRecord.self, from: bytes)
        if record.removeTMDBMatches() { try saveTrakt(record) }
        return record
    }

    func saveTrakt(_ record: TraktRecord?) throws {
        guard let record else {
            if FileManager.default.fileExists(atPath: traktURL.path) { try FileManager.default.removeItem(at: traktURL) }
            try delete(traktSlot)
            return
        }
        let key: SymmetricKey
        if let bytes = try data(traktSlot) {
            guard bytes.count == 32 else { throw PlaybackIssue.keychain }
            key = SymmetricKey(data: bytes)
        } else {
            key = SymmetricKey(size: .bits256)
            try put(key.withUnsafeBytes { Data($0) }, in: traktSlot, updating: false)
        }
        let bytes = try PropertyListEncoder().encode(record)
        let box = try AES.GCM.seal(bytes, using: key)
        guard let combined = box.combined else { throw PlaybackIssue.keychain }
        try store(combined, at: traktURL)
    }
}

extension Vault {
    // Audiobooks have their own namespace. They must never enter the video
    // account list, its resume journal, configuration exports or Top Shelf.
    private var listeningSlot: String { "audiobookshelf/access/v1" }
    private var listeningKey: String { "listening/key/v1" }

    func listeningAccess() throws -> Audiobookshelf.Access? {
        guard let data = try data(listeningSlot) else { return nil }
        return try JSONDecoder().decode(Audiobookshelf.Access.self, from: data)
    }

    private func listeningFile(_ id: UUID, _ part: String) -> URL {
        directory.appending(component: "listening-\(id.uuidString)-\(part)")
    }

    private func readListening<T: Decodable>(_ type: T.Type, id: UUID, part: String) throws -> T? {
        let path = listeningFile(id, part)
        guard FileManager.default.fileExists(atPath: path.path) else { return nil }
        guard let key = try documentKey(create: false, name: listeningKey) else { throw PlaybackIssue.keychain }
        let box = try AES.GCM.SealedBox(combined: Data(contentsOf: path))
        let clear = try AES.GCM.open(box, using: key, authenticating: Data(path.lastPathComponent.utf8))
        return try JSONDecoder().decode(type, from: clear)
    }

    private func writeListening<T: Encodable>(_ value: T, id: UUID, part: String) throws {
        let path = listeningFile(id, part)
        guard let key = try documentKey(create: true, name: listeningKey) else { throw PlaybackIssue.keychain }
        let box = try AES.GCM.seal(JSONEncoder().encode(value), using: key, authenticating: Data(path.lastPathComponent.utf8))
        guard let sealed = box.combined else { throw PlaybackIssue.keychain }
        try store(sealed, at: path)
    }

    func connectListening(_ access: Audiobookshelf.Access, books: [Audiobook], replacing id: UUID?) throws {
        let current = try listeningAccess()?.connection
        if current != id {
            // A reinstall can leave the Keychain entry without its app container.
            // Only a newly confirmed connection may replace that orphaned entry.
            guard id == nil, let current else { throw PlaybackIssue.keychain }
            for part in ["books", "positions"] {
                do {
                    _ = try FileManager.default.attributesOfItem(atPath: listeningFile(current, part).path)
                    throw PlaybackIssue.keychain
                } catch CocoaError.fileReadNoSuchFile { continue }
            }
        }
        #if !KATER_IOS15 && (KATER_TEST || DEBUG)
        if let current, current != access.connection { try delete(requestSlot(current)) }
        #endif
        try writeListening(books, id: access.connection, part: "books")
        try put(JSONEncoder().encode(access), in: listeningSlot, updating: current != nil)
        if let current, current != access.connection { discardAudio(.books(current)) }
    }

    func renewListening(_ access: Audiobookshelf.Access, previous: String) throws {
        guard let current = try listeningAccess(), current.connection == access.connection, current.token == previous
        else { throw PlaybackIssue.rejected }
        try put(JSONEncoder().encode(access), in: listeningSlot, updating: true)
    }

    public struct ListeningState: Sendable {
        public let connection: UUID
        public let client: Audiobookshelf
        public let address: String
        public let username: String
        public let books: [Audiobook]
        public let booksUpdated: Date?
        public let checkpoints: [String: ListeningCheckpoint]
    }

    public func listeningState(includeBooks: Bool) throws -> ListeningState? {
        guard let access = try listeningAccess() else { return nil }
        let id = access.connection
        let books = try includeBooks ? readListening([Audiobook].self, id: id, part: "books") : nil
        let updated = try? listeningFile(id, "books").resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        let checkpoints = try readListening([String: ListeningCheckpoint].self, id: id, part: "positions")
        return ListeningState(connection: id, client: Audiobookshelf(access, vault: self),
                              address: access.server.absoluteString, username: access.username,
                              books: books ?? [], booksUpdated: books == nil ? nil : updated, checkpoints: checkpoints ?? [:])
    }

    public func saveBooks(_ books: [Audiobook], connection: UUID) throws {
        guard try listeningAccess()?.connection == connection else { throw PlaybackIssue.rejected }
        try writeListening(books, id: connection, part: "books")
    }

    public func saveCheckpoints(_ values: [String: ListeningCheckpoint], connection: UUID) throws {
        guard try listeningAccess()?.connection == connection else { throw PlaybackIssue.rejected }
        try writeListening(values, id: connection, part: "positions")
    }

    func listeningDirectory(_ id: UUID) throws -> URL {
        guard try listeningAccess()?.connection == id else { throw PlaybackIssue.rejected }
        return listeningFile(id, "recordings")
    }

    public func bookDownloads(_ id: UUID) throws -> [String: BookDownload] {
        let root = try listeningDirectory(id)
        var downloads = try readListening([String: BookDownload].self, id: id, part: "downloads") ?? [:]
        for (key, var copy) in downloads {
            if let first = copy.verified.indices.first(where: { !copy.present(root, index: $0) }) {
                copy.verified.removeSubrange(first...)
                downloads[key] = copy
            }
        }
        return downloads
    }

    func saveBookDownload(_ copy: BookDownload, connection id: UUID) throws {
        _ = try listeningDirectory(id)
        var downloads = try readListening([String: BookDownload].self, id: id, part: "downloads") ?? [:]
        downloads[copy.book.id] = copy
        try writeListening(downloads, id: id, part: "downloads")
    }

    public func removeBookDownload(_ copy: BookDownload, connection id: UUID) throws {
        let root = try listeningDirectory(id)
        var downloads = try bookDownloads(id)
        guard downloads[copy.book.id]?.id == copy.id else { throw PlaybackIssue.missing }
        let folder = copy.directory(root)
        if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
        downloads[copy.book.id] = nil
        try writeListening(downloads, id: id, part: "downloads")
    }

    public func disconnectListening(_ id: UUID) throws {
        guard try listeningAccess()?.connection == id else { throw PlaybackIssue.rejected }
        for part in ["recordings", "downloads", "books", "positions"] {
            let path = listeningFile(id, part)
            if FileManager.default.fileExists(atPath: path.path) { try FileManager.default.removeItem(at: path) }
        }
        #if !KATER_IOS15 && (KATER_TEST || DEBUG)
        try delete(requestSlot(id))
        #endif
        try delete(listeningKey)
        try delete(listeningSlot)
        discardAudio(.books(id))
    }
}

extension Vault {
    /// Keep ownership reservations together so a second local profile cannot
    /// silently reuse a previously claimed cloud profile.
    public func cloudLinks() throws -> [UUID: CloudLink] {
        let url = directory.appending(component: "cloud.v1")
        guard FileManager.default.fileExists(atPath: url.path) else { return [:] }
        guard let key = try documentKey(create: false, name: "cloud/v1") else { throw PlaybackIssue.keychain }
        let box = try AES.GCM.SealedBox(combined: Data(contentsOf: url))
        let clear = try AES.GCM.open(box, using: key, authenticating: Data("cloud/v1".utf8))
        return try JSONDecoder().decode([UUID: CloudLink].self, from: clear)
    }

    public func saveCloudLink(_ link: CloudLink?, local: UUID) throws {
        var links = try cloudLinks()
        if let link {
            guard link.local == local, !links.values.contains(where: {
                $0.local != local && $0.owner == link.owner && $0.remote == link.remote
            }) else { throw CloudFailure.locked }
        }
        links[local] = link
        try storeCloudLinks(links)
    }

    /// An Apple Account change affects every profile on this installation.
    /// Read the latest acknowledgements inside the actor so that a delayed
    /// pause never recreates a removed link or overwrites a newer edit.
    public func suspendCloudLinks(local: UUID? = nil) throws {
        var links = try cloudLinks()
        var changed = false
        for id in links.keys where (local == nil || local == id) && links[id]?.suspended == false {
            links[id]?.suspended = true
            changed = true
        }
        if changed { try storeCloudLinks(links) }
    }

    private func storeCloudLinks(_ links: [UUID: CloudLink]) throws {
        if links.isEmpty {
            let url = directory.appending(component: "cloud.v1")
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            try delete("cloud/v1")
            return
        }
        guard let key = try documentKey(create: true, name: "cloud/v1") else { throw PlaybackIssue.keychain }
        let sealed = try AES.GCM.seal(JSONEncoder().encode(links), using: key,
            authenticating: Data("cloud/v1".utf8))
        guard let data = sealed.combined else { throw PlaybackIssue.keychain }
        try store(data, at: directory.appending(component: "cloud.v1"))
    }
}

/// Only these display fields leave the protected account record. Replacing
/// credentials creates a fresh identity, including when a key conceals the user.
public struct MusicConnection: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID { scope.id }
    public let scope: LibraryScope
    public let service: MusicService
    public let address: String
    public let name: String
    public let username: String?
    public var usesAPIKey: Bool { username == nil }
}

extension Vault {
    public struct MusicAccount: Sendable {
        public let connection: MusicConnection
        public let client: OpenSubsonic
    }

    private struct MusicRecord: Codable {
        let connection: MusicConnection
        var secret: String
        #if !KATER_IOS15 && (KATER_TEST || DEBUG)
        var catalogue: DroppedNeedle.Credential?
        var submissions: [DroppedNeedle.Activity]?
        #if !os(tvOS)
        var downloadKey: Data?
        #endif
        #endif

        func account(vault: Vault, profile: HouseholdProfile) throws -> MusicAccount {
            let credential: MusicCredential
            if let username = connection.username {
                credential = .password(username: username, password: secret)
            } else {
                credential = .apiKey(secret)
            }
            var limit: Int?
            #if KATER_TEST
            if connection.service == .droppedNeedle {
                limit = Bundle.main.object(forInfoDictionaryKey: "KaterDroppedNeedleMaxKbps") as? Int
            }
            #endif
            var client = try OpenSubsonic(scope: connection.scope, service: connection.service,
                                         address: connection.address, credential: credential, maxStreamKbps: limit)
            client.previews = AudioPreviews(vault: vault, owner: .music(connection.scope, profile))
            return MusicAccount(connection: connection, client: client)
        }
    }

    // One device-only Keychain update commits the accounts and the active
    // session key together. No secret goes into defaults or the queue file.
    private struct MusicLibrary: Codable {
        var records: [MusicRecord] = []
        let session: UUID
        let key: Data

        init(records: [MusicRecord] = []) {
            self.records = records
            self.session = UUID()
            self.key = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        }

        var ids: [UUID] { records.map(\.connection.id) }
    }

    private func musicSlot(_ profile: HouseholdProfile) -> String { "music/v1/" + profile.id.uuidString }

    private func musicLibrary(_ profile: HouseholdProfile) throws -> MusicLibrary? {
        guard let bytes = try data(musicSlot(profile)) else { return nil }
        guard let library = try? PropertyListDecoder().decode(MusicLibrary.self, from: bytes),
              !library.records.isEmpty, library.key.count == 32, Set(library.ids).count == library.records.count,
              library.records.allSatisfy({ $0.connection.scope.profileID == profile.scopeID })
        else { throw PlaybackIssue.keychain }
        return library
    }

    #if !KATER_IOS15 && (KATER_TEST || DEBUG)
    public struct CatalogueAccount: Sendable {
        public let credential: DroppedNeedle.Credential
        public let submissions: [DroppedNeedle.Activity]
    }

    /// The caller can only open the same profile's existing DroppedNeedle
    /// record. Rotating that connection discards both credentials together.
    public func catalogueAccount(_ connection: MusicConnection, profile: HouseholdProfile) throws -> CatalogueAccount? {
        try Task.checkCancellation()
        guard connection.service == .droppedNeedle, connection.scope.profileID == profile.scopeID,
              let record = try musicLibrary(profile)?.records.first(where: { $0.connection == connection })
        else { throw PlaybackIssue.rejected }
        guard let credential = record.catalogue else { return nil }
        return CatalogueAccount(credential: credential, submissions: record.submissions ?? [])
    }

    public func setCatalogue(_ credential: DroppedNeedle.Credential?, connection: MusicConnection,
                             profile: HouseholdProfile) throws {
        guard connection.service == .droppedNeedle, connection.scope.profileID == profile.scopeID,
              var library = try musicLibrary(profile),
              let index = library.records.firstIndex(where: { $0.connection == connection })
        else { throw PlaybackIssue.rejected }
        if let credential {
            guard credential.scope == connection.scope,
                  credential.root == URL(string: connection.address)?.deletingLastPathComponent(),
                  let login = connection.username?.trimmingCharacters(in: .whitespacesAndNewlines),
                  credential.username.caseInsensitiveCompare(login) == .orderedSame else { throw PlaybackIssue.rejected }
        }
        if credential == nil || library.records[index].catalogue?.userID != credential?.userID {
            library.records[index].submissions = nil
        }
        library.records[index].catalogue = credential
        try Task.checkCancellation()
        try put(PropertyListEncoder().encode(library), in: musicSlot(profile), updating: true)
    }

    /// Keep a small acknowledgement journal for ambiguous replies across
    /// relaunch. Full activity belongs to the service. Losing an old session
    /// or reconnecting must never overwrite a new account's record.
    public func rememberSubmission(_ item: DroppedNeedle.Activity, credential: DroppedNeedle.Credential,
                                   connection: MusicConnection, profile: HouseholdProfile) throws {
        guard var library = try musicLibrary(profile), connection.scope.profileID == profile.scopeID,
              let index = library.records.firstIndex(where: { $0.connection == connection }),
              library.records[index].catalogue?.token == credential.token, credential.scope == connection.scope
        else { throw PlaybackIssue.rejected }
        var entries = library.records[index].submissions ?? []
        entries.removeAll { $0.id == item.id }
        entries.insert(item, at: 0)
        library.records[index].submissions = Array(entries.prefix(8))
        try Task.checkCancellation()
        try put(PropertyListEncoder().encode(library), in: musicSlot(profile), updating: true)
    }
    #endif

    public func musicAccounts(for profile: HouseholdProfile) throws -> [MusicAccount] {
        try Task.checkCancellation()
        return try (musicLibrary(profile)?.records ?? []).map { try $0.account(vault: self, profile: profile) }
    }

    public func connectMusic(profile: HouseholdProfile, service: MusicService, address: String, credential: MusicCredential,
                             name: String, replacing id: UUID?, expected: [UUID]) async throws -> MusicAccount {
        try await connectMusic(profile: profile, service: service, address: address, credential: credential,
                               name: name, replacing: id, expected: expected) { try await $0.ping() }
    }

    func connectMusic(profile: HouseholdProfile, service: MusicService, address: String, credential: MusicCredential,
                      name: String, replacing id: UUID?, expected: [UUID],
                      validate: @Sendable (OpenSubsonic) async throws -> Void) async throws -> MusicAccount {
        try Task.checkCancellation()
        let root = try OpenSubsonic.address(address, service: service)
        let username: String?
        let secret: String
        switch credential {
        case .apiKey(let value): username = nil; secret = value
        case .password(let user, let value): username = user; secret = value
        }
        let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = service == .droppedNeedle ? "DroppedNeedle" : "Navidrome"
        let connection = MusicConnection(scope: LibraryScope(connectionID: UUID(), profileID: profile.scopeID),
                                         service: service, address: root.absoluteString,
                                         name: label.isEmpty ? fallback : label, username: username)
        let record = MusicRecord(connection: connection, secret: secret)
        let account = try record.account(vault: self, profile: profile)
        do {
            try await validate(account.client)
            try Task.checkCancellation()
            try changeMusic(profile, record: record, replacing: id, expected: expected)
            return account
        } catch {
            account.client.cancel()
            throw error
        }
    }

    /// Reauthenticate the same named account only. The caller cannot supply a
    /// new host, service, username or profile. Opaque keys use connectMusic
    /// instead, which rotates the identity and invalidates the old session.
    public func renewMusicPassword(for connection: MusicConnection, password: String,
                                   profile: HouseholdProfile, expected: [UUID]) async throws -> MusicAccount {
        try await renewMusicPassword(for: connection, password: password, profile: profile, expected: expected) {
            try await $0.ping()
        }
    }

    func renewMusicPassword(for connection: MusicConnection, password: String, profile: HouseholdProfile,
                            expected: [UUID], validate: @Sendable (OpenSubsonic) async throws -> Void) async throws -> MusicAccount {
        try Task.checkCancellation()
        guard !connection.usesAPIKey, connection.scope.profileID == profile.scopeID,
              let original = try musicLibrary(profile), original.ids == expected,
              let index = original.records.firstIndex(where: { $0.connection == connection })
        else { throw PlaybackIssue.rejected }
        var pending = original.records[index]
        pending.secret = password
        let account = try pending.account(vault: self, profile: profile)
        do {
            try await validate(account.client)
            try Task.checkCancellation()
            // The verification call yielded. Retain intervening catalogue
            // changes, but never overwrite another login, removal or profile.
            guard var live = try musicLibrary(profile), live.session == original.session,
                  live.ids == expected, live.records[index].connection == connection,
                  live.records[index].secret == original.records[index].secret
            else { throw PlaybackIssue.rejected }
            live.records[index].secret = password
            try put(PropertyListEncoder().encode(live), in: musicSlot(profile), updating: true)
            discardAudio(.music(connection.scope, profile))
            return account
        } catch {
            account.client.cancel()
            throw error
        }
    }

    public func removeMusic(profile: HouseholdProfile, id: UUID, expected: [UUID]) throws {
        try changeMusic(profile, record: nil, replacing: id, expected: expected)
    }

    private func changeMusic(_ profile: HouseholdProfile, record: MusicRecord?, replacing id: UUID?,
                             expected: [UUID]) throws {
        let current = try musicLibrary(profile)
        guard (current?.ids ?? []) == expected else { throw PlaybackIssue.rejected }
        var library = current ?? MusicLibrary()
        if let id {
            guard let index = library.records.firstIndex(where: { $0.connection.id == id })
            else { throw PlaybackIssue.rejected }
            if let record {
                guard record.connection.service == library.records[index].connection.service
                else { throw PlaybackIssue.rejected }
                library.records[index] = record
            } else {
                library.records.remove(at: index)
            }
            // Invalidate a previous user's queue in the same commit, even if
            // an interrupted cleanup leaves the old ciphertext on disk.
            library = MusicLibrary(records: library.records)
        } else if let record {
            library.records.append(record)
        }
        try Task.checkCancellation()
        if library.records.isEmpty {
            try delete(musicSlot(profile))
        } else {
            try put(PropertyListEncoder().encode(library), in: musicSlot(profile), updating: current != nil)
        }
        if let current, current.session != library.session {
            try? FileManager.default.removeItem(at: musicSessionURL(current))
            // Removing or replacing a source rotates this profile's session
            // key. Other profiles and the separate audiobook key are intact.
            for record in current.records { discardAudio(.music(record.connection.scope, profile)) }
            #if !os(tvOS) && !KATER_IOS15 && (KATER_TEST || DEBUG)
            if let id { try? FileManager.default.removeItem(at: musicFolder(id)) }
            #endif
        }
    }

    #if !os(tvOS) && !KATER_IOS15 && (KATER_TEST || DEBUG)
    private func musicFolder(_ id: UUID) -> URL {
        directory.appending(component: "music-files-" + id.uuidString)
    }

    public func downloadLibrary(_ source: MusicConnection, profile: HouseholdProfile, create: Bool) throws -> MusicDownloads? {
        if !create, !FileManager.default.fileExists(atPath: musicFolder(source.id).path) { return nil }
        guard var library = try musicLibrary(profile),
              let index = library.records.firstIndex(where: { $0.connection == source })
        else { throw PlaybackIssue.rejected }
        if library.records[index].downloadKey == nil {
            guard create else { return nil }
            library.records[index].downloadKey = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
            try put(PropertyListEncoder().encode(library), in: musicSlot(profile), updating: true)
        }
        guard let key = library.records[index].downloadKey, key.count == 32 else { throw PlaybackIssue.keychain }
        return MusicDownloads(owner: source, root: musicFolder(source.id), key: key)
    }
    #endif

    private func musicSessionURL(_ library: MusicLibrary) -> URL {
        directory.appending(component: "music-" + library.session.uuidString + ".session")
    }

    private func previewURL(_ owner: AudioPreviews.Owner) -> URL {
        URL.cachesDirectory.appending(component: service).appending(component: owner.folder)
    }

    func discardAudio(_ owner: AudioPreviews.Owner) {
        audioFiles[owner.folder] = nil
        try? FileManager.default.removeItem(at: previewURL(owner))
    }

    private func previews(for owner: AudioPreviews.Owner) throws -> ArtworkFiles {
        if case .music(let scope, let profile) = owner, scope.profileID != profile.scopeID { throw PlaybackIssue.rejected }
        if let files = audioFiles[owner.folder] { return files }
        let secret: Data
        switch owner {
        case .books(let id):
            guard try listeningAccess()?.connection == id,
                  let key = try documentKey(create: false, name: listeningKey) else { throw PlaybackIssue.rejected }
            secret = key.withUnsafeBytes { Data($0) }
        case .music(let scope, let profile):
            guard let library = try musicLibrary(profile),
                  library.records.contains(where: { $0.connection.scope == scope }) else { throw PlaybackIssue.rejected }
            secret = library.key
        }
        // Bind the encryption context to this source as well as the profile.
        let key = HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: secret),
            info: Data(owner.folder.utf8), outputByteCount: 32)
        let files = try ArtworkFiles(folder: previewURL(owner), secret: key.withUnsafeBytes { Data($0) },
                                     capacity: 24 * 1024 * 1024, countLimit: 256)
        audioFiles[owner.folder] = files
        return files
    }

    func audioPreview(_ key: ArtworkKey, owner: AudioPreviews.Owner, maxAge: TimeInterval) throws -> Data? {
        try previews(for: owner).read(key, maxAge: maxAge)
    }

    func saveAudioPreview(_ data: Data, key: ArtworkKey, owner: AudioPreviews.Owner) throws {
        try Task.checkCancellation()
        try previews(for: owner).write(data, key: key)
    }

    func discardAudioPreview(_ key: ArtworkKey, owner: AudioPreviews.Owner) {
        try? previews(for: owner).discard(key)
    }

    private static let musicSessionLimit = 2 * 1024 * 1024

    public func loadMusicSession(profile: HouseholdProfile, expected: [UUID]) throws -> Data? {
        try Task.checkCancellation()
        guard let library = try musicLibrary(profile) else { return nil }
        guard library.ids == expected else { throw PlaybackIssue.rejected }
        let url = musicSessionURL(library)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize
        guard let size, size <= Self.musicSessionLimit + 28 else { throw PlaybackIssue.invalidData }
        let box = try AES.GCM.SealedBox(combined: Data(contentsOf: url))
        return try AES.GCM.open(box, using: SymmetricKey(data: library.key),
                                authenticating: Data(url.lastPathComponent.utf8))
    }

    public func saveMusicSession(_ bytes: Data?, profile: HouseholdProfile, expected: [UUID]) throws {
        try Task.checkCancellation()
        guard let library = try musicLibrary(profile), library.ids == expected else { throw PlaybackIssue.rejected }
        let url = musicSessionURL(library)
        guard let bytes else {
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            return
        }
        guard bytes.count <= Self.musicSessionLimit else { throw PlaybackIssue.invalidData }
        let box = try AES.GCM.seal(bytes, using: SymmetricKey(data: library.key),
                                   authenticating: Data(url.lastPathComponent.utf8))
        guard let sealed = box.combined else { throw PlaybackIssue.keychain }
        try Task.checkCancellation()
        try store(sealed, at: url)
    }
}

#if !KATER_IOS15 && (KATER_TEST || DEBUG)
extension Vault {
    private func requestSlot(_ library: UUID) -> String { "requests/v1/" + library.uuidString }

    private func acceptsRequests(_ pair: RequestPair) throws -> Bool {
        switch pair.service {
        case .books: return try listeningAccess()?.connection == pair.library
        case .seerr: return try entry(pair.library)?.account.source == .jellyfin
        }
    }

    private func requestSession(_ library: UUID) throws -> RequestSession? {
        guard let bytes = try data(requestSlot(library)) else { return nil }
        let stored = try PropertyListDecoder().decode(RequestSession.self, from: bytes)
        guard stored.pair.library == library, try acceptsRequests(stored.pair) else { throw RequestFailure.changed }
        return stored
    }

    public func requestPair(library: UUID, profile: UUID) throws -> RequestPair? {
        guard let pair = try requestSession(library)?.pair, pair.profile == profile else { return nil }
        return pair
    }

    public func saveRequestLogin(_ login: PersonalCatalogue.SignIn, replacing old: RequestPair?, profile: UUID) throws {
        var session = login.session
        let pair = session.pair
        let current = try requestSession(pair.library)
        guard pair.profile == profile, current?.pair == old, try acceptsRequests(pair) else { throw RequestFailure.changed }
        if let old, old.userID == pair.userID, old.root == pair.root, old.profile == pair.profile, old.service == pair.service {
            session.pending = current?.pending ?? []
            session.editions = current?.editions
        }
        try Task.checkCancellation()
        try put(PropertyListEncoder().encode(session), in: requestSlot(pair.library), updating: current != nil)
    }

    public func requestCatalogue(_ pair: RequestPair, profile: UUID) throws -> PersonalCatalogue {
        guard profile == pair.profile, let session = try requestSession(pair.library),
              session.pair == pair else { throw RequestFailure.changed }
        let transport = try RequestTransport(service: pair.service, address: pair.root.absoluteString, secret: session.secret)
        return PersonalCatalogue(session: session, vault: self, transport: transport)
    }

    func verifyRequestPair(_ pair: RequestPair) throws {
        guard try requestSession(pair.library)?.pair == pair else { throw RequestFailure.changed }
    }

    // Compare and update in one actor turn. Two windows cannot both reserve
    // the same request, including while its first response is still in flight.
    func reserveRequest(_ item: PersonalRequest, from pair: RequestPair) throws {
        guard var session = try requestSession(pair.library), session.pair == pair else { throw RequestFailure.changed }
        guard !session.pending.contains(where: { $0.overlaps(item.item, seasons: item.seasons) }) else {
            throw RequestFailure.duplicate
        }
        guard session.pending.count < 64 else { throw RequestFailure.unavailable }
        session.pending.append(item)
        try Task.checkCancellation()
        try put(PropertyListEncoder().encode(session), in: requestSlot(pair.library), updating: true)
    }

    func reconcileRequests(_ pair: RequestPair, replacing ids: Set<String>, with reply: PersonalRequest?) throws {
        guard var session = try requestSession(pair.library), session.pair == pair else { throw RequestFailure.changed }
        let original = session.pending
        session.pending.removeAll { ids.contains($0.id) }
        if let reply, original.count != session.pending.count { session.pending.append(reply) }
        if original != session.pending {
            try put(PropertyListEncoder().encode(session), in: requestSlot(pair.library), updating: true)
        }
    }

    /// Reconcile both windows against the latest journal, including a request
    /// accepted by the server just before a response was lost or the app quit.
    func personalActivity(_ pair: RequestPair, rows: [PersonalRequest]) throws -> [PersonalRequest] {
        guard var session = try requestSession(pair.library), session.pair == pair else { throw RequestFailure.changed }
        let original = session.pending
        var editions = session.editions ?? [:]
        session.pending.removeAll { local in
            guard let confirmed = rows.first(where: { row in
                row.id == local.id || (local.state == .uncertain && row.overlaps(local.item, seasons: local.seasons))
            }) else { return false }
            if local.item.kind == .audiobook { editions[confirmed.id] = local.item }
            return true
        }
        if original != session.pending {
            session.editions = editions.isEmpty ? nil : editions
            try put(PropertyListEncoder().encode(session), in: requestSlot(pair.library), updating: true)
        }
        return session.pending + rows.map { $0.preserving(editions[$0.id]) }
    }

    public func disconnectRequests(_ pair: RequestPair) throws {
        try verifyRequestPair(pair)
        try delete(requestSlot(pair.library))
    }
}
#endif
