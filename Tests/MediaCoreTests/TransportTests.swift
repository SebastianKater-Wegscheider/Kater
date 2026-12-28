import Foundation
import Testing

@testable import MediaCore

/// Minimal transport headers exercise the segmenter without player or server dependencies.
private func packet(pid: Int, bytes: [UInt8], randomAccess: Bool = false) -> Data {
    var payload: [UInt8] = [0x47, 0x40 | UInt8(pid >> 8), UInt8(pid & 255), randomAccess ? 0x30 : 0x10]
    if randomAccess { payload += [1, 0x40] }
    payload += bytes
    return Data(payload + Array(repeating: 0xff, count: 188 - payload.count))
}

private func keyframe(_ pts: Int) -> Data {
    let time: [UInt8] = [
        0x21 | UInt8((pts >> 29) & 14), UInt8((pts >> 22) & 255), 1 | UInt8((pts >> 14) & 254),
        UInt8((pts >> 7) & 255), 1 | UInt8((pts << 1) & 254),
    ]
    return packet(pid: 256, bytes: [0, 0, 1, 0xe0, 0, 0, 0x80, 0x80, 5] + time, randomAccess: true)
}

private let tables =
    packet(pid: 0, bytes: [0, 0, 0xb0, 13, 0, 1, 0xc1, 0, 0, 0, 1, 0xf0, 0])
    + packet(pid: 4096, bytes: [0, 2, 0xb0, 13])

@Test(arguments: [1, 2, 4]) func startupWithDifferentKeyframeSpacing(_ seconds: Int) throws {
    var stream = TransportStream()
    try stream.append(tables + keyframe(0))
    #expect(!stream.readyToStart)
    try stream.append(keyframe(seconds * 90000))
    #expect(stream.segments.count == 1)
    #expect(stream.readyToStart == (seconds >= 2))
    #expect(!stream.canStartFromBuffer)
    try stream.append(keyframe(seconds * 180000))
    #expect(stream.readyToStart)
    #expect(stream.canStartFromBuffer)
    #expect(stream.segments.allSatisfy { $0.duration == Double(seconds) })
}

@Test func wrappingVideoTimestamp() throws {
    var stream = TransportStream()
    try stream.append(tables + keyframe((1 << 33) - 90000) + keyframe(90000))
    #expect(stream.segments.first?.duration == 2)
    #expect(stream.segments.first?.discontinuity == false)
}

@Test func resetVideoTimestamp() throws {
    var stream = TransportStream()
    try stream.append(tables + keyframe(0) + keyframe(180000) + keyframe(0) + keyframe(180000))
    #expect(stream.segments.count == 2)
    #expect(stream.segments.last?.discontinuity == true)
    #expect(String(decoding: stream.manifest, as: UTF8.self).contains("#EXT-X-DISCONTINUITY\n"))
}

private func program(_ codec: UInt8 = 0x1b) -> Data {
    tables.prefix(188)
        + packet(
            pid: 4096,
            bytes: [0, 2, 0xb0, 18, 0, 1, 0xc1, 0, 0, 0xe1, 0, 0xf0, 0, codec, 0xe1, 0, 0xf0, 0])
}

private func unmarked(_ seconds: Int, type: UInt8 = 0x65, pid: Int = 256) -> Data {
    let header = Array(keyframe(seconds * 90000)[6..<20])
    return packet(pid: pid, bytes: header + [0, 0, 0, 1, 9, 0xf0, 0, 0, 1, type, 0x80])
}

@Test func liveStartUsesOnlyTheFirstVideoPicture() {
    let audio = packet(pid: 257, bytes: [0, 0, 1, 0xc0, 0x65], randomAccess: true)
    for first in [keyframe(0), unmarked(0)] {
        var opening = TransportStart()
        opening.append(program() + audio + first.prefix(35))
        #expect(opening.independent == nil)
        opening.append(first.dropFirst(35))
        #expect(opening.independent == true)
        opening.append(unmarked(1, type: 0x41))
        #expect(opening.independent == true)
    }
    var joined = TransportStart()
    joined.append(program() + audio + unmarked(0, type: 0x41) + keyframe(1))
    #expect(joined.independent == false)
}

@Test func liveStartBoundsUnknownInput() {
    var opening = TransportStart()
    let padding = packet(pid: 8191, bytes: [])
    for _ in 0..<16 { opening.append(padding) }
    #expect(opening.independent == false)
    opening.append(program() + keyframe(0))
    #expect(opening.independent == false)

    var invalid = TransportStart()
    invalid.append(Data(repeating: 0, count: 4096))
    #expect(invalid.independent == false)
}

@Test func unmarkedH264WithInterleavedAudio() throws {
    let audio = packet(pid: 257, bytes: [0, 0, 1, 0xc0, 0x65])
    var stream = TransportStream()
    try stream.append(program() + unmarked(0, type: 0x41))
    #expect(!stream.readyToStart)
    try stream.append(unmarked(1) + audio + unmarked(2, type: 0x41))
    #expect(stream.readyToStart)
    #expect(stream.streamsParts)
    #expect(stream.canStartFromBuffer)
    #expect(stream.segments.isEmpty)
    #expect(!stream.shouldWait(sequence: 0, part: 0))
    #expect(stream.shouldWait(sequence: 0, part: 1))
    #expect(!stream.shouldWait(sequence: 0, part: 40))
    let first = try #require(stream.part(sequence: 0, index: 0))
    #expect(first == program() + unmarked(1) + audio)
    try stream.append(unmarked(3, type: 0x41) + unmarked(4, type: 0x41) + unmarked(5))
    let segment = try #require(stream.segments.first)
    #expect(segment.duration == 4)
    #expect(segment.parts.count == 4)
    #expect(stream.part(sequence: 0, index: 0) == first)
    let pieces = try (0..<4).map { index in try #require(stream.part(sequence: 0, index: index)) }
    #expect(pieces.reduce(Data(), +) == segment.bytes)
    #expect(stream.shouldWait(sequence: 1, part: 0))
    #expect(stream.part(sequence: 0, index: 4) == nil)
    #expect(stream.part(sequence: 0, index: -1) == nil)
    let text = String(decoding: stream.manifest, as: UTF8.self)
    #expect(text.contains("CAN-BLOCK-RELOAD=YES"))
    #expect(text.contains("URI=\"1-0.ts\""))
    #expect(text.components(separatedBy: "INDEPENDENT=YES").count == 2)
}

@Test func splitIDRAndUnknownCodec() throws {
    var stream = TransportStream()
    let prefix = Array(keyframe(0)[6..<20])
    let sei = packet(pid: 256, bytes: prefix + [0, 0, 1, 6] + Array(repeating: 0x55, count: 164) + [0, 0])
    var end = packet(pid: 256, bytes: [1, 0x65, 0xaa])
    end[1] &= 0xbf
    let gap = packet(pid: 257, bytes: [0, 0, 1, 0x41])
    try stream.append(program() + sei + gap + end + unmarked(2))
    #expect(stream.segments.first?.bytes == program() + sei + gap + end)
    var unknown = TransportStream()
    try unknown.append(program(0x02) + unmarked(0) + unmarked(4))
    #expect(!unknown.readyToStart)
}

@Test func accessUnitBoundariesRespectCodecAndVideoPID() throws {
    func hevc(_ seconds: Int, type: UInt8, pid: Int = 256) -> Data {
        let header = Array(keyframe(seconds * 90000)[6..<20])
        return packet(pid: pid, bytes: header + [0, 0, 1, 0x46, 1, 0x50, 0, 0, 1, type, 1, 0x80])
    }
    var stream = TransportStream()
    try stream.append(program(0x24) + hevc(0, type: 0x26))
    try stream.append(hevc(1, type: 0x26, pid: 300) + hevc(2, type: 0x02))
    #expect(stream.segments.isEmpty)
    try stream.append(hevc(4, type: 0x28))
    #expect(stream.segments.first?.duration == 4)
    #expect(!stream.streamsParts)
}

@Test func classicHLSRemainsAvailableForShortIntervals() throws {
    var stream = TransportStream()
    try stream.append(program() + unmarked(0) + unmarked(1) + unmarked(2))
    #expect(stream.readyToStart)
    #expect(!stream.streamsParts)
    #expect(!String(decoding: stream.manifest, as: UTF8.self).contains("EXT-X-PART"))
}

@Test func publishedPartsSurviveClockReset() throws {
    var stream = TransportStream()
    try stream.append(program() + unmarked(10) + unmarked(11, type: 0x41) + unmarked(12, type: 0x41))
    let first = try #require(stream.part(sequence: 0, index: 0))
    let second = try #require(stream.part(sequence: 0, index: 1))
    try stream.append(unmarked(0) + unmarked(1, type: 0x41))
    #expect(stream.segments.first?.duration == 2)
    #expect(stream.segments.first?.bytes == first + second)
    #expect(stream.part(sequence: 0, index: 0) == first)
    #expect(stream.part(sequence: 0, index: 1) == second)
    #expect(stream.part(sequence: 1, index: 0) == program() + unmarked(0))
    let manifest = String(decoding: stream.manifest, as: UTF8.self)
    #expect(manifest.contains("0.ts\n#EXT-X-DISCONTINUITY\n#EXT-X-PART:"))
    try stream.append(unmarked(2))
    #expect(stream.segments.last?.discontinuity == true)
    for i in stride(from: 2, to: 42, by: 2) {
        try stream.append(unmarked(i + 1, type: 0x41) + unmarked(i + 2))
    }
    #expect(stream.segments.count == 8)
    #expect(stream.part(sequence: 0, index: 0) == nil)
    #expect(stream.part(sequence: 21, index: 1) != nil)
    let rolled = String(decoding: stream.manifest, as: UTF8.self)
    #expect(rolled.contains("#EXT-X-DISCONTINUITY-SEQUENCE:1\n"))
    #expect(rolled.contains("#EXT-X-MEDIA-SEQUENCE:14\n"))
    #expect(rolled.contains("#EXT-X-PROGRAM-DATE-TIME:"))
    #expect(!rolled.contains("#EXT-X-DISCONTINUITY\n"))
}

/// Every completed part and segment must preserve interleaved video and audio,
/// including their original PTS and DTS. Start in the middle of a packet.
@Test(
    .enabled(if: ProcessInfo.processInfo.environment["PLAYER_HD_FIXTURES"] == "1"),
    arguments: ["regular", "unmarked"])
func pacedTransportBytes(_ name: String) throws {
    let source = try Data(
        contentsOf: URL(fileURLWithPath: ".local/media/paced-\(name).ts"),
        options: .mappedIfSafe)
    var stream = TransportStream()
    var offset = 1_500_001
    while offset < source.count {
        let end = min(offset + 7951, source.count)
        try stream.append(source[offset..<end])
        offset = end
    }
    #expect(stream.streamsParts)
    try #require(stream.segments.count >= 4)
    var cursor = 1_500_001
    for segment in stream.segments {
        #expect(abs(segment.duration - 4.0) < 0.001)
        #expect(segment.parts.count == 4)
        #expect(segment.parts.allSatisfy { abs($0.duration - 1) < 0.001 })
        var assembled = Data()
        for index in segment.parts.indices {
            let bytes = try #require(stream.part(sequence: segment.sequence, index: index))
            assembled.append(bytes)
        }
        let matches = assembled == segment.bytes
        #expect(matches)
        // The relay injects the last PAT and PMT before each first video PES.
        let payload = assembled.dropFirst(2 * 188)
        let found = try #require(source.range(of: payload, in: cursor..<source.endIndex))
        if segment.sequence > 0 { #expect(found.lowerBound == cursor) }
        cursor = found.upperBound
    }
}

@Test func optInTimeShiftRetainsDecodableWindow() throws {
    for enabled in [false, true] {
        var stream = TransportStream(extendedWindow: enabled)
        try stream.append(tables)
        for t in 0...80 { try stream.append(keyframe(t * 90000)) }
        #expect(stream.segments.count == (enabled ? 60 : 8))
        #expect(stream.segments.first?.sequence == (enabled ? 20 : 72))
        #expect(stream.segments.allSatisfy { $0.bytes.starts(with: tables) })
        if enabled {
            #expect(String(decoding: stream.manifest, as: UTF8.self).contains("#EXT-X-PROGRAM-DATE-TIME:"))
        }
    }
}
