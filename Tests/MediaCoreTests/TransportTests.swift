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
    try stream.append(keyframe(seconds * 180000))
    #expect(stream.readyToStart)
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
