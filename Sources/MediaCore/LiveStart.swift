import AVFoundation
import Foundation

@MainActor
public enum LiveStart {
    /// AVPlayer can have only the first part locally even after the relay has
    /// published the second. Start from the decoder's buffer, not the server's.
    public static func beginParts(player: AVPlayer, item: AVPlayerItem, relay: LiveRelay) async throws -> Bool {
        guard await relay.streamsParts else { return false }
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
            if start.duration(to: .now) > .seconds(6) { throw PlaybackIssue.offline }
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}
