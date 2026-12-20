import Foundation

extension Shelf {
    public mutating func adoptGuideTiming(from refreshed: Shelf) {
        guideRefreshAfter = refreshed.guideRefreshAfter
        guideLastUpdated = refreshed.guideLastUpdated
    }

    /// Guides vary from two listings per channel to several days of schedules.
    /// Refresh before the last hour runs out and limit short feeds to twice an hour.
    mutating func applyGuide(_ schedule: [String: [Programme]], now: Date) {
        var end: Date?
        for index in channels.indices {
            let listings = schedule[channels[index].guideID] ?? []
            channels[index].programmes = listings
            if let last = listings.last, last.end > (end ?? .distantPast) { end = last.end }
        }
        recordGuideRefresh(end: end, now: now)
    }

    private mutating func recordGuideRefresh(end: Date?, now: Date) {
        guideFailed = false
        guideLastUpdated = now
        let interval = end.map { $0.timeIntervalSince(now) - 3600 } ?? 4 * 3600
        guideRefreshAfter = now.addingTimeInterval(max(1800, min(interval, 4 * 3600)))
    }

    // A nil due date means there is no scheduled guide work. A transient
    // failure needs a new attempt even after a full lineup refresh.
    mutating func recordGuideFailure(now: Date) {
        guideFailed = true
        guideRefreshAfter = now.addingTimeInterval(1800)
    }

    func canRefreshGuide(for account: Account, now: Date) -> Bool {
        guard !channels.isEmpty, accessRevoked != true, (0..<43_200).contains(now.timeIntervalSince(updated)) else {
            return false
        }
        let prefix = account.mediaID("")
        for channel in channels {
            guard channel.id.hasPrefix(prefix) else { return false }
            guard channel.url.query != nil else { continue }
            let query = URLComponents(url: channel.url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            for pair in query where ["exp", "expires"].contains(pair.name.lowercased()) {
                if let epoch = pair.value.flatMap(Double.init), epoch <= now.timeIntervalSince1970 + 14_400 {
                    return false
                }
            }
        }
        return true
    }

    /// Replace the time span each station actually supplied. Leave unrelated
    /// stations alone, including still-available archive programmes.
    mutating func mergeGuide(_ schedule: Guide.Schedule, now: Date) throws -> Bool {
        var changed = guideFailed
        var latest: Date?
        for i in channels.indices {
            try Task.checkCancellation()
            let station = channels[i]
            let fresh = schedule.programmes[station.guideID] ?? []
            let cutoff = now.addingTimeInterval(-(station.catchUp?.history ?? 0))
            var listings = station.programmes
            if let first = fresh.first, let end = fresh.last?.end {
                latest = max(latest ?? .distantPast, end)
                if listings != fresh {
                    let older = listings.filter { $0.end > cutoff && $0.end <= first.start }
                    let later = listings.filter { $0.start >= end }
                    listings = older + fresh + later
                }
            } else if (listings.first?.end ?? .distantFuture) <= cutoff {
                listings.removeAll { $0.end <= cutoff }
            }
            if listings != station.programmes {
                channels[i].programmes = listings
                changed = true
            }
            if station.logo == nil, let logo = schedule.logos[station.guideID] {
                channels[i].logo = logo
                changed = true
            }
        }
        guard let latest else { throw PlaybackIssue.invalidData }
        recordGuideRefresh(end: latest, now: now)
        return changed
    }

    /// The playlist succeeded but the schedule did not. Keep current/future
    /// listings only for the same account, station and guide mapping. Keep
    /// stream URLs, groups and the channel list from the new response.
    public mutating func keepAvailableListings(from previous: Shelf, now: Date = Date()) {
        guard guideFailed else { return }
        if guideRefreshAfter == nil { recordGuideFailure(now: now) }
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
