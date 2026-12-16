import Foundation

public struct Caption: Sendable, Equatable {
    public let start: Double
    public let end: Double
    public let text: String
}

public struct Captions: Sendable {
    private let cues: [Caption]
    public init(vtt: String) {
        let normalized = vtt.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        cues = normalized.components(separatedBy: "\n\n").compactMap { block in
            let lines = block.components(separatedBy: "\n")
            guard let index = lines.firstIndex(where: { $0.contains("-->") }) else { return nil }
            let bounds = lines[index].components(separatedBy: "-->")
            guard bounds.count == 2, let start = Self.time(bounds[0]), let end = Self.time(bounds[1]),
                start < end
            else { return nil }
            let text = lines.dropFirst(index + 1).joined(separator: "\n")
                .replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
                .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
                .replacingOccurrences(of: "&nbsp;", with: " ").replacingOccurrences(of: "&amp;", with: "&")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return Caption(start: start, end: end, text: text)
        }.sorted { $0.start < $1.start }
    }

    private static func time(_ field: String) -> Double? {
        guard let value = field.split(whereSeparator: \.isWhitespace).first else { return nil }
        let parts = value.replacingOccurrences(of: ",", with: ".").components(separatedBy: ":")
        guard (2...3).contains(parts.count) else { return nil }
        var result = 0.0
        for part in parts {
            guard let number = Double(part), number >= 0, number.isFinite else { return nil }
            result = 60 * result + number
        }
        return result.isFinite && result < 1e10 ? result : nil
    }

    /// Estimate a constant timing offset from unique dialogue lines. Require
    /// agreement across the track so a repeated phrase or a different cut cannot
    /// silently change sync. A positive offset displays the selected track later.
    public func alignment(to reference: Captions) -> Int? {
        func anchors(_ track: Captions) -> [String: Double] {
            var times = [String: Double]()
            for cue in track.cues.prefix(25_000) {
                let key = cue.text.prefix(300).lowercased().filter { $0.isLetter || $0.isNumber }
                guard key.count >= 12 else { continue }
                times[key] = times[key] == nil ? cue.start : -1
            }
            return times.filter { $0.value >= 0 }
        }
        let source = anchors(self)
        let target = anchors(reference)
        var points = [(time: Double, shift: Double)]()
        for (text, start) in source {
            if let other = target[text] { points.append((start, other - start)) }
        }
        guard points.count >= 5, points.count * 3 >= min(source.count, target.count) else { return nil }
        let median = points.map(\.shift).sorted()[points.count / 2]
        let accepted = points.filter { abs($0.shift - median) <= 0.18 }.map(\.time)
        guard abs(median) <= 10, accepted.count * 5 >= points.count * 4,
            let first = accepted.min(), let last = accepted.max(), last - first >= 30 else { return nil }
        return Int((median * 1000).rounded())
    }

    public func endOfReplay(at seconds: Double) -> Double {
        let active = cues.last { $0.start < seconds && $0.end > seconds }
        return min(seconds + 5, active?.end ?? seconds)
    }

    public var preview: [Caption] { Array(cues.prefix(4)) }
    public var isEmpty: Bool { cues.isEmpty }
    public func text(at seconds: Double) -> String? {
        var low = 0
        var high = cues.count
        while low < high {
            let middle = (low + high) / 2
            if cues[middle].start <= seconds { low = middle + 1 } else { high = middle }
        }
        guard low > 0 else { return nil }
        let active = cues[max(0, low - 8)..<low].filter { $0.end > seconds }.map(\.text)
        return active.isEmpty ? nil : active.joined(separator: "\n")
    }
}
