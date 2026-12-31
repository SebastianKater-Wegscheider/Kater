// SPDX-License-Identifier: MPL-2.0
import Foundation

/// Local presentation state for a single pairing. This type has no transport,
/// credentials or authority to make a request or begin playback.
public struct MediaRequest: Sendable {
    public enum Subject: Hashable, Codable, Sendable {
        case recording(id: String)
        case album(edition: String)
        case film(id: String)
        case seasons(series: String, numbers: Set<Int>)
        case audiobook(edition: String, narrator: String, language: String)

        public var provider: Provider {
            switch self {
            case .recording, .album: .droppedNeedle
            case .film, .seasons: .seerr
            case .audiobook: .readMeABook
            }
        }

        fileprivate var valid: Bool {
            func present(_ id: String) -> Bool { !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            switch self {
            case .recording(let id), .album(let id), .film(let id): return present(id)
            case let .seasons(id, numbers): return present(id) && !numbers.isEmpty && numbers.allSatisfy { $0 >= 0 }
            case let .audiobook(id, narrator, language): return present(id) && present(narrator) && present(language)
            }
        }
    }

    public enum Provider: Sendable { case droppedNeedle, seerr, readMeABook }

    public struct Pairing: Equatable, Sendable {
        public let library: LibraryScope
        public let provider: Provider
        public let account: UUID

        public init(library: LibraryScope, provider: Provider, account: UUID) {
            self.library = library
            self.provider = provider
            self.account = account
        }
    }

    public enum Access: Equatable, Sendable {
        case unknown, missing, restricted, multiple, partial, alternative
        case playable(resumable: Bool)
    }

    public enum Decision: Equatable, Sendable {
        case none, pending, approved, complete, denied, limited, failed, unavailable
    }

    public enum Action: Equatable, Sendable {
        case play, resume, choose, inspectPartial, inspectAlternative
        case saveLocally, askForAccess, confirmRequest, sending, requested
        case checkLibrary, refreshStatus, denied, limited, failed, unavailable
    }

    public let pairing: Pairing
    public let subject: Subject
    public private(set) var access: Access = .unknown
    public private(set) var decision: Decision = .none
    public private(set) var reference: String?
    private var currentScan: UUID?
    private var revision: UInt64?
    private var attempt: UUID?
    private var needsRefresh = true
    private var connected = true

    public init?(pairing: Pairing, subject: Subject) {
        guard pairing.provider == subject.provider, subject.valid else { return nil }
        self.pairing = pairing
        self.subject = subject
    }

    /// Start a library lookup after an event, resume or manual refresh.
    /// The same recording can be scanned twice while a server is indexing.
    public mutating func beginScan() -> UUID? {
        guard connected else { return nil }
        let id = UUID()
        currentScan = id
        return id
    }

    /// Reject replies from superseded scans, even for the same subject.
    public mutating func finishScan(_ scan: UUID, access: Access, for item: Subject, in scope: LibraryScope) {
        guard scan == currentScan else { return }
        resolve(access, for: item, in: scope)
    }

    /// A synchronous resolution supersedes any outstanding scan.
    public mutating func resolve(_ result: Access, for item: Subject, in scope: LibraryScope) {
        guard connected, scope == pairing.library, subject == item else { return }
        currentScan = nil
        access = result
    }

    /// Only an authoritative, personal response can release an uncertain attempt.
    public mutating func reconcile(_ result: Decision, reference: String?, revision: UInt64,
                                   for item: Subject, from owner: Pairing) {
        guard connected, pairing == owner, item == subject,
              self.revision.map({ revision > $0 }) ?? true else { return }
        if [.pending, .approved, .complete].contains(result) {
            guard let reference, !reference.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        }
        self.revision = revision
        self.reference = result == .none ? nil : reference
        decision = result
        attempt = nil
        needsRefresh = false
    }

    public func action(eligible: Bool = false, accessOnly: Bool = false) -> Action {
        guard connected else { return .saveLocally }
        switch access {
        case .playable(let resumable): return resumable ? .resume : .play
        case .multiple: return .choose
        case .partial: return .inspectPartial
        case .alternative: return .inspectAlternative
        case .unknown: return .checkLibrary
        case .restricted: guard accessOnly else { return .saveLocally }
        case .missing: break
        }
        if attempt != nil { return .sending }
        if needsRefresh { return eligible || (access == .restricted && accessOnly) ? .refreshStatus : .saveLocally }
        switch decision {
        case .pending, .approved: return .requested
        case .complete: return .checkLibrary
        case .denied: return .denied
        case .limited: return .limited
        case .failed: return .failed
        case .unavailable: return .unavailable
        case .none:
            if access == .restricted { return .askForAccess }
            return eligible ? .confirmRequest : .saveLocally
        }
    }

    /// Reserve a single local attempt after the viewer confirms the exact subject.
    /// The server must still handle idempotency across clients.
    public mutating func confirm(_ item: Subject, eligible: Bool = false, accessOnly: Bool = false) -> UUID? {
        let next = action(eligible: eligible, accessOnly: accessOnly)
        guard item == subject, next == .confirmRequest || next == .askForAccess else { return nil }
        let id = UUID()
        attempt = id
        return id
    }

    public mutating func uncertain(_ id: UUID) {
        guard id == attempt else { return }
        attempt = nil
        needsRefresh = true
    }

    public mutating func disconnect() {
        connected = false
        currentScan = nil
        attempt = nil
        reference = nil
        decision = .none
        access = .unknown
    }
}
