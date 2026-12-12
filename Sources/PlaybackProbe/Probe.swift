import AVFoundation
import Foundation
import MediaCore

/// Instrument local fixtures only. Never accept or log credentials on the command line.
@main @MainActor
struct Probe {
    static let root = URL(string: "http://127.0.0.1:18791")!
    static let first = "live/demo/demo/0.ts"
    static let second = "live/demo/demo/1.ts"

    static func main() async {
        let soak = CommandLine.arguments.contains("--soak")
        let plan =
            soak
            ? (0...10).map { $0.isMultiple(of: 2) ? first : second }
            : Array(repeating: ["movie.mp4", "test.m3u8", first], count: 5).flatMap { $0 }
        do {
            let before = try await stats()
            for (index, path) in plan.enumerated() {
                let hold = soak && index == plan.count - 1 ? 1800 : 0
                try await play(path, hold: hold)
                try await Task.sleep(for: .milliseconds(300))
            }
            let after = try await stats()
            guard after["busy"] == before["busy"], after["active"] == 0,
                (after["opens"] ?? 0) - (before["opens"] ?? 0) == plan.filter({ $0.hasSuffix(".ts") }).count
            else { throw PlaybackIssue.busy }
            print("Passed, provider stats", after)
        } catch {
            print("Failed", (error as? PlaybackIssue ?? .offline).localizedDescription)
            exit(1)
        }
    }

    static func stats() async throws -> [String: Int] {
        let (data, _) = try await URLSession.shared.data(from: root.appending(path: "stats"))
        return try JSONDecoder().decode([String: Int].self, from: data)
    }

    static func play(_ path: String, hold: Int) async throws {
        let start = ContinuousClock.now
        let relay = LiveRelay()
        let source = root.appending(path: path)
        let url = path.hasSuffix(".ts") ? try await relay.start(url: source) : source
        let item = AVPlayerItem(url: url)
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: nil)
        item.add(output)
        let player = AVPlayer(playerItem: item)
        player.isMuted = true
        player.play()
        var firstFrame: ContinuousClock.Instant?
        var lastFrame = start
        var count = 0
        var report = 60
        var success = false
        while lastFrame.duration(to: .now) < .seconds(firstFrame == nil ? 15 : 6) {
            if item.status == .failed { break }
            let time = item.currentTime()
            if output.hasNewPixelBuffer(forItemTime: time),
                output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) != nil
            {
                count += 1
                lastFrame = .now
                if firstFrame == nil {
                    firstFrame = lastFrame
                    print(source.pathExtension, "first decoded frame", start.duration(to: lastFrame))
                    fflush(stdout)
                }
                if let firstFrame {
                    if firstFrame.duration(to: lastFrame) >= .seconds(hold) {
                        success = true
                        break
                    }
                    if firstFrame.duration(to: lastFrame) >= .seconds(report) {
                        print(report, "s in, frames sampled", count, "media time", time.seconds)
                        fflush(stdout)
                        report += 60
                    }
                }
            }
            try await Task.sleep(for: .milliseconds(firstFrame == nil ? 16 : 200))
        }
        player.pause()
        player.replaceCurrentItem(with: nil)
        await relay.stop()
        guard success else { throw PlaybackIssue.unsupported }
    }
}
