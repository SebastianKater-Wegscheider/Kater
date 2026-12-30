import Foundation

/// AVFoundation can hide unsupported audio entirely. Look for an actual sound
/// handler in the movie header, never for a byte pattern in compressed samples.
/// Skip sample tables and media payloads by size, even in multi-GB recordings.
struct MovieAudio {
    private let source: any FileSource
    private let size: Int64
    private var start: Int64 = 0
    private var bytes = Data()
    private var reads = 0
    private var boxes = 0

    static func isPresent(at url: URL) async throws -> Bool {
        try Task.checkCancellation()
        let source: any FileSource
        if url.isFileURL { source = try LocalFileSource(root: url) }
        else { source = try HTTPFileSource(url: url) }
        guard let size = try await source.info("").size, size > 0 else { return false }
        var movie = Self(source: source, size: size)
        return try await movie.scan(0..<size, path: ["moov", "trak", "mdia", "hdlr"])
    }

    private mutating func scan(_ range: Range<Int64>, path: ArraySlice<String>) async throws -> Bool {
        var offset = range.lowerBound
        while range.upperBound - offset >= 8 {
            try Task.checkCancellation()
            let remaining = range.upperBound - offset
            // A 16-byte extended header followed by 12 handler bytes suffices.
            let needed = min(28, remaining)
            guard boxes < 256 else { return false }
            boxes += 1
            if offset < start || offset - start + needed > bytes.count {
                guard reads < 8 else { return false }
                reads += 1
                start = offset
                bytes = try await source.read("", from: offset, count: Int(min(size - offset, 4096)))
                guard bytes.count >= needed else { return false }
            }
            let header = bytes.dropFirst(Int(offset - start)).prefix(28)
            var length = header.prefix(4).reduce(Int64.zero) { $0 << 8 | Int64($1) }
            let prefix = length == 1 ? 16 : 8
            if length == 1 {
                guard remaining >= 16 else { return false }
                length = header.dropFirst(8).prefix(8).reduce(Int64.zero) { $0 << 8 | Int64($1) }
            } else if length == 0 {
                length = remaining
            }
            guard length >= prefix, length <= remaining else { return false }
            if let type = path.first, header.dropFirst(4).prefix(4).elementsEqual(type.utf8) {
                if path.count == 1 {
                    // Skip version, flags and the predefined component type.
                    return length >= prefix + 12 && header.dropFirst(prefix + 8).prefix(4).elementsEqual("soun".utf8)
                }
                let body = (offset + Int64(prefix))..<(offset + length)
                if try await scan(body, path: path.dropFirst()) { return true }
            }
            offset += length
        }
        return false
    }
}
