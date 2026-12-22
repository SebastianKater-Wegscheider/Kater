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
        case skipIntros = "playback.skipIntros"

        case introMode = "playback.introMode"
        case recapMode = "playback.recapMode"
        case creditsMode = "playback.creditsMode"
        case hideSpoilers = "browse.hideSpoilers"
        case smartResume = "playback.smartResume"

        fileprivate var isToggle: Bool {
            switch self {
            case .rotate, .autoplay, .skipIntros, .hideSpoilers, .smartResume: true
            default: false
            }
        }
    }

    public enum Value: Codable, Equatable, Sendable {
        case text(String)
        case toggle(Bool)
    }

    public struct Connection: Codable, Equatable, Sendable {
        public enum Identity: Codable, Hashable, Sendable {
            case jellyfin(server: URL, userID: String)
            case emby(Data)
            case plex(Data)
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
            case .plex:
                guard let link = account.plexLink, !account.userID.isEmpty, !account.secret.isEmpty else { throw PlaybackIssue.rejected }
                identity = .plex(try fingerprint("plex", link.serverID, account.userID))
                guide = nil
                self.favourites = []
                return
            case .emby:
                guard !account.userID.isEmpty, !account.secret.isEmpty else { throw PlaybackIssue.rejected }
                identity = .emby(try fingerprint("emby", server.absoluteString, account.userID))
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

    /// Version 2 uses opaque references. Only the target device can resolve its
    /// references to local Keychain IDs. An absent version is the build 31 format.
    public struct Record: Codable, Equatable, Sendable {
        public let source: Source
        public let profile: Data?
        public fileprivate(set) var connection: Connection
    }
    public private(set) var version: Int?
    public fileprivate(set) var records: [Data: Record] = [:]

    private enum CodingKeys: CodingKey { case version, records, sources, preferences }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        version = try values.decodeIfPresent(Int.self, forKey: .version)
        preferences = try values.decode([Preference: Value].self, forKey: .preferences)
        switch version {
        case nil, 1: sources = try values.decode([Source: Connection].self, forKey: .sources)
        case 2:
            records = try values.decode([Data: Record].self, forKey: .records)
            guard records.keys.allSatisfy({ $0.count == 32 }) else { throw PlaybackIssue.invalidData }
        default: throw PlaybackIssue.invalidData
        }
    }

    private static func reference(_ id: UUID, key: SymmetricKey, domain: String) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: Data((domain + id.uuidString).utf8), using: key))
    }

    public static func reference(for account: Account, key: SymmetricKey) -> Data {
        reference(account.id, key: key, domain: "connection/")
    }

    fileprivate static func record(_ account: Account, favourites: Set<String>, key: SymmetricKey) throws -> Record {
        try Record(source: account.source, profile: account.profileID.map { reference($0, key: key, domain: "profile/") },
            connection: Connection(account, favourites: favourites, key: key))
    }

    public init(
        connections: [Account], libraries: [UUID: Shelf], ephemeral: Set<UUID>,
        defaults: UserDefaults, matchingKey: SymmetricKey
    ) throws {
        try self.init(accounts: [:], shelves: [:], temporary: [], defaults: defaults, matchingKey: matchingKey)
        version = 2
        for account in connections where !ephemeral.contains(account.id) {
            let ref = Self.reference(for: account, key: matchingKey)
            guard records[ref] == nil, let shelf = libraries[account.id] else { throw PlaybackIssue.invalidData }
            records[ref] = try Self.record(account, favourites: shelf.favourites, key: matchingKey)
        }
    }

    fileprivate var allRecords: [Data: Record] {
        if version == 2 { return records }
        return Dictionary(uniqueKeysWithValues: sources.map { source, connection in
            let key = Data(SHA256.hash(data: Data(("legacy/" + source.rawValue).utf8)))
            return (key, Record(source: source, profile: nil, connection: connection))
        })
    }

    fileprivate mutating func upgrade() {
        records = allRecords
        sources = [:]
        version = 2
    }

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
        let record = records[Self.reference(for: account, key: matchingKey)]
        guard let source = record?.connection ?? sources[account.source], try source.matches(account, key: matchingKey)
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
    public struct Mapping: Codable, Sendable {
        public let incoming: ConfigurationSnapshot.Record
        public let candidates: Set<Data>
        public let needsChoice: Bool
    }

    // Optionals keep unfinished build 31 imports decodable after an update.
    private var mappings: [Data: Mapping]?
    private var resolved: [Data: Data]?
    public var awaitingAccess: [Data: Mapping] { mappings ?? [:] }
    public var mappedIDs: [Data: Data] { resolved ?? [:] }
    public var isComplete: Bool { conflicts.isEmpty && pending.isEmpty && awaitingAccess.isEmpty }

    /// Only for the first import. Later sync must propagate removals, not union stars again.
    public init(from incoming: ConfigurationSnapshot, into target: inout ConfigurationSnapshot) {
        for (field, value) in incoming.preferences {
            if let local = target.preferences[field], local != value {
                conflicts[field] = PreferenceConflict(local: local, incoming: value)
            } else {
                target.preferences[field] = value
            }
        }
        if incoming.version == 2 || target.version == 2 {
            target.upgrade()
            mappings = [:]
            resolved = [:]
            let records = incoming.allRecords
            let groups = Dictionary(grouping: records.values, by: { $0.connection.identity })
            for (id, record) in records {
                let matches = target.records.filter { _, local in
                    local.source == record.source && local.connection.identity == record.connection.identity
                }
                let candidates = Set(matches.keys)
                if candidates.count == 1, groups[record.connection.identity]?.count == 1,
                    let (ref, local) = matches.first, local.profile == record.profile,
                    local.connection.guide == record.connection.guide
                {
                    target.records[ref]?.connection.favourites.formUnion(record.connection.favourites)
                    resolved?[id] = ref
                } else {
                    mappings?[id] = Mapping(incoming: record, candidates: candidates,
                        needsChoice: !matches.isEmpty || groups[record.connection.identity]?.count != 1)
                }
            }
            return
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

    /// A target must authenticate independently. Ambiguous source or profile
    /// matches require an explicit selection and cannot silently share a slot.
    @discardableResult
    public mutating func map(
        _ id: Data, to account: Account, confirmed: Bool = false, matchingKey: SymmetricKey,
        into target: inout ConfigurationSnapshot
    ) throws -> Bool {
        guard target.version == 2, let step = mappings?[id],
            step.incoming.source == account.source, !step.needsChoice || confirmed,
            try step.incoming.connection.matches(account, key: matchingKey)
        else { return false }
        let ref = ConfigurationSnapshot.reference(for: account, key: matchingKey)
        var record = try ConfigurationSnapshot.record(account, favourites: [], key: matchingKey)
        guard !mappedIDs.values.contains(ref), confirmed || step.incoming.profile == record.profile else { return false }
        if let local = target.records[ref] {
            guard local.connection.identity == record.connection.identity,
                local.profile == record.profile, confirmed || local.connection.guide == record.connection.guide
            else { return false }
            record.connection.favourites = local.connection.favourites
        }
        record.connection.favourites.formUnion(step.incoming.connection.favourites)
        target.records[ref] = record
        mappings?[id] = nil
        resolved?[id] = ref
        return true
    }

    public mutating func skip(_ id: Data) { mappings?[id] = nil }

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

extension CloudProfile {
    /// Reuse the importer's exact account and guide identity. Jellyfin's
    /// identity includes a URL and user ID, so never encode the snapshot itself.
    public func sourceReference(_ account: Account) throws -> String {
        let key = SymmetricKey(data: Data(SHA256.hash(data: Data(id.uuidString.utf8))))
        let connection = try ConfigurationSnapshot.Connection(account, favourites: [], key: key)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return lowercaseHex(HMAC<SHA256>.authenticationCode(for: try encoder.encode(connection), using: key))
    }
}

extension CloudSnapshot {
    public mutating func sources(_ accounts: [Account], profile: CloudProfile, link: CloudLink) {
        var groups: [String: [Account]] = [:]
        for account in accounts {
            guard let scope = try? profile.sourceReference(account) else { continue }
            groups[scope, default: []].append(account)
        }
        for (scope, options) in groups {
            let key = CloudKey(.connection, scope)
            let selected: Account?
            if let bound = link.bindings[scope] { selected = options.first { $0.id == bound } }
            else { selected = options.count == 1 ? options.first : nil }
            guard let selected else {
                ambiguous[scope] = options.map(\.id)
                continue
            }
            matches[scope] = selected.id
            set(key, .source(selected.source))
        }
    }
}
