import Foundation

/// A snapshot of the local video renderer. Counters belong to one render
/// surface and can roll back when the stream changes format.
public struct LiveVideoFrames: Equatable, Sendable {
    public let displayed: Int
    public let dropped: Int
    public let accumulatedDelay: Double

    public init?(total: Int, dropped: Int, accumulatedDelay: Double) {
        guard total > 0, dropped >= 0, dropped <= total, accumulatedDelay.isFinite, accumulatedDelay >= 0 else {
            return nil
        }
        displayed = total - dropped
        self.dropped = dropped
        self.accumulatedDelay = accumulatedDelay
    }
}

/// mpv already synchronizes its video clock to audio, including audio-delay.
/// Only compensate for persistent *additional* lateness measured between
/// scheduled and actual presentation by the sample-buffer renderer.
public struct LiveTiming: Sendable {
    public static let step = 50
    public static let largeStep = 1_000
    public static let limit = 15_000

    public static func manualDelay(_ value: Int) -> Int {
        let bounded = min(limit, max(-limit, value))
        return Int((Double(bounded) / Double(step)).rounded()) * step
    }

    /// mpv may hold the picture while audio catches up after a large change.
    /// Only relax the position watchdog. Network and decoder errors still win.
    public struct StallMonitor: Sendable {
        private var previousMS = 0
        private var settlingUntil: ContinuousClock.Instant?

        public init() {}

        public mutating func stalled(since movement: ContinuousClock.Instant, delayMS: Int,
            now: ContinuousClock.Instant = .now) -> Bool
        {
            let delay = LiveTiming.manualDelay(delayMS)
            if delay != previousMS {
                // Rapid steps can be queued before the picture moves again.
                let change = Duration.milliseconds(abs(delay - previousMS))
                let latest = movement + .milliseconds(2 * LiveTiming.limit)
                settlingUntil = min(latest, max(now, settlingUntil ?? now) + change)
                previousMS = delay
            }
            guard now > movement + .seconds(8) else { return false }
            guard let settlingUntil else { return true }
            return now > settlingUntil + .seconds(2)
        }
    }

    public private(set) var frames: LiveVideoFrames?
    public private(set) var driftMS: Int?
    public private(set) var presentationDelayMS: Int?
    public private(set) var automaticMS = 0
    private var recent = [Int]()

    public init() {}

    /// Sample about once per second while playing at normal speed. The engine
    /// residual is diagnostic only. Adding it to audio-delay would fight mpv.
    public mutating func sample(_ current: LiveVideoFrames?, drift: Double?) {
        driftMS = drift.flatMap { $0.isFinite && abs($0) <= 10 ? Int(($0 * 1000).rounded()) : nil }
        presentationDelayMS = nil
        let previous = frames
        frames = current
        guard let current, let previous, current.displayed > previous.displayed,
            current.dropped >= previous.dropped, current.accumulatedDelay >= previous.accumulatedDelay
        else {
            clearCorrection()
            return
        }
        let count = current.displayed - previous.displayed
        let delay = 1000 * (current.accumulatedDelay - previous.accumulatedDelay) / Double(count)
        guard delay.isFinite, delay <= 500 else {
            clearCorrection()
            return
        }
        let ms = Int(delay.rounded())
        presentationDelayMS = ms
        // The observed delay remains useful in Playback Info when too few
        // pictures survived for a reliable adjustment.
        guard (8...240).contains(count), current.dropped - previous.dropped <= count / 10, let driftMS else {
            clearCorrection()
            return
        }
        guard abs(driftMS) < 60 else {
            // Let the player settle before measuring the output pipeline.
            recent.removeAll()
            return
        }
        recent.append(ms)
        if recent.count > 3 { recent.removeFirst() }
        guard recent.count == 3 else { return }
        let window = recent.sorted()
        if window[2] <= 30 {
            automaticMS = 0
        } else if window[0] >= 60, window[2] - window[0] <= 30 {
            // Absolute target, never an increment. A constant delay cannot
            // accumulate. Ignore small fluctuations once compensated.
            let target = min(200, window[1])
            if abs(target - automaticMS) >= 20 { automaticMS = target }
        }
    }

    private mutating func clearCorrection() {
        recent.removeAll()
        automaticMS = 0
    }
}
