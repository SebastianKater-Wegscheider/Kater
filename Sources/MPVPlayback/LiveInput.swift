import Darwin
import Foundation
import MediaCore
import Synchronization

/// Feed one HTTP response directly to mpv's fd demuxer. URLSession owns
/// authentication, redirects and cancellation. The player never sees the URL.
/// A socket pair provides bounded backpressure without a local HTTP server.
final class LiveInput: Sendable {
    private let reader: FileHandle
    private let sink: Sink
    private let session: URLSession
    private let task: URLSessionDataTask
    let source: URL

    var issue: PlaybackIssue? { sink.issue.withLock { $0 } }
    var finished: Bool { task.state == .completed }
    var independentStart: Bool? { sink.opening.withLock { $0.independent } ?? (finished ? false : nil) }

    init(url: URL) throws {
        let redirects = try LiveRedirects(url)
        var descriptors: [Int32] = [-1, -1]
        guard socketpair(AF_UNIX, SOCK_STREAM, 0, &descriptors) == 0 else { throw PlaybackIssue.offline }
        let input = FileHandle(fileDescriptor: descriptors[0], closeOnDealloc: true)
        let output = FileHandle(fileDescriptor: descriptors[1], closeOnDealloc: true)
        // Darwin's socket pair limits bursts to the sender's buffer. Allow
        // a full 64 KiB mpv read, keeping the default if the hint fails.
        var capacity: Int32 = 64 * 1024
        let size = socklen_t(MemoryLayout<Int32>.size)
        _ = setsockopt(output.fileDescriptor, SOL_SOCKET, SO_SNDBUF, &capacity, size)
        var yes: Int32 = 1
        guard setsockopt(output.fileDescriptor, SOL_SOCKET, SO_NOSIGPIPE, &yes, size) == 0,
            let source = URL(string: "fd://\(input.fileDescriptor)")
        else { throw PlaybackIssue.unsupported }
        reader = input
        self.source = source
        sink = Sink(output, redirects)
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        // Providers can send tens of seconds in one burst. Keep the network
        // idle limit separate from openLive's deadline and the playback clock.
        config.timeoutIntervalForRequest = 60
        session = URLSession(configuration: config, delegate: sink, delegateQueue: nil)
        task = session.dataTask(with: url)
    }

    func start() { task.resume() }

    // Wake both a blocked send and a decoder waiting for its first packet.
    func stop() {
        shutdown(reader.fileDescriptor, SHUT_RDWR)
        shutdown(sink.output.fileDescriptor, SHUT_RDWR)
        task.cancel()
        session.invalidateAndCancel()
    }

    func waitForClose() async {
        // An invalidated session can omit its task completion callback.
        // Cancellation is already requested and both socket ends are shut.
        // Bound the local drain. Xtream still requires a fresh slot check.
        let deadline = ContinuousClock.now + .milliseconds(500)
        while task.state != .completed && ContinuousClock.now < deadline {
            do { try await Task.sleep(for: .milliseconds(10)) } catch { return }
        }
    }

    deinit { stop() }

    /// The session's serial delegate queue preserves packet order off the UI thread.
    private final class Sink: NSObject, URLSessionDataDelegate {
        let issue = Mutex<PlaybackIssue?>(nil)
        let output: FileHandle
        let opening = Mutex(TransportStart())

        let redirects: LiveRedirects
        init(_ output: FileHandle, _ redirects: LiveRedirects) {
            self.output = output
            self.redirects = redirects
        }

        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            completionHandler(redirects.follow(request))
        }


        func urlSession(
            _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
            completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
        ) {
            do {
                try PlaybackIssue.check(response)
                completionHandler(.allow)
            } catch {
                issue.withLock { $0 = error as? PlaybackIssue ?? .offline }
                completionHandler(.cancel)
            }
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            opening.withLock { $0.append(data) }
            data.withUnsafeBytes { bytes in
                guard let base = bytes.baseAddress else { return }
                var offset = 0
                var suspended = false
                defer { if suspended { dataTask.resume() } }
                while offset < bytes.count {
                    // A long pause can fill the decoder cache and the socket.
                    // Stop URLSession queuing more chunks while send blocks.
                    let written = send(output.fileDescriptor, base + offset, bytes.count - offset,
                        suspended ? 0 : MSG_DONTWAIT)
                    if written < 0 && errno == EINTR { continue }
                    if written < 0 && errno == EAGAIN && !suspended {
                        // Bursty providers may fill the socket with several
                        // seconds of media. Avoid suspending HTTP for a short
                        // decoder stall while the player catches up.
                        var descriptor = pollfd(fd: output.fileDescriptor, events: Int16(POLLOUT), revents: 0)
                        if poll(&descriptor, 1, 750) != 0 { continue }
                        dataTask.suspend()
                        suspended = true
                        continue
                    }
                    guard written > 0 else {
                        dataTask.cancel()
                        return
                    }
                    offset += written
                }
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            if error != nil { issue.withLock { $0 = $0 ?? .offline } }
            shutdown(output.fileDescriptor, SHUT_WR)
        }
    }
}
