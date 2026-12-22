// SPDX-License-Identifier: MPL-2.0
#if KATER_IOS15
import Darwin
import Foundation

// Only the iOS 15 build uses these implementations. Keep the same units at
// call sites, including deadlines supplied by the playback coordinator.
private extension Int64 {
    func addingClamped(_ value: Int64) -> Int64 {
        let (result, overflow) = addingReportingOverflow(value)
        return overflow ? (value < 0 ? .min : .max) : result
    }
}

public struct Duration: Comparable, Sendable {
    fileprivate let ns: Int64

    private static func scaled(_ value: Int, by factor: Int64) -> Self {
        let (result, overflow) = Int64(value).multipliedReportingOverflow(by: factor)
        return Self(ns: overflow ? (value < 0 ? .min : .max) : result)
    }

    public static func milliseconds(_ value: Int) -> Self {
        scaled(value, by: 1_000_000)
    }

    public static func seconds(_ value: Int) -> Self {
        scaled(value, by: 1_000_000_000)
    }

    public static func seconds(_ value: Double) -> Self {
        guard value.isFinite else { return Self(ns: 0) }
        return Self(ns: Int64(exactly: (value * 1e9).rounded()) ?? (value < 0 ? .min : .max))
    }

    public var components: (seconds: Int64, attoseconds: Int64) {
        (ns / 1_000_000_000, ns % 1_000_000_000 * 1_000_000_000)
    }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.ns < rhs.ns }
    public static func + (lhs: Self, rhs: Self) -> Self { Self(ns: lhs.ns.addingClamped(rhs.ns)) }
}

public enum ContinuousClock {
    public struct Instant: Comparable, Hashable, Sendable {
        private let ns: Int64

        // Darwin CLOCK_MONOTONIC advances during sleep and ignores changes to wall time.
        public static var now: Self { Self(ns: Int64(clock_gettime_nsec_np(CLOCK_MONOTONIC))) }
        public func duration(to end: Self) -> Duration { end - self }
        public static func < (lhs: Self, rhs: Self) -> Bool { lhs.ns < rhs.ns }
        public static func + (lhs: Self, rhs: Duration) -> Self { Self(ns: lhs.ns.addingClamped(rhs.ns)) }
        public static func - (lhs: Self, rhs: Self) -> Duration { Duration(ns: lhs.ns - rhs.ns) }
    }
    public static var now: Instant { .now }
}

extension Task where Success == Never, Failure == Never {
    public static func sleep(for duration: Duration) async throws {
        try checkCancellation()
        if duration.ns > 0 { try await sleep(nanoseconds: UInt64(duration.ns)) }
    }
}

// The value never escapes the lock by reference. No operation can suspend
// with the lock held. Only used for Sendable values in the media core.
final class Mutex<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value

    init(_ initial: Value) { value = initial }

    func withLock<Result>(_ body: (inout Value) throws -> Result) rethrows -> Result {
        lock.lock()
        defer { lock.unlock() }
        return try body(&value)
    }
}

extension URL {
    static var cachesDirectory: URL { FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0] }
    static var applicationSupportDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    }

    func host(percentEncoded: Bool = true) -> String? {
        let parts = URLComponents(url: self, resolvingAgainstBaseURL: true)
        return percentEncoded ? parts?.percentEncodedHost : parts?.host
    }

    func query(percentEncoded: Bool = true) -> String? {
        let parts = URLComponents(url: self, resolvingAgainstBaseURL: true)
        return percentEncoded ? parts?.percentEncodedQuery : parts?.query
    }

    func path(percentEncoded: Bool = true) -> String {
        let parts = URLComponents(url: self, resolvingAgainstBaseURL: true)
        return (percentEncoded ? parts?.percentEncodedPath : parts?.path) ?? path
    }

    func appending(path: String) -> URL {
        appendingPathComponent(path, isDirectory: path.hasSuffix("/"))
    }

    // A component may contain a slash (for example a playlist password).
    // Never let it become a new path segment, a query, or a fragment.
    func appending(component: String) -> URL {
        guard component.contains("/") else { return appendingPathComponent(component, isDirectory: false) }
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/%")
        guard var parts = URLComponents(url: self, resolvingAgainstBaseURL: true),
            let encoded = component.addingPercentEncoding(withAllowedCharacters: allowed)
        else { return appendingPathComponent(component.replacingOccurrences(of: "/", with: "%2F")) }
        if !parts.percentEncodedPath.hasSuffix("/") { parts.percentEncodedPath += "/" }
        parts.percentEncodedPath += encoded
        return parts.url ?? appendingPathComponent(encoded)
    }

    mutating func append(component: String) { self = appending(component: component) }
}
#endif
