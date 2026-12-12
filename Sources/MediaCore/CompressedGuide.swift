import Foundation
import zlib

extension Guide {
    /// Some providers serve plain XML and others serve a .gz file without Content-Encoding.
    static func uncompressed(_ data: Data, limit: Int = 128 * 1024 * 1024) throws -> Data {
        guard data.starts(with: [0x1f, 0x8b]) else {
            guard data.count <= limit else { throw PlaybackIssue.invalidData }
            return data
        }
        guard data.count <= limit, data.count <= Int(UInt32.max) else { throw PlaybackIssue.invalidData }
        var state = z_stream()
        guard inflateInit2_(&state, 15 + 16, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK
        else { throw PlaybackIssue.invalidData }
        defer { inflateEnd(&state) }
        return try data.withUnsafeBytes { source in
            var output = Data()
            state.next_in = UnsafeMutablePointer(mutating: source.bindMemory(to: UInt8.self).baseAddress)
            state.avail_in = UInt32(source.count)
            var buffer = [UInt8](repeating: 0, count: 65536)
            while true {
                try Task.checkCancellation()
                let result = buffer.withUnsafeMutableBufferPointer { block in
                    state.next_out = block.baseAddress
                    state.avail_out = UInt32(block.count)
                    return inflate(&state, Z_NO_FLUSH)
                }
                let length = buffer.count - Int(state.avail_out)
                guard length <= limit - output.count else { throw PlaybackIssue.invalidData }
                output.append(contentsOf: buffer.prefix(length))
                if result == Z_STREAM_END { return output }
                guard result == Z_OK, length > 0 else { throw PlaybackIssue.invalidData }
            }
        }
    }
}
