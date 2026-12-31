// SPDX-License-Identifier: MPL-2.0
#if !KATER_IOS15 && (KATER_TEST || DEBUG)
import Foundation

/// A display-only result. Keep it out of queue snapshots, search and artwork
/// caches. There is deliberately no title search or alternate lyrics host.
public struct MusicLyrics: Sendable {
    /// Issued after local confirmation of authorship, direct hosting and
    /// display/sync permission. It cannot be reused on a duplicate occurrence,
    /// another edition or after replacing a login.
    public struct Approval: Sendable, Identifiable {
        public let id = UUID()
        let entry: MusicQueue.Entry
        let readerID: UUID

        public init(confirmingOwnTextFor entry: MusicQueue.Entry, on client: OpenSubsonic) {
            self.entry = entry
            readerID = client.readerID
        }

        public func matches(_ current: MusicQueue.Entry?, on client: OpenSubsonic?) -> Bool {
            guard let current, let client else { return false }
            return readerID == client.readerID && client.scope == current.track.id.scope
                && current.id == entry.id && current.track.id == entry.track.id
                && current.track.album == entry.track.album && current.track.musicBrainzID == entry.track.musicBrainzID
        }
    }

    public struct Line: Identifiable, Sendable {
        public let id: Int
        public let text: String
        public let seconds: Double?

        public func seekTime(duration: Double) -> Double? {
            guard let seconds, duration.isFinite, seconds < duration else { return nil }
            return seconds
        }
    }

    public let lines: [Line]
    private let timed: [Line]
    public var synchronized: Bool { !timed.isEmpty }

    /// The clock can move in either direction when the listener scrubs.
    public func current(at seconds: Double) -> Int? {
        guard seconds.isFinite, seconds >= 0 else { return nil }
        var lower = 0, upper = timed.count
        while lower < upper {
            let middle = (lower + upper) / 2
            if let start = timed[middle].seconds, start <= seconds { lower = middle + 1 }
            else { upper = middle }
        }
        return lower > 0 ? timed[lower - 1].id : nil
    }

    struct Payload: Decodable {
        let structuredLyrics: [TextTrack]?

        func preferred(duration: Int?) -> MusicLyrics? {
            var plain: MusicLyrics?
            for source in structuredLyrics ?? [] {
                guard let lyrics = MusicLyrics(source, duration: duration) else { continue }
                if lyrics.synchronized { return lyrics }
                if plain == nil { plain = lyrics }
            }
            return plain
        }
    }

    struct TextTrack: Decodable {
        struct Row: Decodable {
            let start: Int64?
            let value: String
            enum Keys: CodingKey { case start, value }
            init(from decoder: Decoder) throws {
                let row = try decoder.container(keyedBy: Keys.self)
                start = try? row.decode(Int64.self, forKey: .start)
                value = (try? row.decode(String.self, forKey: .value)) ?? ""
            }
        }

        let synced: Bool?
        let offset: Int64?
        let line: [Row]?
    }

    private init?(_ source: TextTrack, duration: Int?) {
        guard let rows = source.line, rows.count <= 10_000 else { return nil }
        var visible: [Line] = []
        var previous = 0.0
        for row in rows {
            let text = row.value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            // In OpenSubsonic a positive offset advances the displayed line.
            // Malformed timing leaves text readable without a seek target.
            var time: Double?
            if source.synced == true, let start = row.start, start >= 0 {
                let (adjusted, overflow) = start.subtractingReportingOverflow(source.offset ?? 0)
                let seconds = Double(max(0, adjusted)) / 1_000
                if !overflow, seconds >= previous, seconds < Double(duration ?? 86_400) {
                    time = seconds
                    previous = seconds
                }
            }
            visible.append(Line(id: visible.count, text: text, seconds: time))
        }
        guard !visible.isEmpty else { return nil }
        lines = visible
        timed = visible.filter { $0.seconds != nil }
    }
}
#endif
