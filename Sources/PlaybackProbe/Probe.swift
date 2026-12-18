import AVFoundation
import Foundation
import MediaCore

/// Instrument local fixtures only. Never accept or log credentials on the command line.
@main @MainActor
struct Probe {
    enum Failure: String, Error {
        case startup = "No first frame before the startup timeout."
        case stalled = "No new video frame within the playback timeout."
        case timing = "Media time or frame sampling missed the endurance target."
    }

    static let root = URL(string: "http://127.0.0.1:18791")!
    static let first = "live/demo/demo/0.ts"
    static let second = "live/demo/demo/1.ts"

    static func main() async {
        let soak = CommandLine.arguments.contains("--soak")
        let hd = CommandLine.arguments.contains("--hd")
        let join = CommandLine.arguments.contains("--joins")
        let unmarked = CommandLine.arguments.contains("--unmarked")
        let plan: [String]
        if CommandLine.arguments.contains("--first-tune") {
            guard !hd && !join && !soak else {
                print("Run --first-tune separately from the other playback scenarios.")
                exit(2)
            }
            plan = [first]
        } else if join && soak {
            print("A join fixture lasts 24 seconds. Use --hd --soak for a continuous channel.")
            exit(2)
        } else if join {
            let mode = unmarked ? "unmarked" : "regular"
            let offsets =
                CommandLine.arguments.contains("--repeat") ? ["0125", "1000", "2000", "3000", "3875"] : ["2000"]
            plan = offsets.map { "join/" + mode + "/" + $0 + ".ts" }
        } else if hd && soak {
            plan = (0...10).map { $0.isMultiple(of: 2) ? "hd/4.ts" : "hd/2.ts" }
        } else if hd {
            let count = CommandLine.arguments.contains("--repeat") ? 5 : 1
            plan = Array(repeating: ["hd/2.ts", "hd/4.ts"], count: count).flatMap { $0 }
        } else if soak {
            plan = (0...10).map { $0.isMultiple(of: 2) ? first : second }
        } else {
            plan = Array(repeating: ["movie.mp4", "test.m3u8", first], count: 5).flatMap { $0 }
        }
        do {
            let before = try await stats()
            guard before["active"] == 0 else { throw PlaybackIssue.busy }
            for (index, path) in plan.enumerated() {
                let hold: Int
                if soak && index == plan.count - 1 {
                    hold = 1800
                } else if join {
                    hold = 7
                } else if hd {
                    hold = index >= plan.count - 2 ? 14 : 6
                } else {
                    hold = 0
                }
                if hd || join { print("HD", path, "hold", hold) }
                try await play(path, hold: hold)
                try await Task.sleep(for: .milliseconds(300))
            }
            let after = try await stats()
            guard after["busy"] == before["busy"], after["active"] == 0,
                (after["opens"] ?? 0) - (before["opens"] ?? 0) == plan.filter({ $0.hasSuffix(".ts") }).count
            else { throw PlaybackIssue.busy }
            print("Passed, provider stats", after)
        } catch let failure as Failure {
            print("Failed", failure.rawValue)
            exit(1)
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
        let tracing = CommandLine.arguments.contains("--trace")
        func trace(_ phase: String) {
            if tracing {
                print(phase, start.duration(to: .now))
                fflush(stdout)
            }
        }
        // As in the app, prepare the player before opening a single-use live relay.
        // Keep decoder setup in the end-to-end first-frame measurement.
        let player = AVPlayer()
        player.isMuted = true
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: nil)
        trace("Player prepared")
        let relay = LiveRelay()
        let source = root.appending(path: path)
        let url = path.hasSuffix(".ts") ? try await relay.start(url: source) : source
        trace("Source ready")
        let item = AVPlayerItem(url: url)
        item.add(output)
        player.replaceCurrentItem(with: item)
        trace("Item attached")
        let beganEarly = try await LiveStart.beginBuffered(player: player, item: item, relay: relay)
        if path.hasSuffix(".ts") && !beganEarly {
            while item.status == .unknown && start.duration(to: .now) < .seconds(12) {
                try await Task.sleep(for: .milliseconds(20))
            }
            guard item.status == .readyToPlay else {
                trace("Item preparation stopped")
                let failed = item.status == .failed
                let issue = await relay.issue
                await relay.stop()
                if let issue { throw issue }
                if failed { throw PlaybackIssue.unsupported }
                throw Failure.startup
            }
            try await relay.prepareForPlayback()
        }
        if !beganEarly { player.play() }
        var lastStatus = -1
        var firstFrame: ContinuousClock.Instant?
        var lastFrame = start
        var count = 0
        var maxGap = Duration.zero
        var maxPollGap = Duration.zero
        var previousPoll: ContinuousClock.Instant?
        var completed = false
        var firstTime = 0.0
        var report = 60
        var success = false
        var peakFootprint = UInt64(0)
        while lastFrame.duration(to: .now) < .seconds(firstFrame == nil ? 15 : 6) {
            if item.status == .failed { break }
            let poll = ContinuousClock.now
            if let previousPoll, firstFrame != nil {
                maxPollGap = max(maxPollGap, previousPoll.duration(to: poll))
            }
            previousPoll = poll
            if tracing, player.timeControlStatus.rawValue != lastStatus {
                lastStatus = player.timeControlStatus.rawValue
                print(
                    start.duration(to: .now), "status", lastStatus, "time", item.currentTime().seconds,
                    "buffer end", item.loadedTimeRanges.last?.timeRangeValue.end.seconds ?? -1)
                fflush(stdout)
            }
            let time = item.currentTime()
            if output.hasNewPixelBuffer(forItemTime: time),
                output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) != nil
            {
                count += 1
                let sample = ContinuousClock.now
                if firstFrame != nil { maxGap = max(maxGap, lastFrame.duration(to: sample)) }
                lastFrame = sample
                if firstFrame == nil {
                    firstTime = time.seconds
                    firstFrame = lastFrame
                    print(source.pathExtension, "first decoded frame", start.duration(to: lastFrame))
                    fflush(stdout)
                }
                if let firstFrame {
                    if firstFrame.duration(to: lastFrame) >= .seconds(hold) {
                        if hold > 0 {
                            let advanced = time.seconds - firstTime
                            print("Media advanced", advanced, "seconds, longest sample gap", maxGap,
                                  "longest polling interval", maxPollGap)
                            completed = true
                            success = advanced >= Double(hold) - 1 && maxGap < .seconds(1)
                        } else {
                            success = true
                        }
                        break
                    }
                    if firstFrame.duration(to: lastFrame) >= .seconds(report) {
                        var usage = rusage()
                        getrusage(RUSAGE_SELF, &usage)
                        peakFootprint = max(peakFootprint, UInt64(usage.ru_maxrss))
                        print(
                            report, "s in, frames sampled", count, "media time", time.seconds,
                            "largest gap", maxGap, "longest polling interval", maxPollGap,
                            "peak resident MiB", peakFootprint / (1024 * 1024))
                        fflush(stdout)
                        report += 60
                    }
                }
            }
            try await Task.sleep(for: .milliseconds(firstFrame == nil ? 16 : 200))
        }
        if !success && tracing {
            print(
                "Status", item.status.rawValue, "time", item.currentTime().seconds,
                "buffer end", item.loadedTimeRanges.last?.timeRangeValue.end.seconds ?? -1,
                "relay", await relay.issue?.localizedDescription ?? "available",
                "player code", (item.error as NSError?)?.code ?? 0)
        }
        let failed = item.status == .failed
        player.pause()
        player.replaceCurrentItem(with: nil)
        await relay.stop()
        guard !failed else { throw PlaybackIssue.unsupported }
        if !success {
            if completed { throw Failure.timing }
            throw firstFrame == nil ? Failure.startup : Failure.stalled
        }
    }
}
