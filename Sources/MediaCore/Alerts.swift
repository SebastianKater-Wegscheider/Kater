import Foundation

/// A show is followed within one server account. An incomplete scan, removal
/// and re-addition must never turn a known episode into a new one.
public struct EpisodeFollow: Codable, Sendable {
    public private(set) var id = UUID()
    private var known: Set<String>

    public init(series: String, films: [Film]) {
        known = Set(films.lazy.filter { $0.seriesID == series }.map(\.itemID))
    }

    public mutating func discover(series: String, films: [Film]) -> Int {
        let before = known.count
        for film in films where film.seriesID == series { known.insert(film.itemID) }
        return known.count - before
    }
}

public struct ProgrammeReminder: Codable, Identifiable, Sendable, Equatable {
    public var id = UUID()
    public let channel: String
    public let title: String
    public let subtitle: String?
    public private(set) var start: Date

    public init(channel: String, show: Programme) {
        self.channel = channel
        title = show.title
        subtitle = show.subtitle
        start = show.start
    }

    public func matches(channel: String, show: Programme) -> Bool {
        self.channel == channel && title == show.title && subtitle == show.subtitle && start == show.start
    }

    /// Keep a stable notification identifier through a schedule change. With
    /// no event ID in XMLTV, ambiguous repeats are unsafe to reschedule.
    public func updated(in schedule: [Programme], now: Date) -> Self? {
        let events = schedule.filter {
            $0.title == title && $0.subtitle == subtitle && abs($0.start.timeIntervalSince(start)) <= 6 * 3600
        }
        let exact = events.first { $0.start == start }
        guard let event = exact ?? (events.count == 1 ? events.first : nil), event.start > now else { return nil }
        var copy = self
        copy.start = event.start
        return copy
    }
}

extension Shelf {
    public mutating func refreshReminders(now: Date) -> [UUID] {
        guard let reminders, !reminders.isEmpty, !guideFailed else { return [] }
        let byID = Dictionary(channels.map { ($0.id, $0.programmes) }, uniquingKeysWith: { first, _ in first })
        let current = reminders.compactMap { $0.updated(in: byID[$0.channel] ?? [], now: now) }
        let keep = Set(current.map(\.id))
        self.reminders = current
        return reminders.map(\.id).filter { !keep.contains($0) }
    }
}
