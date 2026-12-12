import CryptoKit
import Foundation
import Security

/// One key per source. Only encrypted listings (including signed channel URLs) go to disk.
public actor Vault {
    private struct Entry: Codable {
        let account: Account
        let key: Data
    }
    private let service: String
    private let directory: URL

    public init(service: String = "cloud.kater.player.sources") {
        self.service = service
        #if os(tvOS)
            self.directory = URL.cachesDirectory.appending(component: service)
        #else
            self.directory = URL.applicationSupportDirectory.appending(component: service)
        #endif
    }

    private func query(_ source: Source) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecAttrAccount as String: source.rawValue,
        ]
    }

    private func entry(_ source: Source) throws -> Entry? {
        var request = query(source)
        request[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else { throw PlaybackIssue.keychain }
        return try JSONDecoder().decode(Entry.self, from: data)
    }

    public func restore(_ source: Source) throws -> (Account, Shelf)? {
        guard let entry = try entry(source) else { return nil }
        let url = directory.appending(component: entry.account.id.uuidString)
        let shelf = (try? Self.open(Data(contentsOf: url), key: entry.key)) ?? Shelf()
        return (entry.account, shelf)
    }

    public func save(_ account: Account, shelf: Shelf) throws {
        let previous = try entry(account.source)
        let key: Data
        if let previous, previous.account.id == account.id {
            key = previous.key
        } else {
            key = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        }
        let ciphertext = try Self.seal(shelf, key: key)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(component: account.id.uuidString)
        try ciphertext.write(to: url, options: .atomic)
        var excluded = url
        var policy = URLResourceValues()
        policy.isExcludedFromBackup = true
        try? excluded.setResourceValues(policy)
        if previous?.account.id == account.id { return }
        let value = try JSONEncoder().encode(Entry(account: account, key: key))
        var request = query(account.source)
        let attrs: [String: Any] = [
            kSecValueData as String: value,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let result: OSStatus
        if let previous {
            result = SecItemUpdate(request as CFDictionary, attrs as CFDictionary)
            if result == errSecSuccess {
                try? FileManager.default.removeItem(at: directory.appending(component: previous.account.id.uuidString))
            }
        } else {
            request.merge(attrs) { _, rhs in rhs }
            result = SecItemAdd(request as CFDictionary, nil)
        }
        guard result == errSecSuccess else {
            try? FileManager.default.removeItem(at: url)
            throw PlaybackIssue.keychain
        }
    }

    public func remove(_ source: Source) throws {
        let account = try entry(source)?.account
        let status = SecItemDelete(query(source) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw PlaybackIssue.keychain }
        if let account {
            try? FileManager.default.removeItem(at: directory.appending(component: account.id.uuidString))
        }
    }

    static func seal(_ shelf: Shelf, key: Data) throws -> Data {
        guard let result = try AES.GCM.seal(JSONEncoder().encode(shelf), using: SymmetricKey(data: key)).combined
        else { throw PlaybackIssue.keychain }
        return result
    }
    static func open(_ data: Data, key: Data) throws -> Shelf {
        let clear = try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: SymmetricKey(data: key))
        return try JSONDecoder().decode(Shelf.self, from: clear)
    }
}
