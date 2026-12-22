import Foundation
#if !KATER_IOS15
import Synchronization
#endif

/// Only catalogue and image reads opt in. Playback, authentication and journal
/// writes must never wait behind an artwork request or be automatically replayed.
public enum CatalogueReads {
    @TaskLocal public static var accountID: UUID?
    @TaskLocal static var canRetry: (@MainActor @Sendable () -> Bool)?

    /// Limit recovery to the catalogue read itself. In particular Plex also
    /// uses GET for progress reports, which must never inherit this policy.
    nonisolated(nonsending) public static func refresh<Value>(
        _ account: Account, whileCurrent: @escaping @MainActor @Sendable () -> Bool,
        operation: nonisolated(nonsending) () async throws -> Value
    ) async rethrows -> Value {
        try await $accountID.withValue(account.id) {
            try await $canRetry.withValue(account.source.isMediaServer ? whileCurrent : nil, operation: operation)
        }
    }

    static func recoveringInterruption(
        _ request: URLRequest, image: Bool, operation: () async throws -> Data
    ) async throws -> Data {
        do {
            return try await operation()
        } catch let error as URLError {
            try Task.checkCancellation()
            guard let canRetry, request.httpMethod == "GET", !image, interrupted(error) else { throw error }
            guard await canRetry() else { throw CancellationError() }
            // Give the network path time to settle on wake. Only the failed
            // page is repeated, with a fresh buffer and throttle permit.
            try await Task.sleep(for: .milliseconds(500))
            guard await canRetry() else { throw CancellationError() }
            return try await operation()
        }
    }

    private static func interrupted(_ error: URLError) -> Bool {
        switch error.code {
        case .networkConnectionLost, .notConnectedToInternet, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed,
            .cancelled:
            true
        default:
            false
        }
    }
}

final class ReadThrottle: Sendable {
    static let shared = ReadThrottle()

    struct Scope: Hashable, Sendable {
        let account: UUID
        let host: String
        let scheme: String
        let port: Int
    }
    struct Permit: Sendable {
        let scope: Scope
        let probe: UUID?
    }
    private struct Pause {
        let until: TimeInterval
        var probe: UUID?
    }
    private let paused = Mutex<[Scope: Pause]>([:])

    func begin(_ url: URL?, account: UUID? = CatalogueReads.accountID,
        now: TimeInterval = ProcessInfo.processInfo.systemUptime) throws -> Permit? {
        guard let account, let url, let host = url.host()?.lowercased(), let scheme = url.scheme?.lowercased()
        else { return nil }
        let key = Scope(account: account, host: host, scheme: scheme, port: url.port ?? (scheme == "https" ? 443 : 80))
        return try paused.withLock { state in
            guard let pause = state[key] else { return Permit(scope: key, probe: nil) }
            guard now >= pause.until, pause.probe == nil else { throw PlaybackIssue.busy }
            let probe = UUID()
            state[key]?.probe = probe
            return Permit(scope: key, probe: probe)
        }
    }

    /// The next ordinary request is the probe. No sleeping task, background
    /// timer or second request is created. Late replies cannot shorten a pause.
    func observe(_ response: URLResponse, permit: Permit?, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard let permit, let http = response as? HTTPURLResponse else { return }
        let header = http.value(forHTTPHeaderField: "Retry-After")
        guard http.statusCode == 429 || (http.statusCode == 503 && header != nil) else { return }
        let until = now + Self.delay(header)
        paused.withLock { state in
            if state.count >= 256, state[permit.scope] == nil,
                let first = state.min(by: { $0.value.until < $1.value.until }) {
                state.removeValue(forKey: first.key)
            }
            state[permit.scope] = Pause(until: max(state[permit.scope]?.until ?? 0, until))
        }
    }

    func finish(_ permit: Permit?) {
        guard let permit, let probe = permit.probe else { return }
        paused.withLock { state in
            if state[permit.scope]?.probe == probe { state[permit.scope] = nil }
        }
    }

    static func delay(_ header: String?, now: Date = .now) -> TimeInterval {
        guard let text = header?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty,
            text.utf8.count <= 64 else { return 60 }
        // Cap server-directed pauses at an hour. Use a monotonic clock once
        // the HTTP date has been converted into a duration.
        if text.utf8.allSatisfy({ (48...57).contains($0) }), let seconds = Double(text) {
            return min(3600, max(1, seconds))
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE',' dd MMM yyyy HH':'mm':'ss 'GMT'"
        guard let date = formatter.date(from: text) else { return 60 }
        return min(3600, max(1, date.timeIntervalSince(now)))
    }
}
