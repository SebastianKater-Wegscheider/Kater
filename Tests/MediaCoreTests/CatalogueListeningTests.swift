// SPDX-License-Identifier: MPL-2.0
#if DEBUG && !KATER_IOS15
import Foundation
import Testing
@testable import MediaCore

struct CatalogueListeningTests {
    private let scope = LibraryScope(connectionID: UUID(), profileID: UUID())
    private let group = UUID(), release = UUID()

    private func source(_ service: MusicService = .droppedNeedle) -> MusicConnection {
        MusicConnection(scope: scope, service: service, address: "https://music.example.org",
                        name: "Library", username: "listener")
    }

    private func hit(_ id: UUID?, kind: MusicCatalogue.Kind = .track) -> MusicCatalogue.Hit {
        .init(kind: kind, title: "Stars", artist: "Eos", disambiguation: nil, year: nil, inLibrary: false,
              place: .notHeld, musicbrainzId: id?.uuidString,
              remoteTrack: .init(releaseGroupMbid: group.uuidString, releaseMbid: release.uuidString,
                                 albumTitle: "Dawn", artistMbid: nil, durationSeconds: 240),
              typeInfo: nil, requested: false, artMissing: nil)
    }

    @Test func onlyTypedRecordingIDsReachThePairedProvider() throws {
        let id = UUID()
        let song = hit(id)
        #expect(CatalogueListening(song, via: source(.navidrome)) == nil)
        #expect(CatalogueListening(hit(nil), via: source()) == nil)
        #expect(CatalogueListening(hit(id, kind: .album), via: source()) == nil)
        #expect(CatalogueListening(hit(id, kind: .artist), via: source()) == nil)
        let plan = try #require(CatalogueListening(song, via: source()))
        let track = try #require(plan.tracks.first)
        #expect(track.id == MusicID(scope: scope, kind: .track, value: "tr-" + id.uuidString.lowercased()))
        #expect(track.catalogueOnly == true && track.seconds == 240)
        let other = LibraryScope(connectionID: scope.connectionID, profileID: UUID())
        let match = MusicTrack(id: MusicID(scope: scope, kind: .track, value: "owned"),
                               title: "Stars", musicBrainzID: id)
        #expect(CatalogueListening.recording(song, in: [track, match], scope: scope).map(\.id) == [match.id])
        #expect(CatalogueListening.recording(song, in: [match], scope: other).isEmpty)
        #expect(CatalogueListening.recording(hit(UUID()), in: [match], scope: scope).isEmpty)
    }

    @Test func orderedOccurrencesKeepTheirSelectedIndex() throws {
        let first = hit(UUID()), second = hit(UUID())
        let songs = [first, hit(nil), second, first].enumerated().map {
            DroppedNeedle.AlbumSong(disc: 1, position: $0.offset + 1, hit: $0.element)
        }
        let plan = try #require(CatalogueListening(second, via: source(), album: songs, at: 2))
        #expect(plan.index == 1 && plan.tracks.map(\.number) == [1, 3, 4])
        #expect(CatalogueListening(first, via: source(), album: songs, at: 2) == nil)
        #expect(CatalogueListening(first, via: source(), album: songs, at: -1) == nil)
        var queue = MusicQueue()
        let started = queue.start(plan.tracks, at: plan.index)
        #expect(started && queue.successor?.track.musicBrainzID == first.identity)
        #expect(queue.order.first?.id != queue.order.last?.id)
        #expect(MusicQueue.restore(try JSONEncoder().encode(queue), in: scope) == nil)
    }

    @Test func lateAlbumMetadataCannotReplaceAnOccurrenceOrAnEdit() throws {
        let selection = try #require(CatalogueListening(hit(UUID()), via: source())?.tracks.first)
        let next = try #require(CatalogueListening(hit(UUID()), via: source())?.tracks.first)
        var queue = MusicQueue()
        queue.start([selection], at: 0)
        let first = try #require(queue.current?.id)
        queue.record(3, for: first)
        queue.continueAlbum(after: first, with: [next, next])
        #expect(queue.current?.id == first && queue.elapsed == 3)
        #expect(queue.upcoming.map(\.track.id) == [next.id, next.id])
        #expect(Set(queue.upcoming.map(\.id)).count == 2)
        queue.start([selection], at: 0)
        queue.continueAlbum(after: first, with: [next])
        #expect(queue.upcoming.isEmpty)
        let current = try #require(queue.current?.id)
        let wrong = MusicTrack(id: MusicID(scope: .init(connectionID: UUID()), kind: .track, value: "c"), title: "Dusk")
        queue.continueAlbum(after: current, with: [next, wrong])
        #expect(queue.upcoming.isEmpty)
        queue.insert(selection, next: true)
        queue.continueAlbum(after: current, with: [next])
        #expect(queue.upcoming.map(\.track.id) == [selection.id])
    }

    @Test func onlyExactEditionsMatch() {
        let songs = [DroppedNeedle.AlbumSong(disc: 1, position: 1, hit: hit(UUID()))]
        func matches(_ id: UUID?, _ selected: UUID) -> Bool {
            let album = MusicAlbum(id: .init(scope: scope, kind: .album, value: "alpha"), name: "Dawn", releaseID: id)
            return CatalogueListening.matches(album, group: hit(selected, kind: .album), songs: songs)
        }
        #expect(matches(group, group))
        #expect(matches(release, group))
        #expect(!matches(release, UUID()))
        #expect(!matches(nil, group))
        #expect(!matches(UUID(), group))
    }

    @Test func uncertainAndTerminalResponsesDoNotScheduleAutoplay() {
        for state in [DroppedNeedle.Status.uncertain, .checking, .denied, .limited, .rejected,
                      .cancelled, .cancelling, .failed, .incomplete] {
            #expect(!state.allowsPlaybackWait)
        }
        #expect(DroppedNeedle.Status.downloading.allowsPlaybackWait)
        #expect(DroppedNeedle.Status.imported.allowsPlaybackWait)
    }
}
#endif
