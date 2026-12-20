import Foundation
import Testing

@testable import MediaCore

struct DisplaySwitchTests {
    @Test func idleDisplayNeverDelaysTeardown() {
        #expect(DisplaySwitch(switching: false) == nil)
    }

    @Test func requiresAContinuousQuietIntervalAfterTheLastSwitch() throws {
        let start = ContinuousClock.now
        var transition = try #require(DisplaySwitch(switching: true, now: start))
        #expect(transition.shouldWait(switching: true, now: start) == true)
        #expect(transition.shouldWait(switching: false, now: start + .milliseconds(300)) == true)
        #expect(transition.shouldWait(switching: true, now: start + .milliseconds(350)) == true)
        #expect(transition.shouldWait(switching: false, now: start + .milliseconds(600)) == true)
        #expect(transition.shouldWait(switching: false, now: start + .milliseconds(849)) == true)
        #expect(transition.shouldWait(switching: false, now: start + .milliseconds(850)) == false)
    }

    @Test func permanentSwitchCannotBlockTheNextSelectionIndefinitely() throws {
        let start = ContinuousClock.now
        var transition = try #require(DisplaySwitch(switching: true, now: start))
        #expect(transition.shouldWait(switching: true, now: start + .milliseconds(8_999)) == true)
        #expect(transition.shouldWait(switching: true, now: start + .seconds(9)) == false)
    }

    @Test func repeatedTransitionsCannotExtendTheDeadline() throws {
        let start = ContinuousClock.now
        var transition = try #require(DisplaySwitch(switching: true, now: start))
        for sample in 1..<180 {
            #expect(transition.shouldWait(switching: sample.isMultiple(of: 2), now: start + .milliseconds(50 * sample)) == true)
        }
        #expect(transition.shouldWait(switching: false, now: start + .seconds(9)) == false)
    }
}
