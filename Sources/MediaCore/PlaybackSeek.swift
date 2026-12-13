import Foundation

/// A pending seek is a request, never a permanent override of the playback clock.
public struct PlaybackSeek: Sendable {
    public struct Request: Equatable, Sendable {
        fileprivate let id = UUID()
        public let target: Double
        fileprivate let deadline: ContinuousClock.Instant
    }

    public private(set) var pending: Request?
    public private(set) var preview: Double?
    private var hideAt: ContinuousClock.Instant?

    public init() {}

    public mutating func begin(at target: Double, now: ContinuousClock.Instant = .now) -> Request {
        let request = Request(target: target, deadline: now + .seconds(8))
        pending = request
        preview = target
        hideAt = nil
        return request
    }

    /// Late completions must not dismiss a newer request, even at the same timecode.
    @discardableResult
    public mutating func complete(
        _ request: Request, actual: Double?, now: ContinuousClock.Instant = .now
    ) -> Bool {
        guard pending == request else { return false }
        pending = nil
        guard let actual, actual.isFinite, actual >= 0 else {
            preview = nil
            return false
        }
        preview = actual
        hideAt = now + .milliseconds(1200)
        return true
    }

    public func expired(at now: ContinuousClock.Instant = .now) -> Bool {
        guard let deadline = pending?.deadline ?? hideAt else { return false }
        return now >= deadline
    }
}
