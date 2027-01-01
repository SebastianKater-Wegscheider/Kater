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
    private var heard: [UUID]?
    public private(set) var index = 0
    public private(set) var elapsed: Double = 0
    public var repeatMode: RepeatMode = .off

    public init() {}

    public var shuffled: Bool { original != nil }
    public var current: Entry? { order.indices.contains(index) ? order[index] : nil }
    public var upcoming: ArraySlice<Entry> { order.dropFirst(index + 1) }
    public var scope: LibraryScope? { current?.track.id.scope }

    /// Only occurrences actually heard in this queue. Starting an album
    /// midway or skipping an unavailable file does not create false history.
    public var history: [Entry] {
        guard let heard else { return [] }
        let entries = Dictionary(uniqueKeysWithValues: order.prefix(index).map { ($0.id, $0) })
        return heard.reversed().compactMap { entries[$0] }
    }

    public mutating func markHeard(_ id: UUID) {
        guard current?.id == id, heard?.last != id else { return }
        var played = heard ?? []
        played.removeAll { $0 == id }
        played.append(id)
        heard = played
    }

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
        #if !KATER_IOS15 && (KATER_TEST || DEBUG)
        guard !queue.order.contains(where: { $0.track.catalogueOnly == true }) else { return nil }
        #endif
        let ids = Set(queue.order.map(\.id))
        guard ids.count == queue.order.count else { return nil }
        if let original = queue.original, original.count != ids.count || Set(original) != ids { return nil }
        if let heard = queue.heard {
            let played = Set(heard)
            guard played.count == heard.count, played.isSubset(of: ids) else { return nil }
        }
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
        heard = nil
        if shuffle {
            original = order.map(\.id)
            order.shuffle()
            index = 0
        }
        return true
    }

    #if !KATER_IOS15 && (KATER_TEST || DEBUG)
    /// Album metadata can arrive after audio has started. Do not replace
    /// the current occurrence, its progress, repeat mode or a user edit.
    public mutating func continueAlbum(after occurrence: UUID, with tracks: [MusicTrack]) {
        guard let current, current.id == occurrence, order.count == 1, !shuffled,
              tracks.allSatisfy({ Self.valid($0, in: current.track.id.scope) }) else { return }
        order += tracks.map { Entry(id: UUID(), track: $0, added: false) }
    }
    #endif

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

    /// The exact occurrence to prepare for a natural end. A manual Next
    /// bypasses Repeat One, including when both songs have the same provider ID.
    public var successor: Entry? {
        nextIndex(completed: true).map { order[$0] }
    }

    private func nextIndex(completed: Bool) -> Int? {
        guard current != nil else { return nil }
        if completed && repeatMode == .one { return index }
        if index + 1 < order.count { return index + 1 }
        return repeatMode == .all ? 0 : nil
    }

    /// Ignore stale completion notifications after a skip or replacement.
    @discardableResult
    public mutating func advance(from id: UUID, completed: Bool = false) -> Bool {
        guard current?.id == id else { return false }
        guard let next = nextIndex(completed: completed) else {
            if completed { elapsed = 0 }
            return false
        }
        index = next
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
        heard?.removeAll { $0 == id }
    }

    #if !os(tvOS) && !KATER_IOS15 && (KATER_TEST || DEBUG)
    /// Drop every occurrence of a deleted file, including its shuffle
    /// position and history. Shared and streaming occurrences stay intact.
    public mutating func retainDownloads(_ files: Set<UUID>) {
        guard let active = current else { return }
        let removed = Set(order.filter { $0.track.localCopy.map { !files.contains($0) } == true }.map(\.id))
        guard !removed.isEmpty else { return }
        if removed.contains(active.id) { self = Self(); return }
        order.removeAll { removed.contains($0.id) }
        original?.removeAll { removed.contains($0) }
        heard?.removeAll { removed.contains($0) }
        index = order.firstIndex { $0.id == active.id } ?? 0
    }
    #endif

    public mutating func clearUpcoming() {
        let dropped = Set(upcoming.map(\.id))
        order.removeLast(dropped.count)
        original?.removeAll { dropped.contains($0) }
        heard?.removeAll { dropped.contains($0) }
    }
}
