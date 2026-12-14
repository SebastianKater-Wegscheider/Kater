import CryptoKit
import Foundation

/// A first-install snapshot. Accounts, sessions, cache keys and protected IPTV
/// URLs are never encoded here. A missing setting means "no local choice".
public struct ConfigurationSnapshot: Codable, Equatable, Sendable {
    public enum Preference: String, CaseIterable, Codable, Sendable {
        case rows = "browse.rows"
        case rotate = "browse.rotate"
        case search = "browse.search"
        case audio = "playback.audio"
        case subtitles = "playback.subtitles"
        case autoplay = "playback.autoplay"

        fileprivate var isToggle: Bool { self == .rotate || self == .autoplay }
    }

    public enum Value: Codable, Equatable, Sendable {
        case text(String)
        case toggle(Bool)
    }

    public struct Connection: Codable, Equatable, Sendable {
        public enum Identity: Codable, Equatable, Sendable {
            case jellyfin(server: URL, userID: String)
            case playlist(Data)
            case xtream(Data)
        }

        public let identity: Identity
        public let guide: Data?
        /// IPTV.channel prefixes this hash with a different UUID on every installation.
        public fileprivate(set) var favourites: Set<String>

        fileprivate init(_ account: Account, favourites: Set<String>, key: SymmetricKey) throws {
            // The caller supplies the same private matching key for both snapshots.
            // Length-delimited fields prevent ambiguous provider/user combinations.
            func fingerprint(_ components: String...) throws -> Data {
                let bytes = try JSONEncoder().encode(components)
                return Data(HMAC<SHA256>.authenticationCode(for: bytes, using: key))
            }

            let server = account.address.appendingPathComponent("")
            switch account.source {
            case .jellyfin:
                guard !account.userID.isEmpty, !account.secret.isEmpty else { throw PlaybackIssue.rejected }
                identity = .jellyfin(server: server, userID: account.userID)
                guide = nil
                self.favourites = []
                return
            case .playlist:
                identity = .playlist(try fingerprint("playlist", account.address.absoluteString))
            case .xtream:
                identity = .xtream(try fingerprint("xtream", server.absoluteString, account.username))
            }
            guide = try account.guide.map { try fingerprint("guide", $0.absoluteString) }
            let prefix = account.id.uuidString + "/"
            self.favourites = Set(favourites.compactMap { id in
                guard id.hasPrefix(prefix) else { return nil }
                let hash = id.dropFirst(prefix.count)
                guard hash.count == 32, hash.allSatisfy(\.isHexDigit) else { return nil }
                return String(hash)
            })
        }

        fileprivate func matches(_ account: Account, key: SymmetricKey) throws -> Bool {
            let other = try Connection(account, favourites: [], key: key)
            return identity == other.identity && guide == other.guide
        }
    }

    public fileprivate(set) var preferences: [Preference: Value] = [:]
    public fileprivate(set) var sources: [Source: Connection] = [:]

    public init(
        accounts: [Source: Account], shelves: [Source: Shelf], temporary: Set<Source>,
        defaults: UserDefaults, matchingKey: SymmetricKey
    ) throws {
        for (source, account) in accounts where !temporary.contains(source) {
            guard source == account.source, let shelf = shelves[source] else { throw PlaybackIssue.invalidData }
            sources[source] = try Connection(account, favourites: shelf.favourites, key: matchingKey)
        }
        for field in Preference.allCases {
            let stored = defaults.object(forKey: field.rawValue)
            if field.isToggle, let flag = stored as? Bool {
                preferences[field] = .toggle(flag)
            } else if !field.isToggle, let text = stored as? String {
                preferences[field] = .text(text)
            }
        }
    }

    /// Write only accepted changes, leaving device settings and later edits alone.
    public func applyPreferences(since previous: Self, to defaults: UserDefaults) {
        for (field, value) in preferences where previous.preferences[field] != value {
            switch value {
            case .toggle(let flag) where field.isToggle: defaults.set(flag, forKey: field.rawValue)
            case .text(let text) where !field.isToggle: defaults.set(text, forKey: field.rawValue)
            default: continue
            }
        }
    }

    public func favourites(for account: Account, matchingKey: SymmetricKey) throws -> Set<String> {
        guard let source = sources[account.source], try source.matches(account, key: matchingKey)
        else { throw PlaybackIssue.rejected }
        let prefix = account.id.uuidString + "/"
        return Set(source.favourites.map { prefix + $0 })
    }
}

/// Persist only unfinished work. Replaying a whole snapshot on a retry could
/// undo a local language change or put a removed favourite back.
public struct ConfigurationImport: Codable, Sendable {
    public enum Choice { case local, incoming }

    public struct PreferenceConflict: Codable, Sendable {
        public let local: ConfigurationSnapshot.Value
        public let incoming: ConfigurationSnapshot.Value
    }

    public struct PendingSource: Codable, Sendable {
        public let local: ConfigurationSnapshot.Connection?
        public let incoming: ConfigurationSnapshot.Connection
        public fileprivate(set) var needsChoice: Bool
    }

    public private(set) var conflicts: [ConfigurationSnapshot.Preference: PreferenceConflict] = [:]
    public private(set) var pending: [Source: PendingSource] = [:]
    public var isComplete: Bool { conflicts.isEmpty && pending.isEmpty }

    /// Only for the first import. Later sync must propagate removals, not union stars again.
    public init(from incoming: ConfigurationSnapshot, into target: inout ConfigurationSnapshot) {
        for (field, value) in incoming.preferences {
            if let local = target.preferences[field], local != value {
                conflicts[field] = PreferenceConflict(local: local, incoming: value)
            } else {
                target.preferences[field] = value
            }
        }
        for (source, connection) in incoming.sources {
            var local = target.sources[source]
            var needsChoice = local != nil
            if var current = local, current.identity == connection.identity {
                current.favourites.formUnion(connection.favourites)
                target.sources[source] = current
                // A missing guide never clears a configured one. Adding a guide
                // requires the protected URL, even on an already connected source.
                guard let guide = connection.guide, guide != current.guide else { continue }
                needsChoice = current.guide != nil
                local = current
            }
            pending[source] = PendingSource(local: local, incoming: connection, needsChoice: needsChoice)
        }
    }

    public mutating func resolve(
        _ field: ConfigurationSnapshot.Preference, using choice: Choice, into target: inout ConfigurationSnapshot
    ) {
        guard let conflict = conflicts.removeValue(forKey: field), choice == .incoming,
            target.preferences[field] == conflict.local
        else { return }
        target.preferences[field] = conflict.incoming
    }

    /// A replacement stays staged until its own access is available. Discard
    /// pending access explicitly when disconnecting a source on this device.
    public mutating func resolve(_ source: Source, using choice: Choice) {
        switch choice {
        case .local: pending[source] = nil
        case .incoming: pending[source]?.needsChoice = false
        }
    }

    /// Supply an independently authenticated account after successful sign-in
    /// or IPTV validation. No access token is recovered from the snapshot.
    @discardableResult
    public mutating func resume(
        with account: Account, matchingKey: SymmetricKey, into target: inout ConfigurationSnapshot
    ) throws -> Bool {
        let source = account.source
        guard let step = pending[source], !step.needsChoice,
            try step.incoming.matches(account, key: matchingKey)
        else { return false }
        let current = target.sources[source]
        guard current?.identity == step.local?.identity, current?.guide == step.local?.guide else { return false }
        var incoming = step.incoming
        if let current, current.identity == incoming.identity {
            // Favourites were already merged before waiting for the guide.
            incoming.favourites = current.favourites
        } else if current != step.local {
            // The user edited the old source after confirming the replacement.
            pending[source] = PendingSource(local: current, incoming: incoming, needsChoice: true)
            return false
        }
        target.sources[source] = incoming
        pending[source] = nil
        return true
    }
}
