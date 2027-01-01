import Foundation
import Network
import UniformTypeIdentifiers

/// A temporary single-file endpoint for both players. The player never sees
/// an upstream server name, path or credentials. The caller owns the lease.
actor FileRelay {
    private let queue = DispatchQueue(label: "cloud.kater.FileRelay")
    private var listener: NWListener?
    private var modified: Date?
    private var music: MusicPipe?
    private(set) var failure: PlaybackIssue?
    private var active = [ObjectIdentifier: (NWConnection, Task<Void, Never>)]()

    func start(source: any FileSource, path: String, size: Int64?, filename: String? = nil, modified: Date? = nil) async throws -> URL {
        self.modified = modified
        failure = nil
        let ext = ((filename ?? path) as NSString).pathExtension.lowercased()
        guard listener == nil, (size ?? 0) > 0 || (size == nil && source is MusicPipe), (1...8).contains(ext.count),
            ext.utf8.allSatisfy({ (48...57).contains($0) || (97...122).contains($0) })
        else { throw PlaybackIssue.invalidData }
        music = source as? MusicPipe
        let route = "/" + UUID().uuidString + "/video." + ext
        let mime = UTType(filenameExtension: ext)?.preferredMIMEType ?? "application/octet-stream"
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        let server = try NWListener(using: parameters)
        listener = server
        let (events, sink) = AsyncStream<NWListener.State>.makeStream()
        server.stateUpdateHandler = { sink.yield($0) }
        server.newConnectionHandler = { [weak self] connection in
            Task {
                guard let self else { connection.cancel(); return }
                await self.accept(connection, route: route, mime: mime, source: source, path: path, size: size)
            }
        }
        server.start(queue: queue)
        defer { sink.finish() }
        for await event in events {
            switch event {
            case .ready:
                if let port = server.port?.rawValue,
                    let url = URL(string: "http://127.0.0.1:\(port)\(route)") { return url }
            case .failed, .cancelled: break
            default: continue
            }
            break
        }
        stop()
        try Task.checkCancellation()
        throw PlaybackIssue.offline
    }

    func stop() {
        music?.cancel()
        music = nil
        listener?.cancel()
        listener = nil
        for (connection, task) in active.values {
            task.cancel()
            connection.cancel()
        }
        active.removeAll()
    }

    private func accept(_ connection: NWConnection, route: String, mime: String, source: any FileSource,
                        path: String, size: Int64?) {
        guard active.count < 8, let port = listener?.port?.rawValue else { connection.cancel(); return }
        let key = ObjectIdentifier(connection)
        connection.start(queue: queue)
        let task = Task {
            defer { connection.cancel(); active[key] = nil }
            do {
                let header = try await Self.header(connection)
                let request = header.components(separatedBy: "\r\n")
                let command = (request.first ?? "").split(separator: " ")
                let host = "host: 127.0.0.1:\(port)"
                guard command.count == 3, command[1] == route, ["GET", "HEAD"].contains(String(command[0])),
                    request.contains(where: { $0.lowercased() == host }) else {
                    try await Self.send(connection, Data("HTTP/1.1 404 Not Found\r\nConnection: close\r\nContent-Length: 0\r\n\r\n".utf8))
                    return
                }
                let ranges = request.filter { $0.lowercased().hasPrefix("range:") }
                if let audio = source as? MusicPipe {
                    try await serveAudio(audio, to: connection, mime: mime, ranges: ranges, head: command[0] == "HEAD")
                    return
                }
                guard let size else { return }
                guard ranges.count <= 1, let range = Self.span(ranges.first, size: size) else {
                    let reply = "HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */\(size)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                    try await Self.send(connection, Data(reply.utf8))
                    return
                }
                let length = range.upperBound - range.lowerBound
                var answer = ranges.isEmpty ? "HTTP/1.1 200 OK\r\n" : "HTTP/1.1 206 Partial Content\r\n"
                answer += "Accept-Ranges: bytes\r\nContent-Type: \(mime)\r\nContent-Length: \(length)\r\n"
                if !ranges.isEmpty { answer += "Content-Range: bytes \(range.lowerBound)-\(range.upperBound - 1)/\(size)\r\n" }
                answer += "Cache-Control: no-store\r\nConnection: close\r\n\r\n"
                try await Self.send(connection, Data(answer.utf8))
                if command[0] == "HEAD" { return }
                var offset = range.lowerBound
                while offset < range.upperBound {
                    try Task.checkCancellation()
                    let count = Int(min(1024 * 1024, range.upperBound - offset))
                    let block: Data
                    do {
                        block = try await Self.readBlock(source, path: path, size: size, modified: modified, offset: offset, count: count)
                        try Task.checkCancellation()
                        failure = nil
                    } catch let error as PlaybackIssue {
                        if !Task.isCancelled { failure = error }
                        throw error
                    }
                    try await Self.send(connection, block)
                    offset += Int64(count)
                }
            } catch {
                // A failed read must terminate the response before the declared length.
                // The player can then retry the precise range or report a failure.
            }
        }
        active[key] = (connection, task)
    }

    /// Reuse a single in-flight transcode across AVFoundation's metadata probe
    /// and playback. Unframed upstream lengths stay unknown until a clean EOF.
    private func serveAudio(_ audio: MusicPipe, to connection: NWConnection, mime: String, ranges: [String], head: Bool) async throws {
        guard ranges.count <= 1 else { throw PlaybackIssue.invalidData }
        audio.activate()
        let length = audio.length
        let range: Range<Int64>
        var reply: String
        if let length {
            guard let span = Self.span(ranges.first, size: length) else {
                let error = "HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */\(length)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                try await Self.send(connection, Data(error.utf8))
                return
            }
            range = span
            reply = ranges.isEmpty ? "HTTP/1.1 200 OK\r\n" : "HTTP/1.1 206 Partial Content\r\n"
            if !ranges.isEmpty {
                reply += "Content-Range: bytes \(span.lowerBound)-\(span.upperBound - 1)/\(length)\r\n"
            }
            reply += "Accept-Ranges: bytes\r\nContent-Length: \(span.upperBound - span.lowerBound)\r\n"
        } else {
            range = 0..<Int64.max
            reply = "HTTP/1.1 200 OK\r\nAccept-Ranges: none\r\nTransfer-Encoding: chunked\r\n"
        }
        reply += "Content-Type: \(mime)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
        try await Self.send(connection, Data(reply.utf8))
        guard !head else { return }
        var offset = range.lowerBound
        while offset < range.upperBound {
            try Task.checkCancellation()
            let count = Int(min(64 * 1024, range.upperBound - offset))
            let block: Data
            do {
                block = try await audio.read("", from: offset, count: count)
            } catch let error as MusicLibraryError {
                switch error {
                case .reauthenticate: failure = .rejected
                case .missing: failure = .missing
                case .timeout, .offline: failure = .offline
                default: failure = .invalidData
                }
                throw error
            }
            if block.isEmpty {
                if length == nil { try await Self.send(connection, Data("0\r\n\r\n".utf8)) }
                break
            }
            if length == nil {
                let frame = Data((String(block.count, radix: 16) + "\r\n").utf8) + block + Data("\r\n".utf8)
                try await Self.send(connection, frame)
            } else {
                try await Self.send(connection, block)
            }
            offset += Int64(block.count)
        }
    }

    /// Retry the unacknowledged block only. Never concatenate a replacement
    /// file with bytes already delivered to a decoder.
    static func readBlock(_ source: any FileSource, path: String, size: Int64, modified: Date?,
                          offset: Int64, count: Int) async throws -> Data {
        for attempt in 0...2 {
            try Task.checkCancellation()
            do {
                if attempt > 0 {
                    try await Task.sleep(for: .milliseconds(attempt == 1 ? 300 : 900))
                    let fresh = try await source.info(path)
                    guard !fresh.directory, fresh.size == size, modified == nil || fresh.modified == modified
                    else { throw PlaybackIssue.invalidData }
                }
                let data = try await source.read(path, from: offset, count: count)
                guard data.count == count else { throw PlaybackIssue.invalidData }
                return data
            } catch PlaybackIssue.offline where attempt < 2 { continue }
            catch let error as URLError {
                try Task.checkCancellation()
                // URLSession can fail during the read or the identity check.
                // Only transient transport failures use the same retry budget.
                switch error.code {
                case .networkConnectionLost, .timedOut, .cannotConnectToHost, .notConnectedToInternet,
                     .cannotFindHost, .dnsLookupFailed:
                    continue
                default: throw error
                }
            }
        }
        throw PlaybackIssue.offline
    }

    static func span(_ header: String?, size: Int64) -> Range<Int64>? {
        guard size > 0 else { return nil }
        guard let header else { return 0..<size }
        let field = header.dropFirst(6).trimmingCharacters(in: .whitespaces).lowercased()
        guard field.hasPrefix("bytes=") else { return nil }
        let parts = field.dropFirst(6).split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 2, parts.allSatisfy({ $0.allSatisfy(\.isNumber) }) else { return nil }
        if parts[0].isEmpty {
            guard let suffix = Int64(parts[1]), suffix > 0 else { return nil }
            return max(0, size - suffix)..<size
        }
        guard let first = Int64(parts[0]), first >= 0, first < size else { return nil }
        if parts[1].isEmpty { return first..<size }
        guard let last = Int64(parts[1]), last >= first else { return nil }
        return first..<(min(last, size - 1) + 1)
    }

    private static func header(_ connection: NWConnection) async throws -> String {
        let timer = Task {
            try await Task.sleep(for: .seconds(8))
            connection.cancel()
        }
        defer { timer.cancel() }
        var bytes = Data()
        while bytes.count < 16_384 {
            let more: Data = try await withCheckedThrowingContinuation { continuation in
                connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { data, _, _, _ in
                    if let data, !data.isEmpty { continuation.resume(returning: data) }
                    else { continuation.resume(throwing: PlaybackIssue.offline) }
                }
            }
            bytes.append(more)
            if let end = bytes.range(of: Data("\r\n\r\n".utf8)) {
                return String(decoding: bytes[..<end.lowerBound], as: UTF8.self)
            }
        }
        throw PlaybackIssue.invalidData
    }

    private static func send(_ connection: NWConnection, _ data: Data) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            })
        }
    }
}
