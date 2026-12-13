import AVFoundation
import Foundation

@MainActor
public enum LiveStart {
    /// AVPlayer may already have two short segments buffered while it waits
    /// for the next playlist refresh. Start only when the decoder has data.
    public static func beginBuffered(player: AVPlayer, item: AVPlayerItem, relay: LiveRelay) async throws -> Bool {
        guard await relay.canStartFromBuffer else { return false }
        let start = ContinuousClock.now
        while true {
            if let issue = await relay.issue { throw issue }
            try Task.checkCancellation()
            guard player.currentItem === item else { throw CancellationError() }
            guard item.status != .failed else { throw PlaybackIssue.unsupported }
            if let range = item.loadedTimeRanges.first?.timeRangeValue, range.duration.seconds >= 1.65 {
                player.playImmediately(atRate: 1)
                return true
            }
            // The six-second budget is for the low-latency shortcut. A cold
            // decoder can still be preparing a healthy stream at this point.
            if start.duration(to: .now) > .seconds(6) { return false }
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}
