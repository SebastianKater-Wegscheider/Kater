import Foundation

@testable import MediaCore

/// Read incrementally and emit only the new complete HLS parts. This exercises
/// the actual segmenter over many rotations without keeping the stream in RAM.
@main
struct CheckSync {
    static func main() throws {
        guard CommandLine.arguments.count == 3 else { throw PlaybackIssue.invalidAddress }
        let source = try FileHandle(forReadingFrom: URL(fileURLWithPath: CommandLine.arguments[1]))
        let destination = URL(fileURLWithPath: CommandLine.arguments[2])
        try Data().write(to: destination, options: .withoutOverwriting)
        let output = try FileHandle(forWritingTo: destination)
        defer {
            try? source.close()
            try? output.close()
        }
        var stream = TransportStream()
        var sequence = 0
        var index = 0
        var total = 0
        while let chunk = try source.read(upToCount: 8191), !chunk.isEmpty {
            try stream.append(chunk)
            while true {
                if let data = stream.part(sequence: sequence, index: index) {
                    try output.write(contentsOf: data)
                    index += 1
                    total += 1
                } else if let segment = stream.segments.first(where: { $0.sequence == sequence }) {
                    guard segment.parts.count == index, index == 4, !segment.discontinuity else {
                        throw PlaybackIssue.invalidData
                    }
                    sequence += 1
                    index = 0
                } else {
                    break
                }
            }
        }
        guard stream.streamsParts, stream.segments.count <= 8, sequence >= 449, total >= 1796 else {
            throw PlaybackIssue.invalidData
        }
        print("Read", total, "parts and", sequence, "completed segments. Retained window", stream.segments.count)
    }
}
