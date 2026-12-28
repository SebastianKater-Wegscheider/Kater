import Foundation

/// Inspect a short prefix without consuming any bytes intended for playback.
/// A join between pictures or an unknown start needs the normal live decoder grace.
public struct TransportStart: Sendable {
    private var stream = TransportStream()
    private var remaining = 188 * 16
    public private(set) var independent: Bool?

    public init() {}

    public mutating func append(_ data: Data) {
        guard independent == nil, !data.isEmpty else { return }
        let prefix = data.prefix(remaining)
        remaining -= prefix.count
        do {
            try stream.append(prefix)
            independent = stream.firstAccess
            if remaining == 0 && independent == nil { independent = false }
        } catch {
            independent = false
        }
    }
}

/// Slice a single-program transport stream at video random access points.
/// Keep the original timestamps, audio, captions and compressed video packets.
struct TransportStream {
    struct Part {
        let duration: Double
        let range: Range<Int>
    }

    struct Segment {
        let sequence: Int
        let duration: Double
        let bytes: Data
        let discontinuity: Bool
        let parts: [Part]
    }

    /// Some providers omit the TS random access indicator. Look only in the
    /// selected video payload and stop at its first slice. Start codes can span
    /// packet boundaries and large SEI headers can precede an IDR.
    private struct AccessUnit {
        let pts: Int
        let dts: Int
        let codec: UInt8
        var packets = Data()
        var zeros = 0
        var awaitingType = false

        mutating func inspect(_ payload: ArraySlice<UInt8>) -> Bool? {
            for byte in payload {
                if awaitingType {
                    awaitingType = false
                    if codec == 0x1b {
                        let type = byte & 31
                        if (1...5).contains(type) { return type == 5 }
                    } else {
                        let type = (byte >> 1) & 63
                        if type < 32 { return type == 19 || type == 20 }
                    }
                }
                if byte == 1 && zeros >= 2 { awaitingType = true }
                zeros = byte == 0 ? zeros + 1 : 0
            }
            return nil
        }
    }

    private let extendedWindow: Bool
    init(extendedWindow: Bool = false) { self.extendedWindow = extendedWindow }

    private var partial = [Part]()
    private var partStart: Int?
    private var allowParts = true
    private(set) var streamsParts = false
    private var origin: Date?
    private var videoPID: Int?
    private var videoCodec: UInt8?
    private var candidate: AccessUnit?
    private var input = Data()
    private var pat = Data(), pmt = Data(), pending = Data()
    private var mapPID: Int?
    fileprivate private(set) var firstAccess: Bool?
    private var start: Int?
    private var discontinuity = false
    private var discardedDiscontinuities = 0
    private(set) var segments: [Segment] = []
    // Choose a path once per tune. Keep short GOPs and unknown codecs on
    // classic HLS. For long GOPs, publish parts of the same TS segment.
    var readyToStart: Bool {
        if streamsParts { return !partial.isEmpty || !segments.isEmpty }
        guard let first = segments.first else { return false }
        return segments.count > 1 || first.duration >= 2
    }

    // Two short segments or a partial stream already support a playlist
    // refresh. Leave a lone classic segment on the conservative path.
    var canStartFromBuffer: Bool { streamsParts || segments.count >= 2 }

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
        let hasPayload = p[3] & 0x10 != 0 && offset < 188
        var payloadStart = offset
        if first, hasPayload {
            if pid == videoPID { finishCandidate(independent: false) }
            if pid == 0 {
                let table = offset + 1 + Int(p[offset])
                if table + 12 <= 188, p[table] == 0 {
                    let end = min(188, table + 3 + (Int(p[table + 1] & 15) << 8 | Int(p[table + 2])) - 4)
                    var i = table + 8
                    while i + 4 <= end {
                        if p[i] != 0 || p[i + 1] != 0 {
                            let newMap = Int(p[i + 2] & 31) << 8 | Int(p[i + 3])
                            if mapPID != newMap {
                                pmt.removeAll()
                                videoPID = nil
                                videoCodec = nil
                                mapPID = newMap
                            }
                            pat = Data(p)
                            break
                        }
                        i += 4
                    }
                }
            } else if pid == mapPID {
                pmt = Data(p)
                selectVideo(p, table: offset + 1 + Int(p[offset]))
            } else if videoPID == nil || pid == videoPID, offset + 14 <= 188, p[offset] == 0, p[offset + 1] == 0,
                p[offset + 2] == 1,
                p[offset + 3] & 0xF0 == 0xE0, p[offset + 7] & 0x80 != 0
            {
                let pts = Self.timestamp(p, at: offset + 9)
                let hasDTS = p[offset + 7] & 0x40 != 0 && p[offset + 8] >= 10 && offset + 19 <= 188
                let dts = hasDTS ? Self.timestamp(p, at: offset + 14) : pts
                if !pat.isEmpty, !pmt.isEmpty {
                    if adaptation, p[4] > 0, p[5] & 0x40 != 0 {
                        boundary(pts: pts, dts: dts, independent: true)
                    } else if let videoCodec, pid == videoPID {
                        candidate = AccessUnit(pts: pts, dts: dts, codec: videoCodec)
                        payloadStart = offset + 9 + Int(p[offset + 8])
                    }
                }
            }
        }
        buffered += 188
        guard buffered < 32 * 1024 * 1024 else { throw PlaybackIssue.unsupported }
        if candidate != nil {
            candidate?.packets.append(contentsOf: p)
            if pid == videoPID, hasPayload, payloadStart < 188,
                let independent = candidate?.inspect(p[payloadStart...])
            {
                finishCandidate(independent: independent)
            } else if (candidate?.packets.count ?? 0) > 256 * 1024 {
                finishCandidate(independent: false)
            }
        } else if start != nil {
            pending.append(contentsOf: p)
        }
    }

    private mutating func selectVideo(_ p: [UInt8], table: Int) {
        guard table + 12 <= 188, p[table] == 2 else { return }
        let length = Int(p[table + 1] & 15) << 8 | Int(p[table + 2])
        let end = min(188, table + 3 + length - 4)
        var i = table + 12 + (Int(p[table + 10] & 15) << 8 | Int(p[table + 11]))
        while i + 5 <= end {
            if p[i] == 0x1b || p[i] == 0x24 {
                videoPID = Int(p[i + 1] & 31) << 8 | Int(p[i + 2])
                videoCodec = p[i]
                return
            }
            i += 5 + (Int(p[i + 3] & 15) << 8 | Int(p[i + 4]))
        }
    }

    private mutating func finishCandidate(independent: Bool) {
        guard let candidate else { return }
        self.candidate = nil
        boundary(pts: candidate.pts, dts: candidate.dts, independent: independent)
        if start != nil { pending.append(candidate.packets) }
    }

    private static func timestamp(_ p: [UInt8], at i: Int) -> Int {
        var ticks = Int((p[i] >> 1) & 7) << 30
        ticks |= Int(p[i + 1]) << 22
        ticks |= Int(p[i + 2] >> 1) << 15
        ticks |= Int(p[i + 3]) << 7
        return ticks | Int(p[i + 4] >> 1)
    }

    private mutating func boundary(pts: Int, dts: Int, independent: Bool) {
        if firstAccess == nil { firstAccess = independent }
        if independent {
            cut(at: pts, dts: dts)
        } else if let partStart, allowParts, videoCodec == 0x1b {
            // Use decode order so B-frame reordering doesn't shift part boundaries.
            let elapsed = Double((dts - partStart) & 0x1_FFFF_FFFF) / 90_000
            if elapsed >= 1 && elapsed <= 1.1 {
                streamsParts = true
                publishPart(duration: elapsed)
                self.partStart = dts
            }
        }
    }

    private mutating func publishPart(duration: Double) {
        let offset = partial.last?.range.upperBound ?? 0
        guard duration > 0, pending.count > offset else { return }
        partial.append(Part(duration: duration, range: offset..<pending.count))
    }

    private mutating func cut(at pts: Int, dts: Int) {
        if let start {
            let duration = Double((pts - start) & 0x1_FFFF_FFFF) / 90_000
            if duration < 0.85 { return }
            if duration <= 12 {
                if streamsParts {
                    let remainder = duration - partial.reduce(0) { $0 + $1.duration }
                    publishPart(duration: remainder)
                } else {
                    allowParts = false
                }
                complete(duration: duration)
            } else {
                // A reset must not give an already published URI to new bytes.
                // Keep the exact prefix fetched by clients, omit its unfinished tail.
                if let end = partial.last?.range.upperBound {
                    pending.removeSubrange(end...)
                    complete(duration: partial.reduce(0) { $0 + $1.duration })
                }
                discontinuity = true
            }
        }
        if origin == nil { origin = Date() }
        partial.removeAll(keepingCapacity: true)
        partStart = dts
        start = pts
        buffered = 0
        pending = pat + pmt
    }

    private mutating func complete(duration: Double) {
        target = max(target, Int(duration.rounded()))
        segments.append(
            Segment(
                sequence: sequence, duration: duration, bytes: pending,
                discontinuity: discontinuity, parts: partial))
        sequence += 1
        discontinuity = false
        // Preserve the first decodable frame of each remaining segment. Keep
        // the live cushion even when a provider sends unusually large GOPs.
        let byteLimit = MediaBudget.current.relayBytes(extended: extendedWindow)
        var bytes = segments.reduce(0) { $0 + $1.bytes.count }
        var span = segments.reduce(0.0) { $0 + $1.duration }
        while segments.count > 3 && (bytes > byteLimit || segments.count > (extendedWindow ? 120 : 8)
            || (extendedWindow && span - segments[0].duration >= 60)) {
            bytes -= segments[0].bytes.count
            span -= segments[0].duration
            let dropped = segments.removeFirst()
            origin = origin?.addingTimeInterval(dropped.duration)
            if dropped.discontinuity { discardedDiscontinuities += 1 }
        }
    }

    /// A blocking reload at a segment boundary may ask for the next sequence
    /// without a part index. Release it as soon as the first part exists.
    func shouldWait(sequence msn: Int, part: Int) -> Bool {
        guard streamsParts, msn >= 0, part >= 0 else { return false }
        if msn == sequence { return partial.count <= part && part <= partial.count + 2 }
        if msn == sequence + 1 { return part <= 2 }
        return false
    }

    func part(sequence msn: Int, index: Int) -> Data? {
        if msn == sequence, partial.indices.contains(index) {
            return pending.subdata(in: partial[index].range)
        }
        guard let segment = segments.first(where: { $0.sequence == msn }), segment.parts.indices.contains(index)
        else { return nil }
        return segment.bytes.subdata(in: segment.parts[index].range)
    }

    var manifest: Data {
        var lines = [
            "#EXTM3U", "#EXT-X-VERSION:\(streamsParts ? 9 : 3)",
            "#EXT-X-TARGETDURATION:\(streamsParts ? max(6, target) : target)",
            "#EXT-X-MEDIA-SEQUENCE:\(segments.first?.sequence ?? sequence)",
            "#EXT-X-DISCONTINUITY-SEQUENCE:\(discardedDiscontinuities)",
        ]
        if streamsParts {
            lines += [
                "#EXT-X-SERVER-CONTROL:CAN-BLOCK-RELOAD=YES,PART-HOLD-BACK=3.3",
                "#EXT-X-PART-INF:PART-TARGET=1.1",
            ]
        }
        if streamsParts || extendedWindow, let origin {
            lines.append(
                "#EXT-X-PROGRAM-DATE-TIME:"
                    + origin.ISO8601Format(Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
        }
        func list(_ parts: [Part], sequence: Int) {
            for (index, part) in parts.enumerated() {
                let independent = index == 0 ? ",INDEPENDENT=YES" : ""
                lines.append("#EXT-X-PART:DURATION=\(part.duration),URI=\"\(sequence)-\(index).ts\"\(independent)")
            }
        }
        for segment in segments {
            if segment.discontinuity { lines.append("#EXT-X-DISCONTINUITY") }
            if streamsParts { list(segment.parts, sequence: segment.sequence) }
            lines += ["#EXTINF:\(segment.duration),", "\(segment.sequence).ts"]
        }
        if streamsParts {
            if discontinuity { lines.append("#EXT-X-DISCONTINUITY") }
            list(partial, sequence: sequence)
            lines.append("#EXT-X-PRELOAD-HINT:TYPE=PART,URI=\"\(sequence)-\(partial.count).ts\"")
        }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }
}
