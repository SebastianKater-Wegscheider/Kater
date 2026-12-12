import Foundation

/// Slice a single-program transport stream at video random access points.
/// Keep the original timestamps, audio, captions and compressed video packets.
struct TransportStream {
    struct Segment {
        let sequence: Int
        let duration: Double
        let bytes: Data
        let discontinuity: Bool
    }

    private var input = Data()
    private var pat = Data(), pmt = Data(), pending = Data()
    private var mapPID: Int?
    private var start: Int?
    private var discontinuity = false
    private var discardedDiscontinuities = 0
    private(set) var segments: [Segment] = []
    // Keep a two-second startup cushion for short GOPs. Longer GOPs already
    // provide enough media in one complete, independently decodable segment.
    var readyToStart: Bool {
        guard let first = segments.first else { return false }
        return segments.count > 1 || first.duration >= 2
    }

    private var sequence = 0
    private var target = 2
    private var skipped = 0
    private var buffered = 0

    mutating func append(_ data: Data) throws {
        input.append(data)
        while input.count >= 188 {
            if input[input.startIndex] != 0x47 || (input.count >= 376 && input[input.startIndex + 188] != 0x47) {
                input.removeFirst()
                skipped += 1
                guard skipped < 1024 else { throw PlaybackIssue.unsupported }
                continue
            }
            skipped = 0
            let packet = [UInt8](input.prefix(188))
            input.removeFirst(188)
            try parse(packet)
        }
    }

    private mutating func parse(_ p: [UInt8]) throws {
        let pid = Int(p[1] & 31) << 8 | Int(p[2])
        let first = p[1] & 0x40 != 0
        let adaptation = p[3] & 0x20 != 0
        let offset = adaptation ? 5 + Int(p[4]) : 4
        if first, p[3] & 0x10 != 0, offset < 188 {
            if pid == 0 {
                let table = offset + 1 + Int(p[offset])
                if table + 12 <= 188, p[table] == 0 {
                    let end = min(188, table + 3 + (Int(p[table + 1] & 15) << 8 | Int(p[table + 2])) - 4)
                    var i = table + 8
                    while i + 4 <= end {
                        if p[i] != 0 || p[i + 1] != 0 {
                            mapPID = Int(p[i + 2] & 31) << 8 | Int(p[i + 3])
                            pat = Data(p)
                            break
                        }
                        i += 4
                    }
                }
            } else if pid == mapPID {
                pmt = Data(p)
            } else if offset + 14 <= 188, p[offset] == 0, p[offset + 1] == 0, p[offset + 2] == 1,
                p[offset + 3] & 0xF0 == 0xE0, p[offset + 7] & 0x80 != 0
            {
                let i = offset + 9
                var pts = Int((p[i] >> 1) & 7) << 30
                pts |= Int(p[i + 1]) << 22
                pts |= Int(p[i + 2] >> 1) << 15
                pts |= Int(p[i + 3]) << 7
                pts |= Int(p[i + 4] >> 1)
                if adaptation, p[4] > 0, p[5] & 0x40 != 0, !pat.isEmpty, !pmt.isEmpty {
                    cut(at: pts)
                }
            }
        }
        buffered += 188
        guard buffered < 32 * 1024 * 1024 else { throw PlaybackIssue.unsupported }
        if start != nil { pending.append(contentsOf: p) }
    }

    private mutating func cut(at pts: Int) {
        if let start {
            let duration = Double((pts - start) & 0x1_FFFF_FFFF) / 90_000
            if duration < 0.85 { return }
            if duration <= 12 {
                target = max(target, Int(duration.rounded()))
                segments.append(
                    Segment(
                        sequence: sequence, duration: duration, bytes: pending,
                        discontinuity: discontinuity))
                sequence += 1
                discontinuity = false
                while segments.count > 8
                    || (segments.count > 3 && segments.reduce(0, { $0 + $1.bytes.count }) > 48 * 1024 * 1024)
                {
                    if segments.removeFirst().discontinuity { discardedDiscontinuities += 1 }
                }
            } else {
                discontinuity = true
            }
        }
        start = pts
        buffered = 0
        pending = pat + pmt
    }

    var manifest: Data {
        var lines = [
            "#EXTM3U", "#EXT-X-VERSION:3", "#EXT-X-TARGETDURATION:\(target)",
            "#EXT-X-MEDIA-SEQUENCE:\(segments.first?.sequence ?? 0)",
            "#EXT-X-DISCONTINUITY-SEQUENCE:\(discardedDiscontinuities)",
        ]
        for segment in segments {
            if segment.discontinuity { lines.append("#EXT-X-DISCONTINUITY") }
            lines += ["#EXTINF:\(segment.duration),", "\(segment.sequence).ts"]
        }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }
}
