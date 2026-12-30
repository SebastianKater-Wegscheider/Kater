import Foundation

/// A page follows elapsed time. The first page is anchored to the viewer's
/// local half hour, including regions whose UTC offset isn't a whole hour.
public struct GuideWindow: Sendable {
    public struct Slot: Identifiable, Sendable {
        public let show: Programme
        public let leading: Double
        public let width: Double
        public var id: Double { leading }
    }
    public let start: Date
    public let end: Date
    public let ticks: [Date]
    public init(at date: Date, columns: Int, calendar: Calendar = .current) {
        let hour = calendar.dateInterval(of: .hour, for: date)?.start ?? date
        let first = hour.addingTimeInterval(calendar.component(.minute, from: date) < 30 ? 0 : 1800)
        let count = max(1, min(columns, 96))
        start = first
        end = first.addingTimeInterval(Double(count) * 1800)
        ticks = (0..<count).map { first.addingTimeInterval(Double($0) * 1800) }
    }

    public func fraction(_ date: Date) -> Double {
        max(0, min(1, date.timeIntervalSince(start) / end.timeIntervalSince(start)))
    }

    /// The parser supplies chronological order. Preserve holes and trim
    /// duplicate/overlapping listings so taps always target a single show.
    public func slots(_ programmes: [Programme]) -> [Slot] {
        var visible = [Slot]()
        var cursor = start
        for show in programmes {
            if show.start >= end || cursor >= end { break }
            let left = max(cursor, show.start)
            let right = min(end, show.end)
            guard right > left else { continue }
            visible.append(Slot(show: show, leading: fraction(left), width: fraction(right) - fraction(left)))
            cursor = right
        }
        return visible
    }
}

/// A read-only schedule for exploring the guide before connecting a provider.
public enum GuidePreview {
    public static func channels(at date: Date) -> [Channel] {
        let first = GuideWindow(at: date, columns: 1).start
        let lineup: [(String, String, [String], String)] = [
            (
                "Summit", "Nature", ["The High Alps", "Wild Rivers", "First Snow", "Rock & Ice"],
                "Follow a team of mountain guides through the changing seasons in the Austrian Alps."
            ),
            (
                "Arena", "Sport", ["Match Day", "Extra Time", "Trackside", "Road Race"],
                "A look at the day's competitions, with highlights and interviews from the field."
            ),
            (
                "Studio", "Culture", ["In Concert", "Open Studio", "Vinyl Hour", "After Hours"],
                "Artists open their studios to share their latest music and the stories behind it."
            ),
            (
                "Metro", "News", ["City Report", "Weather", "The Brief", "Around Town"],
                "Local headlines, interviews and the forecast for the region."
            ),
            (
                "Coast", "Travel", ["Island Hopping", "Harbour Life", "Quiet Shores", "Under Sail"],
                "Travel by boat along the Adriatic coast and meet the people who live there."
            ),
            (
                "Table", "Food", ["Fresh Pasta", "Farm to Table", "Bread", "At the Market"],
                "A visit to a local market inspires a menu built around seasonal ingredients."
            ),
        ]
        return lineup.enumerated().map { index, entry in
            let (name, category, titles, summary) = entry
            var station = Channel(
                id: "sample/" + name, name: name, group: category, guideID: name,
                url: URL(fileURLWithPath: "/dev/null"))
            var start = first.addingTimeInterval(index.isMultiple(of: 2) ? -1800 : 0)
            var slot = 0
            while start < first.addingTimeInterval(24 * 3600) {
                let end = start.addingTimeInterval((slot + index).isMultiple(of: 2) ? 5400 : 1800)
                station.programmes.append(
                    Programme(
                        title: titles[slot % titles.count], start: start, end: end,
                        summary: summary, category: category))
                start = end
                slot += 1
            }
            return station
        }
    }
}

#if DEBUG && (os(macOS) || targetEnvironment(simulator))
    extension GuidePreview {
        /// No provider, network requests or credentials. Only the first
        /// group has a schedule so the empty-guide path stays testable.
        public static func largeLineup(_ account: Account, changeAt boundary: Date? = nil) -> Shelf {
            var examples = channels(at: .now)
            if let boundary {
                let delta = boundary.timeIntervalSince(examples[1].programmes[0].end)
                examples[1].programmes = examples[1].programmes.map {
                    Programme(title: $0.title, start: $0.start.addingTimeInterval(delta),
                              end: $0.end.addingTimeInterval(delta), summary: $0.summary, category: $0.category)
                }
                examples[2].programmes = []
            }
            let groups = ["League HD/4K", "News", "Travel", "Sport", "Music", "Local", "Culture", "Films", "Nature ᵁᴴᴰ", "Events"]
            let counts = [40, 30, 40, 45, 50, 55, 60, 65, 15, 600]
            let url = URL(fileURLWithPath: "/dev/null")
            var shelf = Shelf()
            for n in 0..<60 {
                let area = n < 3 ? ["DE", "AT", "4K"][n] : "Zone \(n)"
                for (i, topic) in groups.enumerated() {
                    let group = area + "| " + topic
                    for row in 0...counts[i] {
                        let name = row == 0 ? "### \(topic) ###" : "\(i == 0 ? "Field" : "Stage") \(row) \(row.isMultiple(of: 3) ? "4K" : "HD")"
                        var channel = Channel(id: account.mediaID("\(n)-\(i)-\(row)"),
                            name: name, group: group, guideID: "", url: url)
                        if i == 0, n == 0, row > 0 { channel.programmes = examples[row % examples.count].programmes }
                        shelf.channels.append(channel)
                    }
                }
            }
            return shelf
        }
    }
#endif
