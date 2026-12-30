import Foundation

public enum SkipMode: String, Sendable, CaseIterable {
    case off, manual, automatic

    public static func mode(for kind: String, defaults: UserDefaults = .standard) -> Self {
        let field: ConfigurationSnapshot.Preference
        switch kind {
        case "Intro": field = .introMode
        case "Recap": field = .recapMode
        case "Outro": field = .creditsMode
        default: return .manual
        }
        if let value = defaults.string(forKey: field.rawValue), let mode = Self(rawValue: value) { return mode }
        if kind == "Intro", defaults.bool(forKey: ConfigurationSnapshot.Preference.skipIntros.rawValue) { return .automatic }
        return .manual
    }
}

/// A manual action on the TV picture is independent of the autoplay clock.
public enum TVEpisodeAction: Equatable, Sendable {
    case skip(MediaSegment)
    case next(MediaSegment?)

    public static func resolve(
        marker: MediaSegment?, position: Double, duration: Double, hasNext: Bool, controls: Bool
    ) -> Self? {
        guard duration.isFinite, position >= 0, position < duration else { return nil }
        if let marker, marker.contains(position, duration: duration) {
            if marker.isFinalCredits(duration: duration) {
                return hasNext ? .next(marker) : .skip(marker)
            }
            if marker.kind == "Outro", marker.end >= duration { return nil }
            return .skip(marker)
        }
        return hasNext && controls && duration > 30 && position >= duration - 30 ? .next(nil) : nil
    }
}

public struct ViewingRun: Sendable {
    public private(set) var items = 1
    public private(set) var unattended = 1
    public private(set) var cancelled = false
    public private(set) var remaining: Int?

    public init() {}

    public mutating func advance(automatic: Bool) {
        items += 1
        unattended = automatic ? unattended + 1 : 1
        cancelled = false
        remaining = nil
    }

    public mutating func interacted() { unattended = 1 }
    public mutating func cancel() { cancelled = true }
    public mutating func resetClock() { remaining = nil }

    public func shouldStop(limit: Int, endOfItem: Bool) -> Bool {
        endOfItem || (limit > 0 && items >= limit)
    }

    public func needsConfirmation(after count: Int) -> Bool { count > 0 && unattended >= count }

    /// Manual credits count down over the last seconds without cutting the credits short.
    /// A marker followed by another scene is never a reason to advance to the next item.
    public static func countsDuringCredits(
        _ marker: MediaSegment, mode: SkipMode, duration: Double, position: Double, rate: Double, seconds: Int
    ) -> Bool {
        guard mode != .off, marker.isFinalCredits(duration: duration), marker.contains(position, duration: duration)
        else { return false }
        return mode == .automatic || (duration - position) / max(rate, 0.1) <= Double(seconds)
    }

    public mutating func tick(seconds: Int) -> Bool {
        guard !cancelled else { return false }
        remaining = max(0, (remaining ?? seconds) - 1)
        return remaining == 0
    }

    public static func resume(at position: Double, lastPlayed: String?, now: Date = .now) -> Double {
        guard position > 0, let lastPlayed,
            let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: lastPlayed.contains(".")).parse(lastPlayed)
        else { return position }
        return resume(at: position, after: now.timeIntervalSince(date))
    }

    public static func resume(at position: Double, after seconds: TimeInterval) -> Double {
        seconds >= 15 * 60 ? max(0, position - 10) : position
    }

    public static func secondsLeft(duration: Double, position: Double, rate: Double) -> Double? {
        guard duration.isFinite, position.isFinite, rate.isFinite, rate > 0, position >= 0, duration > position
        else { return nil }
        return (duration - position) / rate
    }
}

/// A temporary queue of distinct playable items. No accounts or stream URLs are kept here.
public struct PlaybackQueue: Sendable {
    public private(set) var items: [Film] = []

    public init() {}

    public mutating func add(_ film: Film, next: Bool = false) {
        if let index = items.firstIndex(where: { $0.id == film.id }) {
            guard next else { return }
            items.remove(at: index)
        }
        items.insert(film, at: next ? 0 : items.count)
    }

    public mutating func move(_ id: String, by offset: Int) {
        guard let index = items.firstIndex(where: { $0.id == id }), items.indices.contains(index + offset) else { return }
        items.insert(items.remove(at: index), at: index + offset)
    }

    public mutating func remove(_ id: String) { items.removeAll { $0.id == id } }
    public mutating func shuffle() { items.shuffle() }
    public mutating func clear() { items.removeAll() }

    public func first(for account: UUID) -> Film? {
        items.first { $0.id.hasPrefix(account.uuidString + "/") }
    }
}

public struct SurpriseFilter: Sendable, Equatable {
    public var genre = ""
    public var minutes = 0
    public var unwatched = true
    public init() {}

    public func matches(_ film: Film, genres: [String]) -> Bool {
        guard !unwatched || (film.played != true && !film.hasProgress),
            genre.isEmpty || genres.contains(genre) else { return false }
        return minutes == 0 || (film.duration > 0 && film.duration <= Double(minutes) * 60)
    }

    public func pick(from films: [Film], metadata: [String: TitleMetadata], excluding last: String?) -> Film? {
        selection(from: films, metadata: metadata, excluding: last).film
    }

    public func selection(from films: [Film], metadata: [String: TitleMetadata], excluding last: String?)
        -> (film: Film?, hasAlternative: Bool)
    {
        let options = films.filter { matches($0, genres: metadata[$0.scopedTitleID]?.genres ?? []) }
        guard options.count > 1 else { return (options.first, false) }
        return (options.filter { $0.id != last }.randomElement(), true)
    }
}

extension Shelf {
    /// Keep a bounded, local viewing history independent of the resume list.
    public mutating func recordViewing(_ film: Film, at date: Date = .now) {
        var dates = viewingDates ?? [:]
        dates[film.itemID] = date
        if dates.count > 200, let oldest = dates.min(by: { $0.value < $1.value })?.key { dates[oldest] = nil }
        viewingDates = dates
    }

    public func speed(for film: Film) -> Double {
        guard let series = film.seriesID, let rate = seriesSpeeds?[series],
            rate.isFinite, (0.25...4).contains(rate) else { return 1 }
        return rate
    }

    public mutating func setSpeed(_ rate: Double, for film: Film) {
        guard let series = film.seriesID, !series.isEmpty, rate.isFinite, (0.25...4).contains(rate) else { return }
        var values = seriesSpeeds ?? [:]
        values[series] = rate == 1 ? nil : rate
        seriesSpeeds = values.isEmpty ? nil : values
    }

    public func audioDelay(for ticket: Ticket) -> Int {
        audioOffsets?[ticket.item.itemID]?[ticket.mediaSource] ?? 0
    }

    public mutating func setAudioDelay(_ value: Int, for ticket: Ticket) {
        var offsets = audioOffsets ?? [:]
        let item = ticket.item.itemID
        var versions = offsets[item] ?? [:]
        versions[ticket.mediaSource] = value == 0 ? nil : min(10_000, max(-10_000, value))
        offsets[item] = versions.isEmpty ? nil : versions
        audioOffsets = offsets.isEmpty ? nil : offsets
    }

    public func subtitleDelay(for ticket: Ticket) -> Int {
        guard ticket.captionIndex >= 0 else { return 0 }
        return subtitleOffsets?[ticket.item.itemID]?[ticket.mediaSource]?[String(ticket.captionIndex)] ?? 0
    }

    public mutating func setSubtitleDelay(_ value: Int, for ticket: Ticket) {
        guard ticket.captionIndex >= 0 else { return }
        var offsets = subtitleOffsets ?? [:]
        let item = ticket.item.itemID
        let source = ticket.mediaSource
        var versions = offsets[item] ?? [:]
        var tracks = versions[source] ?? [:]
        tracks[String(ticket.captionIndex)] = value == 0 ? nil : min(10_000, max(-10_000, value))
        versions[source] = tracks.isEmpty ? nil : tracks
        offsets[item] = versions.isEmpty ? nil : versions
        subtitleOffsets = offsets.isEmpty ? nil : offsets
    }
}

/// A completed vertical stroke in the middle of the picture advances one row.
/// Reserve the edges for brightness and volume, even if the drag crosses inwards.
public enum ChannelSwipe: Sendable {
    case previous, next

    public init?(startX: Double, width: Double, horizontal: Double, vertical: Double) {
        guard width > 0, (0.2...0.8).contains(startX / width),
            abs(vertical) >= 48, abs(vertical) > 1.5 * abs(horizontal)
        else { return nil }
        self = vertical < 0 ? .next : .previous
    }
}

/// Integrate short arcs across the angle wrap. A lift or a trip across the
/// centre starts a new gesture without committing an accidental jump.
public struct JogWheel: Sendable {
    private var last: Double?
    public init() {}

    public mutating func change(x: Double, y: Double) -> Double {
        guard x.isFinite, y.isFinite, hypot(x, y) > 0.48 else { last = nil; return 0 }
        let angle = atan2(y, x)
        defer { last = angle }
        guard let last else { return 0 }
        let arc = atan2(sin(last - angle), cos(last - angle))
        guard abs(arc) <= .pi / 2 + 0.001 else { return 0 }
        return arc * 60 / (2 * .pi)
    }
}

public enum SoundPreset: String, Sendable, CaseIterable {
    case original = "Original"
    case dialogue = "Dialogue"
    case night = "Night"

    /// Reserve headroom before the speech-band boost. Night mode attenuates
    /// bass and overall level using filters present in the LGPL recipe.
    public var filter: String {
        switch self {
        case .original: ""
        case .dialogue: "lavfi=[volume=-3dB,equalizer=f=2400:t=q:w=0.8:g=3]"
        case .night: "lavfi=[volume=-6dB,equalizer=f=90:t=q:w=0.55:g=-6]"
        }
    }
}
