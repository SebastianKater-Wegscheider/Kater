// SPDX-License-Identifier: MPL-2.0
import Foundation

/// A snapshot contains provider identifiers and display metadata only. Resolve
/// the actual playback lease after the listener chooses an occurrence.
public struct MusicQueue: Codable, Sendable {
    public struct Entry: Identifiable, Codable, Sendable {
        public let id: UUID
        public let track: MusicTrack
        public let added: Bool
    }

    public enum RepeatMode: String, Codable, Sendable { case off, all, one }

    public private(set) var order: [Entry] = []
    private var original: [UUID]?
    public private(set) var index = 0
    public private(set) var elapsed: Double = 0
    public var repeatMode: RepeatMode = .off

    public init() {}

    public var shuffled: Bool { original != nil }
    public var current: Entry? { order.indices.contains(index) ? order[index] : nil }
    public var upcoming: ArraySlice<Entry> { order.dropFirst(index + 1) }
    public var scope: LibraryScope? { current?.track.id.scope }

    private static func valid(_ track: MusicTrack, in scope: LibraryScope) -> Bool {
        track.id.scope == scope && track.id.kind == .track && !track.id.value.isEmpty
            && (track.album.map { $0.scope == scope && $0.kind == .album } ?? true)
            && (track.artwork.map { $0.scope == scope && $0.kind == .artwork } ?? true)
    }

    /// Reject a damaged snapshot or a queue for another profile or connection.
    public static func restore(_ data: Data, in scope: LibraryScope) -> MusicQueue? {
        guard let queue = try? JSONDecoder().decode(Self.self, from: data),
              queue.current != nil, queue.elapsed.isFinite, queue.elapsed >= 0,
              queue.order.allSatisfy({ valid($0.track, in: scope) }) else { return nil }
        let ids = Set(queue.order.map(\.id))
        guard ids.count == queue.order.count else { return nil }
        if let original = queue.original, original.count != ids.count || Set(original) != ids { return nil }
        return queue
    }

    @discardableResult
    public mutating func start(_ tracks: [MusicTrack], at position: Int, shuffle: Bool = false) -> Bool {
        guard tracks.indices.contains(position) else { return false }
        let source = tracks[position].id.scope
        guard tracks.allSatisfy({ Self.valid($0, in: source) }) else { return false }
        order = tracks.map { Entry(id: UUID(), track: $0, added: false) }
        index = position
        elapsed = 0
        original = nil
        if shuffle {
            original = order.map(\.id)
            order.shuffle()
            index = 0
        }
        return true
    }

    public mutating func record(_ seconds: Double, for id: UUID) {
        guard current?.id == id, seconds.isFinite, seconds >= 0 else { return }
        elapsed = seconds
    }

    @discardableResult
    public mutating func select(_ id: UUID) -> Bool {
        guard let target = order.firstIndex(where: { $0.id == id }) else { return false }
        index = target
        elapsed = 0
        return true
    }

    /// Ignore stale completion notifications after a skip or replacement.
    @discardableResult
    public mutating func advance(from id: UUID, completed: Bool = false) -> Bool {
        guard current?.id == id else { return false }
        if completed && repeatMode == .one {
            elapsed = 0
            return true
        }
        if index + 1 < order.count {
            index += 1
        } else if repeatMode == .all {
            index = 0
        } else {
            if completed { elapsed = 0 }
            return false
        }
        elapsed = 0
        return true
    }

    public mutating func previous() {
        if elapsed < 3 {
            if index > 0 { index -= 1 }
            else if repeatMode == .all { index = max(0, order.count - 1) }
        }
        elapsed = 0
    }

    public mutating func toggleShuffle() {
        guard let active = current else { return }
        if let original {
            let entries = Dictionary(uniqueKeysWithValues: order.map { ($0.id, $0) })
            order = original.compactMap { entries[$0] }
            index = order.firstIndex { $0.id == active.id } ?? 0
            self.original = nil
        } else {
            original = order.map(\.id)
            order[(index + 1)...].shuffle()
        }
    }

    public mutating func insert(_ track: MusicTrack, next: Bool) {
        guard let active = current, Self.valid(track, in: active.track.id.scope) else { return }
        let entry = Entry(id: UUID(), track: track, added: true)
        order.insert(entry, at: next ? index + 1 : order.count)
        if let position = original?.firstIndex(of: active.id) {
            if next { original?.insert(entry.id, at: position + 1) }
            else { original?.append(entry.id) }
        }
    }

    /// An offset in Playing Next excludes both history and the current song.
    public mutating func move(_ id: UUID, to offset: Int) {
        guard offset >= 0, offset < upcoming.count, let from = upcoming.firstIndex(where: { $0.id == id }) else { return }
        let target = index + 1 + offset
        let entry = order.remove(at: from)
        order.insert(entry, at: target)
    }

    public mutating func remove(_ id: UUID) {
        guard let at = upcoming.firstIndex(where: { $0.id == id }) else { return }
        order.remove(at: at)
        original?.removeAll { $0 == id }
    }

    public mutating func clearUpcoming() {
        let dropped = Set(upcoming.map(\.id))
        order.removeLast(dropped.count)
        original?.removeAll { dropped.contains($0) }
    }
}
