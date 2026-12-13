import Foundation

extension Shelf {
    /// Guides vary from two listings per channel to several days of schedules.
    /// Refresh before the last hour runs out and limit short feeds to twice an hour.
    mutating func applyGuide(_ schedule: [String: [Programme]], now: Date) {
        var end: Date?
        for index in channels.indices {
            let listings = schedule[channels[index].guideID] ?? []
            channels[index].programmes = listings
            if let last = listings.last, last.end > (end ?? .distantPast) { end = last.end }
        }
        guideFailed = false
        guideLastUpdated = now
        let interval = end.map { $0.timeIntervalSince(now) - 3600 } ?? 4 * 3600
        guideRefreshAfter = now.addingTimeInterval(max(1800, min(interval, 4 * 3600)))
    }

    /// The playlist succeeded but the schedule did not. Keep current/future
    /// listings only for the same account, station and guide mapping. Keep
    /// stream URLs, groups and the channel list from the new response.
    public mutating func keepAvailableListings(from previous: Shelf, now: Date = Date()) {
        guard guideFailed else { return }
        guideRefreshAfter = nil
        let old = Dictionary(previous.channels.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for i in channels.indices {
            guard let match = old[channels[i].id], !match.guideID.isEmpty,
                match.guideID == channels[i].guideID
            else { continue }
            let remaining = match.programmes.filter { $0.end > now }
            if !remaining.isEmpty {
                channels[i].programmes = remaining
                guideLastUpdated = previous.guideLastUpdated ?? previous.updated
            }
        }
    }
}
