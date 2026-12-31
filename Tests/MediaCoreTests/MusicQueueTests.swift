// SPDX-License-Identifier: MPL-2.0
import Foundation
import MediaCore
import Testing

struct MusicQueueTests {
    private let scope = LibraryScope(connectionID: UUID(), profileID: UUID())
    private func song(_ name: String, in source: LibraryScope? = nil) -> MusicTrack {
        MusicTrack(id: MusicID(scope: source ?? scope, kind: .track, value: name), title: name)
    }

    @Test func duplicateTracksRestoreIndependently() throws {
        var queue = MusicQueue()
        let started = queue.start([song("A"), song("B"), song("A"), song("C")], at: 2)
        #expect(started)
        let active = try #require(queue.current?.id)
        #expect(active != queue.order[0].id)
        queue.record(28.5, for: active)
        queue.toggleShuffle()
        queue.repeatMode = .one
        let data = try JSONEncoder().encode(queue)
        var restored = try #require(MusicQueue.restore(data, in: scope))
        #expect(restored.current?.id == active && restored.elapsed == 28.5 && restored.shuffled)
        #expect(restored.repeatMode == .one)
        restored.toggleShuffle()
        #expect(restored.order.map(\.track.title) == ["A", "B", "A", "C"])
        let other = LibraryScope(connectionID: scope.connectionID, profileID: UUID())
        #expect(MusicQueue.restore(data, in: other) == nil)
        #expect(MusicQueue.restore(Data(data.dropLast()), in: scope) == nil)
        let rejectedMix = !restored.start([song("D"), song("A", in: other)], at: 0)
        #expect(rejectedMix)
        restored.insert(song("B", in: other), next: true)
        #expect(restored.current?.id == active && restored.order.count == 4)
    }

    @Test func editsDoNotReplaceTheCurrentOccurrence() throws {
        var queue = MusicQueue()
        queue.start([song("A"), song("B"), song("C")], at: 0)
        let active = try #require(queue.current?.id)
        queue.toggleShuffle()
        queue.insert(song("D"), next: false)
        queue.insert(song("D"), next: true)
        let first = try #require(queue.upcoming.first?.id)
        let last = try #require(queue.upcoming.last?.id)
        queue.move(last, to: 0)
        #expect(queue.upcoming.first?.id == last)
        queue.remove(first)
        queue.remove(active)
        queue.toggleShuffle()
        #expect(queue.order.map(\.track.title) == ["A", "B", "C", "D"])
        #expect(queue.current?.id == active && queue.order.last?.id == last)
        queue.clearUpcoming()
        #expect(queue.order.count == 1 && queue.current?.id == active)
    }

    @Test func historyContainsOnlyPlayedOccurrencesInListeningOrder() throws {
        var queue = MusicQueue()
        queue.start([song("A"), song("B"), song("A"), song("C")], at: 2)
        let first = queue.order[0].id
        let duplicate = queue.order[2].id
        queue.markHeard(first)
        queue.markHeard(duplicate)
        queue.markHeard(duplicate)
        #expect(queue.history.isEmpty)
        queue.select(first)
        queue.markHeard(first)
        queue.select(queue.order[3].id)
        #expect(queue.history.map(\.id) == [first, duplicate])
        queue.toggleShuffle()
        let data = try JSONEncoder().encode(queue)
        var restored = try #require(MusicQueue.restore(data, in: scope))
        #expect(restored.history.map(\.id) == [first, duplicate])
        restored.select(first)
        restored.clearUpcoming()
        #expect(restored.history.isEmpty)
        #expect(MusicQueue.restore(try JSONEncoder().encode(restored), in: scope) != nil)
    }

    @Test func preparationFollowsTheEditedOccurrence() throws {
        var queue = MusicQueue()
        #expect(queue.successor == nil)
        queue.start([song("A"), song("B"), song("B")], at: 0)
        let first = queue.order[0].id
        let removed = queue.order[1].id
        let duplicate = queue.order[2].id
        #expect(queue.successor?.id == removed)
        queue.move(duplicate, to: 0)
        #expect(queue.successor?.id == duplicate)
        queue.remove(removed)
        #expect(queue.successor?.id == duplicate)
        queue.repeatMode = .one
        #expect(queue.successor?.id == first)
        queue.advance(from: first)
        #expect(queue.successor?.id == duplicate)
        queue.repeatMode = .all
        #expect(queue.successor?.id == first)
        queue.advance(from: duplicate, completed: true)
        #expect(queue.current?.id == first)
        queue.repeatMode = .off
        queue.clearUpcoming()
        #expect(queue.successor == nil)
        queue.insert(song("C"), next: false)
        queue.insert(song("D"), next: true)
        #expect(queue.successor?.track.title == "D")
        queue.toggleShuffle()
        let prepared = try #require(queue.successor)
        queue.advance(from: first, completed: true)
        queue.toggleShuffle()
        #expect(queue.current?.id == prepared.id)
        #expect(queue.order.map(\.track.title) == ["A", "D", "C"])
    }

    @Test func completionAndManualTransport() throws {
        var queue = MusicQueue()
        queue.start([song("A"), song("B")], at: 0)
        let first = queue.order[0].id
        let last = queue.order[1].id
        queue.repeatMode = .one
        let repeated = queue.advance(from: first, completed: true)
        #expect(repeated)
        #expect(queue.current?.id == first)
        let manual = queue.advance(from: first)
        #expect(manual)
        let stale = !queue.advance(from: first, completed: true)
        #expect(stale)
        queue.record(62, for: first)
        #expect(queue.current?.id == last && queue.elapsed == 0)
        queue.record(15, for: last)
        queue.previous()
        #expect(queue.current?.id == last && queue.elapsed == 0)
        queue.previous()
        #expect(queue.current?.id == first)
        queue.repeatMode = .all
        queue.previous()
        #expect(queue.current?.id == last)
        let wrapped = queue.advance(from: last, completed: true)
        #expect(wrapped)
        #expect(queue.current?.id == first)
        queue.repeatMode = .off
        queue.select(last)
        let ended = !queue.advance(from: last, completed: true)
        #expect(ended)
    }
}
