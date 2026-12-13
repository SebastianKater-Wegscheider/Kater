import Foundation
import Testing

@testable import MediaCore

@Test func interruptedSeekReleasesPreviewAndIgnoresLateCallbacks() {
    let start = ContinuousClock.now
    var seek = PlaybackSeek()
    let stale = seek.begin(at: 42, now: start)
    #expect(seek.preview == 42)
    #expect(!seek.expired(at: start + .seconds(7)))
    #expect(seek.expired(at: start + .seconds(8)))
    seek = PlaybackSeek()
    let late = seek.complete(stale, actual: 42)
    #expect(!late)
    #expect(seek.preview == nil && seek.pending == nil)
    #expect(!seek.expired(at: start + .seconds(10)))
}

@Test func onlyMostRecentSeekOwnsTheTimeline() {
    let start = ContinuousClock.now
    var seek = PlaybackSeek()
    let first = seek.begin(at: 13, now: start)
    let second = seek.begin(at: 13, now: start + .seconds(1))
    let superseded = seek.complete(first, actual: nil)
    #expect(!superseded)
    #expect(seek.pending == second && seek.preview == 13)
    #expect(!seek.expired(at: start + .seconds(8)))
    let accepted = seek.complete(second, actual: 12.98, now: start + .seconds(2))
    #expect(accepted)
    #expect(seek.pending == nil && seek.preview == 12.98)
    #expect(!seek.expired(at: start + .seconds(3)))
    #expect(seek.expired(at: start + .milliseconds(3200)))
    let last = seek.begin(at: 120, now: start + .seconds(4))
    #expect(!seek.expired(at: start + .seconds(5)))
    let failed = seek.complete(last, actual: nil)
    #expect(!failed)
    #expect(seek.preview == nil && seek.pending == nil)
}

@Test func invalidPlayerTimeDoesNotPinControls() {
    var state = PlaybackSeek()
    for bad in [Double.nan, .infinity, -1.0] {
        let request = state.begin(at: 10)
        let invalid = state.complete(request, actual: bad)
        #expect(!invalid)
        #expect(state.preview == nil && state.pending == nil)
    }
}
