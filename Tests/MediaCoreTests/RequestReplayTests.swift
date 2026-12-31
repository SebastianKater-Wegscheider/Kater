// SPDX-License-Identifier: MPL-2.0
import Foundation
import MediaCore
import Testing

/// Fictional playback and decision services can deliver their events in
/// different orders. The test deliberately replays both sides out of order.
struct RequestReplayTests {
    private let library = LibraryScope(connectionID: UUID(), profileID: UUID())
    private let account = UUID()

    @Test func lateMissingScanCannotEraseNewlyPlayableSelection() throws {
        let cases: [(MediaRequest.Subject, MediaRequest.Subject)] = [
            (.recording(id: "studio"), .recording(id: "live")),
            (.album(edition: "original"), .album(edition: "remaster")),
            (.film(id: "1998"), .film(id: "2026")),
            (.seasons(series: "Blue Line", numbers: [2]), .seasons(series: "Blue Line", numbers: [0, 1, 3])),
            (.audiobook(edition: "full", narrator: "Mira", language: "en"),
             .audiobook(edition: "abridged", narrator: "Elin", language: "de"))
        ]
        for (exact, alternative) in cases {
            let pair = MediaRequest.Pairing(library: library, provider: exact.provider, account: account)
            var state = try #require(MediaRequest(pairing: pair, subject: exact))
            state.resolve(.missing, for: exact, in: library)
            state.reconcile(.none, reference: nil, revision: 1, for: exact, from: pair)
            #expect(state.confirm(alternative, eligible: true) == nil)
            let accepted = state.confirm(exact, eligible: true)
            let attempt = try #require(accepted)
            state.uncertain(attempt)
            #expect(state.action(eligible: true) == .refreshStatus)
            #expect(state.confirm(exact, eligible: true) == nil)
            state.reconcile(.pending, reference: "own", revision: 2, for: exact, from: pair)
            let early = state.beginScan()
            let old = try #require(early)
            state.reconcile(.complete, reference: "own", revision: 4, for: exact, from: pair)
            state.reconcile(.denied, reference: "own", revision: 3, for: exact, from: pair)
            #expect(state.action() == .checkLibrary)
            let later = state.beginScan()
            let fresh = try #require(later)
            state.finishScan(fresh, access: .playable(resumable: false), for: alternative, in: library)
            let other = LibraryScope(connectionID: library.connectionID, profileID: UUID())
            state.finishScan(fresh, access: .playable(resumable: false), for: exact, in: other)
            #expect(state.action() == .checkLibrary)
            state.finishScan(fresh, access: .playable(resumable: true), for: exact, in: library)
            state.finishScan(old, access: .missing, for: exact, in: library)
            state.finishScan(fresh, access: .partial, for: exact, in: library)
            #expect(state.action() == .resume)
            #expect(state.decision == .complete)
        }
    }

    @Test func freshSynchronousLookupAndDisconnectInvalidateInFlightWork() throws {
        let subject = MediaRequest.Subject.recording(id: "studio")
        let pair = MediaRequest.Pairing(library: library, provider: .droppedNeedle, account: account)
        var state = try #require(MediaRequest(pairing: pair, subject: subject))
        let first = state.beginScan()
        state.resolve(.restricted, for: subject, in: library)
        state.finishScan(try #require(first), access: .playable(resumable: false), for: subject, in: library)
        #expect(state.action(eligible: true) == .saveLocally)
        let second = state.beginScan()
        state.disconnect()
        state.finishScan(try #require(second), access: .playable(resumable: false), for: subject, in: library)
        let disconnected = state.beginScan()
        #expect(disconnected == nil)
        #expect(state.access == .unknown)
        #expect(state.reference == nil)
    }

    @Test func twoClientsReconcileOnePersonalRequestAcrossSeparateLibraries() throws {
        let recording = MediaRequest.Subject.recording(id: "studio")
        let pair = MediaRequest.Pairing(library: library, provider: .droppedNeedle, account: account)
        let preferred = LibraryScope(connectionID: UUID(), profileID: library.profileID)
        let other = MediaRequest.Pairing(library: preferred, provider: .droppedNeedle, account: account)
        var first = try #require(MediaRequest(pairing: pair, subject: recording))
        var second = try #require(MediaRequest(pairing: other, subject: recording))
        for client in [0, 1] {
            var device = client == 0 ? first : second
            device.resolve(.missing, for: recording, in: device.pairing.library)
            device.reconcile(.none, reference: nil, revision: 1, for: recording, from: device.pairing)
            let attempt = device.confirm(recording, eligible: true)
            #expect(attempt != nil)
            #expect(device.confirm(recording, eligible: true) == nil)
            device.reconcile(.approved, reference: "one", revision: 2, for: recording, from: device.pairing)
            if client == 0 { first = device } else { second = device }
        }
        first.resolve(.playable(resumable: false), for: recording, in: library)
        second.resolve(.playable(resumable: false), for: recording, in: library)
        #expect(first.reference == second.reference)
        #expect(first.action() == .play)
        #expect(second.action() == .requested)
        second.resolve(.alternative, for: recording, in: preferred)
        #expect(second.action() == .inspectAlternative)
        second.resolve(.playable(resumable: false), for: recording, in: preferred)
        #expect(second.action() == .play)
    }
}
