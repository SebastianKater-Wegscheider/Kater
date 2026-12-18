import Foundation
import Testing
@testable import MediaCore

@Test func liveDelayStaysWithOneSourceAndResetRemovesIt() throws {
    let source = UUID()
    let a = source.uuidString + "/arena"
    let b = source.uuidString + "/news"
    let temporary = UUID().uuidString + "/arena"
    var settings = LivePreferences()
    settings.setAudioDelay(50, for: a)
    settings.setAudioDelay(-100, for: temporary)
    #expect(settings.audioDelay(for: b) == 0)
    #expect(settings.audioDelay(for: temporary) == -100)
    let data = try JSONEncoder().encode(settings.restricted(to: [source]))
    var restored = try JSONDecoder().decode(LivePreferences.self, from: data)
    #expect(restored.audioDelay(for: a) == 50)
    #expect(restored.audioDelay(for: temporary) == 0)
    #expect(restored.restricted(to: []) == LivePreferences())
    restored.setAudioDelay(0, for: a)
    #expect(restored == LivePreferences())
    #expect(LiveTiming.manualDelay(.min) == -15_000)
    #expect(LiveTiming.manualDelay(.max) == 15_000)
    #expect(LiveTiming.manualDelay(-74) == -50)
    #expect(LiveTiming.manualDelay(75) == 100)
}

@Test func largeLiveOffsetsKeepFineStepsAndStayWithTheChannel() throws {
    let source = UUID()
    let uhd = source.uuidString + "/arena-4k"
    let hd = source.uuidString + "/arena-hd"
    var settings = LivePreferences()
    settings.setAudioDelay(2_000, for: uhd)
    for _ in 0..<8 {
        settings.setAudioDelay(settings.audioDelay(for: uhd) + LiveTiming.largeStep, for: uhd)
    }
    #expect(settings.audioDelay(for: uhd) == 10_000)
    settings.setAudioDelay(settings.audioDelay(for: uhd) + LiveTiming.step, for: uhd)
    let data = try JSONEncoder().encode(settings.restricted(to: [source]))
    var restored = try JSONDecoder().decode(LivePreferences.self, from: data)
    #expect(restored.audioDelay(for: uhd) == 10_050)
    #expect(restored.audioDelay(for: hd) == 0)
    restored.setAudioDelay(-10_050, for: hd)
    restored.setAudioDelay(0, for: uhd)
    #expect(restored.audioDelay(for: uhd) == 0)
    #expect(restored.audioDelay(for: hd) == -10_050)
    #expect(LiveTiming.manualDelay(14_950 + LiveTiming.largeStep) == 15_000)
    #expect(LiveTiming.manualDelay(-14_950 - LiveTiming.largeStep) == -15_000)
}

@Test func resettingTenSecondsAllowsCatchUpButStillDetectsAStall() {
    let start = ContinuousClock.now
    var monitor = LiveTiming.StallMonitor()
    #expect(monitor.stalled(since: start, delayMS: 10_000, now: start) == false)
    let reset = start + .seconds(30)
    #expect(monitor.stalled(since: reset, delayMS: 0, now: reset) == false)
    #expect(monitor.stalled(since: reset, delayMS: 0, now: reset + .seconds(10)) == false)
    #expect(monitor.stalled(since: reset, delayMS: 0, now: reset + .seconds(13)) == true)
    let resumed = reset + .seconds(20)
    #expect(monitor.stalled(since: resumed, delayMS: 0, now: resumed + .seconds(9)) == true)
}

@Test func repeatedStepsAreBoundedAndSmallStepsKeepNormalTimeout() {
    let start = ContinuousClock.now
    var monitor = LiveTiming.StallMonitor()
    #expect(monitor.stalled(since: start, delayMS: 50, now: start) == false)
    #expect(monitor.stalled(since: start, delayMS: 50, now: start + .seconds(9)) == true)
    var repeated = LiveTiming.StallMonitor()
    for index in 1...15 {
        let time = start + .milliseconds(index * 200)
        #expect(repeated.stalled(since: start, delayMS: -index * 1_000, now: time) == false)
    }
    #expect(repeated.stalled(since: start, delayMS: -15_000, now: start + .seconds(15)) == false)
    #expect(repeated.stalled(since: start, delayMS: 15_000, now: start + .seconds(33)) == true)
}

private struct RenderFixture {
    var timing = LiveTiming()
    private var total = 0
    private var accumulated = 0.0
    private var dropped = 0

    mutating func tick(_ delay: Double, drift: Double? = 0, drops: Int = 0) {
        total += 50
        dropped += drops
        accumulated += delay / 1000 * Double(50 - drops)
        timing.sample(LiveVideoFrames(total: total, dropped: dropped, accumulatedDelay: accumulated), drift: drift)
    }
}

@Test func sustainedPresentationDelayIsBoundedAndNeverAccumulates() {
    var feed = RenderFixture()
    feed.tick(0)
    feed.tick(90)
    feed.tick(80)
    #expect(feed.timing.automaticMS == 0)
    feed.tick(85, drift: -0.003, drops: 1)
    #expect(feed.timing.driftMS == -3)
    #expect(feed.timing.automaticMS == 85)
    #expect(feed.timing.frames?.displayed == 199)
    #expect(feed.timing.frames?.dropped == 1)
    for _ in 0..<20 { feed.tick(85) }
    #expect(feed.timing.automaticMS == 85)
    for _ in 0..<4 { feed.tick(280) }
    #expect(feed.timing.automaticMS == 200)
    for _ in 0..<3 { feed.tick(8) }
    #expect(feed.timing.automaticMS == 0)
}

@Test func driftNoiseStallsAndCounterResetsCannotAdjustTheChannel() {
    var feed = RenderFixture()
    for ms in [0, 120, 10, 170, 110, 75, 12, 0] { feed.tick(Double(ms)) }
    #expect(feed.timing.automaticMS == 0)
    for drift in [0.2, -0.2, .nan, .infinity, nil] {
        for _ in 0..<4 { feed.tick(120, drift: drift) }
        #expect(feed.timing.automaticMS == 0)
    }
    #expect(feed.timing.driftMS == nil)
    for _ in 0..<4 { feed.tick(130, drops: 22) }
    #expect(feed.timing.automaticMS == 0)
    for _ in 0..<3 { feed.tick(120) }
    #expect(feed.timing.automaticMS == 120)
    feed.timing.sample(feed.timing.frames, drift: 0)
    #expect(feed.timing.automaticMS == 0)
    for _ in 0..<3 { feed.tick(120) }
    feed.timing.sample(LiveVideoFrames(total: 30, dropped: 0, accumulatedDelay: 0), drift: 0)
    #expect(feed.timing.automaticMS == 0)
    feed.timing.sample(nil, drift: nil)
    #expect(feed.timing.frames == nil)
    #expect(LiveVideoFrames(total: 4, dropped: 5, accumulatedDelay: 0) == nil)
    #expect(LiveVideoFrames(total: 0, dropped: 0, accumulatedDelay: .nan) == nil)
}
