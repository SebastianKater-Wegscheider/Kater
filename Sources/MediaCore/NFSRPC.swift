import Foundation
import Network

/// The NFS client accepts only bounded, big-endian XDR values. Offsets are
/// relative to startIndex because Data slices can retain a non-zero index.
struct NFSData {
    private(set) var bytes: Data
    private var offset = 0
    var remaining: Int { bytes.count - offset }

    init(_ bytes: Data = Data()) { self.bytes = bytes }

    mutating func put(_ number: UInt32) {
        withUnsafeBytes(of: number.bigEndian) { bytes.append(contentsOf: $0) }
    }

    mutating func put64(_ number: UInt64) {
        put(UInt32(number >> 32))
        put(UInt32(truncatingIfNeeded: number))
    }

    mutating func putBlob(_ value: Data) {
        put(UInt32(value.count))
        bytes.append(value)
        bytes.append(Data(repeating: 0, count: (4 - value.count % 4) % 4))
    }

    mutating func word() throws -> UInt32 {
        guard remaining >= 4 else { throw PlaybackIssue.invalidData }
        defer { offset += 4 }
        return UInt32(bigEndian: bytes.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self) })
    }

    mutating func wide() throws -> UInt64 {
        try UInt64(word()) << 32 | UInt64(word())
    }

    mutating func flag() throws -> Bool {
        switch try word() {
        case 0: return false
        case 1: return true
        default: throw PlaybackIssue.invalidData
        }
    }

    mutating func blob(limit: Int) throws -> Data {
        let size = try Int(word())
        let padded = (size + 3) & ~3
        guard size <= limit, padded <= remaining else { throw PlaybackIssue.invalidData }
        let start = bytes.startIndex + offset
        offset += padded
        return bytes.subdata(in: start..<(start + size))
    }
}

/// ONC RPC over TCP (RFC 5531). Each borrower has exclusive use of a
/// connection until the whole reply is consumed. No credentials are stored.
final class NFSRPC: Sendable {
    private let socket: NWConnection
    private static let queue = DispatchQueue(label: "cloud.kater.nfs")
    private static let recordLimit = 2 * 1024 * 1024

    init(host: String, port: UInt16) throws {
        guard port != 0, let endpoint = NWEndpoint.Port(rawValue: port) else { throw PlaybackIssue.invalidAddress }
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        socket = NWConnection(host: NWEndpoint.Host(host), port: endpoint, using: NWParameters(tls: nil, tcp: tcp))
        socket.start(queue: Self.queue)
    }

    deinit { socket.cancel() }

    func call(program: UInt32, version: UInt32 = 3, procedure: UInt32, unix: Bool, args: NFSData) async throws -> NFSData {
        try Task.checkCancellation()
        let xid = UInt32.random(in: .min ... .max)
        var header = NFSData()
        for value in [xid, 0, 2, program, version, procedure] { header.put(value) }
        if unix {
            var guest = NFSData()
            guest.put(xid)
            guest.putBlob(Data("kater".utf8))
            guest.put(65_534)
            guest.put(65_534)
            guest.put(0)
            header.put(1)
            header.putBlob(guest.bytes)
        } else {
            header.put(0)
            header.put(0)
        }
        header.put(0)
        header.put(0)
        var marker = NFSData()
        marker.put(0x8000_0000 | UInt32(header.bytes.count + args.bytes.count))
        let frame = marker.bytes + header.bytes + args.bytes
        return try await withTaskCancellationHandler {
            let timeout = Task { [socket] in
                try await Task.sleep(for: .seconds(12))
                socket.cancel()
            }
            defer { timeout.cancel() }
            do {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                    socket.send(content: frame, completion: .contentProcessed { error in
                        if error != nil { continuation.resume(throwing: PlaybackIssue.offline) }
                        else { continuation.resume() }
                    })
                }
                var data = Data()
                for _ in 0..<1024 {
                    var record = NFSData(try await receive(4))
                    let tag = try record.word()
                    let count = Int(tag & 0x7fff_ffff)
                    guard count <= Self.recordLimit - data.count else { throw PlaybackIssue.invalidData }
                    if count > 0 { data.append(try await receive(count)) }
                    if tag & 0x8000_0000 != 0 {
                        try Task.checkCancellation()
                        return try Self.reply(data, id: xid)
                    }
                }
                throw PlaybackIssue.invalidData
            } catch {
                socket.cancel()
                try Task.checkCancellation()
                throw error
            }
        } onCancel: { [socket] in socket.cancel() }
    }

    private func receive(_ length: Int) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            socket.receive(minimumIncompleteLength: length, maximumLength: length) { data, _, _, _ in
                if let data, data.count == length { continuation.resume(returning: data) }
                else { continuation.resume(throwing: PlaybackIssue.offline) }
            }
        }
    }

    static func reply(_ data: Data, id: UInt32) throws -> NFSData {
        var input = NFSData(data)
        guard try input.word() == id, try input.word() == 1 else { throw PlaybackIssue.invalidData }
        switch try input.word() {
        case 0: break
        case 1:
            if try input.word() == 1 { throw PlaybackIssue.rejected }
            throw PlaybackIssue.unsupported
        default: throw PlaybackIssue.invalidData
        }
        _ = try input.word()
        _ = try input.blob(limit: 400)
        switch try input.word() {
        case 0: return input
        case 1, 2, 3: throw PlaybackIssue.unsupported
        default: throw PlaybackIssue.invalidData
        }
    }
}
