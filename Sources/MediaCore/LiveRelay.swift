import Foundation
import Network

/// Serves only an opaque, temporary loopback route. Never includes upstream secrets in HLS.
public actor LiveRelay {
    private let route = "/" + UUID().uuidString + "/"
    private let queue = DispatchQueue(label: "Player.LiveRelay")
    private var listener: NWListener?
    private var session: URLSession?
    private var reader: Task<Void, Never>?
    private var transport = TransportStream()
    private var failure: PlaybackIssue?
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    private var running = false
    public init() {}

    public func start(url: URL) async throws -> URL {
        guard !running, ["http", "https"].contains(url.scheme?.lowercased()) else {
            throw PlaybackIssue.invalidAddress
        }
        running = true
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 12
        let (chunks, continuation) = AsyncThrowingStream<Data, Error>.makeStream(bufferingPolicy: .bufferingOldest(128))
        let session = URLSession(configuration: config, delegate: StreamDelegate(continuation), delegateQueue: nil)
        self.session = session
        reader = Task {
            do {
                for try await data in chunks {
                    try Task.checkCancellation()
                    try transport.append(data)
                }
                failure = .offline
            } catch {
                failure = error as? PlaybackIssue ?? .offline
            }
            session.invalidateAndCancel()
        }
        session.dataTask(with: url).resume()
        do {
            let parameters = NWParameters.tcp
            parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
            let listener = try NWListener(using: parameters)
            self.listener = listener
            listener.newConnectionHandler = { [weak self] connection in
                Task { await self?.receive(connection) }
            }
            let (events, sink) = AsyncStream<NWListener.State>.makeStream()
            listener.stateUpdateHandler = { state in sink.yield(state) }
            listener.start(queue: queue)
            for await event in events {
                switch event {
                case .ready: sink.finish()
                case .failed, .cancelled: throw PlaybackIssue.offline
                default: continue
                }
            }
            guard let port = listener.port?.rawValue,
                let local = URL(string: "http://127.0.0.1:\(port)\(route)channel.m3u8")
            else {
                throw PlaybackIssue.offline
            }
            let clock = ContinuousClock.now
            while !transport.readyToStart {
                try Task.checkCancellation()
                if let failure { throw failure }
                guard running, clock.duration(to: .now) < .seconds(15) else { throw PlaybackIssue.unsupported }
                try await Task.sleep(for: .milliseconds(20))
            }
            return local
        } catch {
            await stop()
            throw error
        }
    }

    /// Call once after the local player item is ready. With only one segment
    /// available, leave enough time for AVPlayer's next manifest refresh to
    /// arrive before it runs out of buffered frames.
    public func prepareForPlayback() async throws {
        if transport.segments.count == 1 {
            try await Task.sleep(for: .milliseconds(600))
        }
        try Task.checkCancellation()
        if let failure { throw failure }
        guard running else { throw CancellationError() }
    }

    public func stop() async {
        guard running else { return }
        running = false
        listener?.cancel()
        listener = nil
        for connection in connections.values { connection.cancel() }
        connections.removeAll()
        session?.invalidateAndCancel()
        session = nil
        reader?.cancel()
        await reader?.value
        reader = nil
        transport = TransportStream()
    }

    public var issue: PlaybackIssue? { failure }

    private func receive(_ connection: NWConnection) {
        guard running, connections.count < 16 else {
            connection.cancel()
            return
        }
        connections[ObjectIdentifier(connection)] = connection
        connection.start(queue: queue)
        readRequest(connection, header: Data())
        queue.asyncAfter(deadline: .now() + 10) { [weak self] in
            Task { await self?.close(connection) }
        }
    }

    private func close(_ connection: NWConnection) {
        connections.removeValue(forKey: ObjectIdentifier(connection))
        connection.cancel()
    }

    private func readRequest(_ connection: NWConnection, header: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, _, _ in
            guard let data, !data.isEmpty, header.count + data.count <= 16_384 else {
                connection.cancel()
                return
            }
            let buffer = header + data
            Task {
                if buffer.range(of: Data("\r\n\r\n".utf8)) == nil {
                    await self?.readRequest(connection, header: buffer)
                } else {
                    await self?.respond(connection, request: String(decoding: buffer, as: UTF8.self))
                }
            }
        }
    }

    private func respond(_ connection: NWConnection, request: String) {
        let fields = request.split(separator: " ", maxSplits: 2)
        var body = Data()
        var type = "text/plain"
        var status = "404 Not Found"
        if fields.count == 3, fields[1].hasPrefix(route), ["GET", "HEAD"].contains(fields[0]) {
            let path = fields[1].dropFirst(route.count)
            if path == "channel.m3u8", failure == nil {
                type = "application/vnd.apple.mpegurl"
                status = "200 OK"
                body = transport.manifest
            } else if let segment = transport.segments.first(where: { path == "\($0.sequence).ts" }) {
                type = "video/mp2t"
                status = "200 OK"
                body = segment.bytes
            }
        }
        var packet = Data(
            "HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
                .utf8)
        if fields.first != "HEAD" { packet.append(body) }
        connection.send(
            content: packet,
            completion: .contentProcessed { [weak self] _ in
                Task { await self?.close(connection) }
            })
    }
}

private final class StreamDelegate: NSObject, URLSessionDataDelegate {
    let sink: AsyncThrowingStream<Data, Error>.Continuation
    init(_ sink: AsyncThrowingStream<Data, Error>.Continuation) { self.sink = sink }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        do {
            try PlaybackIssue.check(response)
            completionHandler(.allow)
        } catch {
            sink.finish(throwing: error)
            completionHandler(.cancel)
        }
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        if case .dropped = sink.yield(data) {
            sink.finish(throwing: PlaybackIssue.offline)
            dataTask.cancel()
        }
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        sink.finish(throwing: error)
    }
}
