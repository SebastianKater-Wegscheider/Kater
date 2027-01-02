import Testing
@testable import MPVPlayback

// Model the handoff on the main actor without a television, a decoder or sleeps.
@MainActor
struct DisplayMatchingTests {
    @Test func missedSwitchEndIsResampledWhilePaused() async throws {
        var nativeClockHeld = false
        var timeouts: [Duration] = []
        try await MPVSession.prepareDisplay(isSwitching: { nativeClockHeld }) { timeout in
            timeouts.append(timeout)
            // The first wait expired during the AVPlayer → mpv transition.
            // Only preparing again reconciles the hold with the now-idle TV.
            nativeClockHeld = timeouts.count == 1
            return nativeClockHeld ? .timedOut : .noSwitchObserved
        }
        #expect(timeouts == [.seconds(3), .seconds(1)])
        #expect(!nativeClockHeld)
    }

    @Test func slowSwitchCanFinishNormally() async throws {
        var attempts = 0
        try await MPVSession.prepareDisplay(isSwitching: { attempts < 4 }) { _ in
            attempts += 1
            return attempts < 4 ? .timedOut : .switchCompleted
        }
        #expect(attempts == 4)
    }

    @Test func idleDisplayNeverAddsARetry() async throws {
        var attempts = 0
        for scenario in 0..<5 {
            try await MPVSession.prepareDisplay(isSwitching: { false }) { _ in
                attempts += 1
                switch scenario {
                case 0: return .disabled
                case 1: return .unavailable
                case 2: return .switchCompleted
                case 3: return .noSwitchObserved
                default: return .timedOut // Missing metadata with no HDMI hold.
                }
            }
        }
        #expect(attempts == 5)
    }

    @Test func permanentlyBusyDisplayCannotPublishReady() async throws {
        var budget = Duration.zero
        do {
            try await MPVSession.prepareDisplay(isSwitching: { true }) { timeout in
                budget += timeout
                return .timedOut
            }
            Issue.record("The display still holds the media clock")
        } catch is MPVSession.DisplaySwitchTimeout {
            #expect(budget == .seconds(12))
        }
    }

    @Test func onlyDisplayTimeoutGetsOneUnmatchedAttempt() async throws {
        var modes = [Bool]()
        do {
            _ = try await MPVSession.openWithDisplayRecovery { match in
                modes.append(match)
                throw MPVSession.DisplaySwitchTimeout()
            }
            Issue.record("A second timeout was suppressed")
        } catch is MPVSession.DisplaySwitchTimeout {
            #expect(modes == [true, false])
        }
        modes = []
        do {
            _ = try await MPVSession.openWithDisplayRecovery { match in
                modes.append(match)
                throw CancellationError()
            }
            Issue.record("A cancelled opening completed")
        } catch is CancellationError {
            #expect(modes == [true])
        }
    }

    @Test func cancelledOpenDoesNotRetryOrPublishReady() async throws {
        var attempts = 0
        let open = Task { @MainActor in
            try await MPVSession.prepareDisplay(isSwitching: { true }) { _ in
                attempts += 1
                withUnsafeCurrentTask { $0?.cancel() }
                return .timedOut
            }
        }
        do {
            try await open.value
            Issue.record("A cancelled opening completed")
        } catch is CancellationError {
            #expect(attempts == 1)
        }
    }
}

@MainActor @Test func onlyProfileSevenWithAnHDR10BaseUsesCompatibility() {
    #expect(MPVSession.dolbyPolicy(profile: 7, base: 6) == .profile7Compatibility)
    for profile in [5, 8, 10] {
        #expect(MPVSession.dolbyPolicy(profile: profile, base: 6) == .strict)
    }
    #expect(MPVSession.dolbyPolicy(profile: 7, base: nil) == .strict)
    #expect(MPVSession.dolbyPolicy(profile: nil, base: nil) == .strict)
}
