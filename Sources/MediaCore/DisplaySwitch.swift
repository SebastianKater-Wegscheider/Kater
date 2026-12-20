import Foundation

/// A pending mode change can end and immediately be followed by another.
/// Only a switch already in progress at teardown needs a quiet interval.
public struct DisplaySwitch: Sendable {
    private let deadline: ContinuousClock.Instant
    private var quietSince: ContinuousClock.Instant?

    public init?(switching: Bool, now: ContinuousClock.Instant = .now) {
        guard switching else { return nil }
        deadline = now + .seconds(9)
    }

    public mutating func shouldWait(switching: Bool, now: ContinuousClock.Instant = .now) -> Bool {
        guard now < deadline else { return false }
        if switching {
            quietSince = nil
        } else if let quietSince {
            return now - quietSince < .milliseconds(250)
        } else {
            quietSince = now
        }
        return true
    }
}
