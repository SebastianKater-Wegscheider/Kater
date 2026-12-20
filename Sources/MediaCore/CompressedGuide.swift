import Foundation
import zlib

extension Guide {
    /// Some providers serve plain XML and others serve a .gz file without Content-Encoding.
    static func uncompressed(_ data: Data, limit: Int = 128 * 1024 * 1024) throws -> Data {
        guard data.starts(with: [0x1f, 0x8b]) else {
            guard data.count <= limit else { throw PlaybackIssue.invalidData }
            return data
        }
        guard data.count <= limit else { throw PlaybackIssue.invalidData }
        let stream = GzipGuideStream(source: InputStream(data: data), limit: limit)
        stream.open()
        defer { stream.close() }
        var result = Data()
        var buffer = [UInt8](repeating: 0, count: 65536)
        while !stream.verified {
            let count = stream.read(&buffer, maxLength: 65536)
            guard count >= 0 else { throw stream.streamError ?? PlaybackIssue.invalidData }
            result.append(contentsOf: buffer.prefix(count))
        }
        return result
    }
}

/// A synchronous, single-consumer stream for XMLParser. Feed zlib the original
/// gzip wrapper so it checks the CRC and length. No expanded XML file is written.
final class GzipGuideStream: InputStream {
    private let source: InputStream
    private let input = UnsafeMutablePointer<UInt8>.allocate(capacity: 65536)
    private var state = z_stream()
    private var initialized = false
    private var remaining: Int
    private var status: Stream.Status = .notOpen
    private var failure: Error?
    private(set) var verified = false

    init(source: InputStream, limit: Int) {
        self.source = source
        remaining = limit
        super.init(data: Data())
    }

    deinit {
        close()
        input.deallocate()
    }

    override var streamStatus: Stream.Status { status }
    override var streamError: Error? { failure }
    override var hasBytesAvailable: Bool { status == .open }
    override func getBuffer(_ buffer: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>,
        length len: UnsafeMutablePointer<Int>) -> Bool { false }

    override func open() {
        guard status == .notOpen else { return }
        guard inflateInit2_(&state, 15 + 16, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK
        else { status = .error; failure = PlaybackIssue.invalidData; return }
        initialized = true
        source.open()
        status = .open
    }

    override func close() {
        if initialized { inflateEnd(&state); initialized = false }
        source.close()
        status = .closed
    }

    override func read(_ buffer: UnsafeMutablePointer<UInt8>, maxLength len: Int) -> Int {
        if verified || len == 0 { return 0 }
        guard status == .open, len > 0 else { return -1 }
        do {
            while true {
                try Task.checkCancellation()
                if state.avail_in == 0 {
                    let count = source.read(input, maxLength: 65536)
                    guard count > 0 else { throw PlaybackIssue.invalidData }
                    state.next_in = input
                    state.avail_in = UInt32(count)
                }
                let capacity = min(len, 65536)
                state.next_out = buffer
                state.avail_out = UInt32(capacity)
                let result = inflate(&state, Z_NO_FLUSH)
                let count = capacity - Int(state.avail_out)
                guard remaining >= count else { throw PlaybackIssue.invalidData }
                remaining -= count
                if result == Z_STREAM_END {
                    guard state.avail_in == 0, source.read(input, maxLength: 1) == 0 else {
                        throw PlaybackIssue.invalidData
                    }
                    verified = true
                    status = .atEnd
                    return count
                }
                guard result == Z_OK, count > 0 || state.avail_in == 0 else { throw PlaybackIssue.invalidData }
                if count > 0 { return count }
            }
        } catch {
            failure = error
            status = .error
            return -1
        }
    }
}
