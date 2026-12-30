// SPDX-License-Identifier: MPL-2.0
import Foundation
import MediaCore
import Testing

struct MediaRequestTests {
    private let library = LibraryScope(connectionID: UUID(), profileID: UUID())
    private let album = MediaRequest.Subject.album(edition: "Harbour Lights")
    private func provider(_ service: MediaRequest.Provider) -> MediaRequest.Pairing {
        .init(library: library, provider: service, account: UUID())
    }

    @Test func availabilityIsIndependentOfTheRequest() throws {
        let owner = provider(.droppedNeedle)
        var state = try #require(MediaRequest(pairing: owner, subject: album))
        #expect(state.action() == .checkLibrary)
        state.resolve(.missing, for: album, in: library)
        #expect(state.action() == .saveLocally)
        #expect(state.confirm(album) == nil)
        #expect(state.action(eligible: true) == .refreshStatus)
        state.reconcile(.none, reference: nil, revision: 1, for: album, from: owner)
        #expect(state.action(eligible: true) == .confirmRequest)
        #expect(state.confirm(.recording(id: "Red Ferry"), eligible: true) == nil)
        let submitted = state.confirm(album, eligible: true)
        let token = try #require(submitted)
        #expect(state.action() == .sending)
        #expect(state.confirm(album, eligible: true) == nil)
        state.uncertain(token)
        #expect(state.confirm(album, eligible: true) == nil)
        state.reconcile(.pending, reference: "r1", revision: 2, for: album, from: owner)
        #expect(state.action() == .requested)
        state.reconcile(.complete, reference: "r1", revision: 4, for: album, from: owner)
        state.reconcile(.approved, reference: "r1", revision: 3, for: album, from: owner)
        #expect(state.action() == .checkLibrary)
        state.resolve(.playable(resumable: false), for: album, in: library)
        #expect(state.action() == .play)
        state.reconcile(.failed, reference: "r1", revision: 5, for: album, from: owner)
        #expect(state.action() == .play)
    }

    @Test func onlyThePairedAccountCanAffectStatus() throws {
        let owner = provider(.seerr)
        let season = MediaRequest.Subject.seasons(series: "Blue Line", numbers: [2])
        #expect(MediaRequest(pairing: owner, subject: album) == nil)
        #expect(MediaRequest(pairing: owner, subject: .seasons(series: "Blue Line", numbers: [])) == nil)
        var state = try #require(MediaRequest(pairing: owner, subject: season))
        state.resolve(.missing, for: season, in: library)
        state.reconcile(.pending, reference: "other", revision: 42, for: season, from: provider(.seerr))
        state.reconcile(.pending, reference: "other", revision: 42, for: .seasons(series: "Blue Line", numbers: [1]), from: owner)
        #expect(state.reference == nil)
        state.reconcile(.approved, reference: "mine", revision: 1, for: season, from: owner)
        state.resolve(.partial, for: season, in: library)
        #expect(state.action() == .inspectPartial)
        state.disconnect()
        state.reconcile(.complete, reference: "mine", revision: 2, for: season, from: owner)
        #expect(state.reference == nil)
        #expect(state.action(eligible: true) == .saveLocally)
    }

    @Test func narrationAndAccessMustMatch() throws {
        let owner = provider(.readMeABook)
        let book = MediaRequest.Subject.audiobook(edition: "Glass Ferry", narrator: "A", language: "de")
        var state = try #require(MediaRequest(pairing: owner, subject: book))
        state.resolve(.restricted, for: book, in: library)
        state.reconcile(.none, reference: nil, revision: 1, for: book, from: owner)
        #expect(state.action(eligible: true) == .saveLocally)
        #expect(state.action(accessOnly: true) == .askForAccess)
        state.resolve(.playable(resumable: false), for: .audiobook(edition: "Glass Ferry", narrator: "B", language: "de"), in: library)
        state.resolve(.playable(resumable: false), for: book, in: .init(connectionID: UUID(), profileID: UUID()))
        #expect(state.access == .restricted)
        state.resolve(.alternative, for: book, in: library)
        #expect(state.action() == .inspectAlternative)
        state.resolve(.playable(resumable: true), for: book, in: library)
        #expect(state.action() == .resume)
    }

    @Test func unavailableDecisionsDoNotRetry() throws {
        let owner = provider(.droppedNeedle)
        var state = try #require(MediaRequest(pairing: owner, subject: album))
        state.resolve(.missing, for: album, in: library)
        let cases: [(MediaRequest.Decision, MediaRequest.Action)] = [
            (.limited, .limited), (.denied, .denied), (.failed, .failed), (.unavailable, .unavailable),
        ]
        for (index, pair) in cases.enumerated() {
            state.reconcile(pair.0, reference: nil, revision: UInt64(index), for: album, from: owner)
            #expect(state.action(eligible: true) == pair.1)
            #expect(state.confirm(album, eligible: true) == nil)
        }
    }
}
