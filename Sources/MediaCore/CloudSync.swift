import Foundation

public enum CloudCategory: String, CaseIterable, Codable, Sendable {
    case sources, preferences, library, files
    public static let initial: Set<Self> = [.sources, .preferences, .library]
}

public enum CloudFailure: Error, Equatable, Sendable {
    case account, offline, storage, changed, removed, locked, unavailable, tooLarge
}

public enum CloudDevice: String, Codable, Sendable {
    case phone = "iPhone", pad = "iPad", mac = "Mac", tv = "Apple TV"
}

/// Identifiers are scoped, opaque references. Never use a local URL or a Keychain slot.
public struct CloudKey: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case connection, preference, star, pin, hidden, alias, groupOrder
        case saved, collection, correction, folder, position
        public var category: CloudCategory {
            switch self {
            case .connection, .star, .pin, .hidden, .alias, .groupOrder: .sources
            case .preference: .preferences
            case .folder, .position: .files
            case .saved, .collection, .correction: .library
            }
        }
    }

    public let kind: Kind
    public let scope: String
    public let item: String

    init(_ kind: Kind, _ scope: String = "", _ item: String = "") {
        self.kind = kind
        self.scope = scope
        self.item = item
    }
}

public enum CloudValue: Codable, Equatable, Sendable {
    case source(Source)
    case position(Double)
    case collection(CloudCollection), correction(MatchCorrection)
    case marked, label(String), order([String])
    case preference(ConfigurationSnapshot.Value)
}

public struct CloudRecord: Codable, Equatable, Sendable {
    public let revision: UUID
    public let device: CloudDevice
    public let date: Date
    /// A nil value is a durable deletion. Dropping this revision would revive offline copies.
    public let value: CloudValue?
}

public struct CloudProfile: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let name: String
    public var records: [CloudKey: CloudRecord] = [:]

    public init(name: String) {
        id = UUID()
        self.name = Self.safeLabel(name) ? name : "Kater"
    }

    public init(acknowledgedBy link: CloudLink) {
        id = link.remote
        name = "Kater"
        records = link.acknowledged
    }
}

public struct CloudDirectory: Codable, Equatable, Sendable {
    public let owner: String
    public private(set) var version = 1
    public private(set) var revision: UInt64 = 0
    public private(set) var profiles: [UUID: CloudProfile] = [:]

    public init(owner: String) { self.owner = owner }

    public mutating func replace(_ profile: CloudProfile, creating: Bool = false) throws {
        guard creating == (profiles[profile.id] == nil) else { throw CloudFailure.removed }
        profiles[profile.id] = profile
        revision += 1
    }

    public mutating func remove(_ id: UUID) {
        if profiles.removeValue(forKey: id) != nil { revision += 1 }
    }
}

public protocol CloudStore: Sendable {
    func fetch(owner: String?) async throws -> CloudDirectory
    func save(_ directory: CloudDirectory, replacing: CloudDirectory) async throws
}

public struct CloudLink: Codable, Equatable, Sendable {
    public let owner: String
    public let local: UUID
    public let remote: UUID
    public var categories: Set<CloudCategory>
    public var acknowledged: [CloudKey: CloudRecord] = [:]
    public var lastSuccess: Date?
    public var revision: UInt64 = 0
    public var folders: [String: UUID] = [:]
    public var bindings: [String: UUID] = [:]
    /// Only a new, explicitly confirmed association can retry a first write,
    /// and only while the original directory revision is still current.
    public var creating: CloudProfile?
    public var removing = false
    public var suspended = false

    public init(owner: String, local: UUID, remote: UUID, categories: Set<CloudCategory>) {
        self.owner = owner
        self.local = local
        self.remote = remote
        self.categories = categories
    }

    public func check(_ directory: CloudDirectory, localID: UUID) throws {
        guard !suspended, localID == local, directory.owner == owner else { throw CloudFailure.account }
        guard directory.revision >= revision else { throw CloudFailure.changed }
        guard directory.profiles[remote] != nil else { throw CloudFailure.removed }
    }
}

/// A missing key is a local deletion only when the corresponding source or
/// edition is still available. A disconnected provider cannot erase cloud data.
public struct CloudSnapshot: Equatable, Sendable {
    public var values: [CloudKey: CloudValue] = [:]
    public var available = Set<CloudKey>()
    // Local resolution only. These values never enter a cloud record.
    public internal(set) var addresses: [CloudKey: String] = [:]
    public internal(set) var folders: [String: UUID] = [:]
    public internal(set) var matches: [String: UUID] = [:]
    public internal(set) var ambiguous: [String: [UUID]] = [:]

    public init() {}

    public mutating func set(_ key: CloudKey, _ value: CloudValue?) {
        available.insert(key)
        values[key] = value
    }
}

public struct CloudPlan: Sendable {
    public enum Choice: Sendable { case local, remote }
    public private(set) var result: CloudProfile
    public private(set) var applied: [CloudKey: CloudRecord] = [:]
    public private(set) var conflicts = Set<CloudKey>()
    public private(set) var unavailable = Set<CloudKey>()
    public private(set) var uploads = Set<CloudKey>()

    public init(local: CloudSnapshot, remote: CloudProfile, link: CloudLink, device: CloudDevice,
        choices: [CloudKey: Choice] = [:]) throws {
        guard link.remote == remote.id, !link.removing, !link.suspended else { throw CloudFailure.locked }
        result = remote
        let keys = local.available.union(remote.records.keys).union(link.acknowledged.keys)
        for key in keys where link.categories.contains(key.kind.category) {
            let previous = link.acknowledged[key]
            let incoming = remote.records[key]
            guard local.available.contains(key) else {
                if incoming?.value != nil { unavailable.insert(key) }
                continue
            }
            guard previous == nil || incoming != nil else { throw CloudFailure.changed }
            let value = local.values[key]
            let changedHere = value != previous?.value
            let changedThere = incoming != previous
            if value != incoming?.value && changedHere {
                if changedThere && choices[key] == nil {
                    // A first encounter with an old deletion must not re-upload a stale copy.
                    if previous != nil || incoming?.value != nil || key.kind == .preference {
                        conflicts.insert(key)
                        continue
                    }
                } else if !changedThere || choices[key] == .local {
                    result.records[key] = CloudRecord(revision: UUID(), device: device, date: Date(), value: value)
                    uploads.insert(key)
                }
            }
            applied[key] = result.records[key]
        }
    }
}
