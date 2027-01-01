// SPDX-License-Identifier: MPL-2.0
#if !KATER_IOS15
import Foundation

/// A short-lived, per-reader cache for presentation data. One caller leaving
/// must not cancel another view's request for the same album cover. When
/// the last caller leaves, release the network slot immediately.
actor MusicReadCache<Key: Hashable & Sendable, Value: Sendable> {
    private struct Entry {
        let value: Value
        let expires: ContinuousClock.Instant
        let cost: Int
    }
    private struct Read {
        let id: UUID
        let task: Task<Void, Never>
        var listeners: [UUID: CheckedContinuation<Value, Error>]
    }
    private let lifetime: Duration
    private let capacity: Int
    private let cost: @Sendable (Value) -> Int
    private var entries = [Key: Entry]()
    private var reads = [Key: Read]()

    init(seconds: Int, capacity: Int, cost: @escaping @Sendable (Value) -> Int = { _ in 1 }) {
        lifetime = .seconds(seconds)
        self.capacity = capacity
        self.cost = cost
    }

    func value(for key: Key, load: @escaping @Sendable () async throws -> Value) async throws -> Value {
        try Task.checkCancellation()
        entries = entries.filter { $0.value.expires > .now }
        if let entry = entries[key] { return entry.value }
        let listener = UUID()
        let value = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (reply: CheckedContinuation<Value, Error>) in
                if reads[key] != nil {
                    reads[key]?.listeners[listener] = reply
                    return
                }
                let id = UUID()
                let task = Task {
                    do { finish(key, id, .success(try await load())) }
                    catch { finish(key, id, .failure(error)) }
                }
                reads[key] = Read(id: id, task: task, listeners: [listener: reply])
            }
        } onCancel: { Task { await self.remove(listener, for: key) } }
        try Task.checkCancellation()
        return value
    }

    private func remove(_ listener: UUID, for key: Key) {
        reads[key]?.listeners.removeValue(forKey: listener)?.resume(throwing: CancellationError())
        if reads[key]?.listeners.isEmpty == true { reads.removeValue(forKey: key)?.task.cancel() }
    }

    private func finish(_ key: Key, _ id: UUID, _ result: Result<Value, Error>) {
        guard reads[key]?.id == id, let read = reads.removeValue(forKey: key) else { return }
        if case .success(let value) = result {
            let size = cost(value)
            if size > 0 && size <= capacity {
                var total = entries.values.reduce(size) { $0 + $1.cost }
                while total > capacity || entries.count >= 64 {
                    guard let oldest = entries.min(by: { $0.value.expires < $1.value.expires }) else { break }
                    total -= oldest.value.cost
                    entries[oldest.key] = nil
                }
                entries[key] = Entry(value: value, expires: .now + lifetime, cost: size)
            }
        }
        for reply in read.listeners.values { reply.resume(with: result) }
    }
}

extension OpenSubsonic {
    /// Never use a presentation result as authorisation or as the check
    /// preceding a write. Polling, retries and request review use search().
    public func browseSearch(_ query: String, limit: Int) async throws -> MusicResults {
        guard let transport, !query.isEmpty, query.utf8.count <= 512, limit <= 100 else {
            return try await search(query, offset: 0, limit: limit)
        }
        try transport.check()
        let page = try await transport.browse.value(for: "\(limit):" + query) {
            try await search(query, offset: 0, limit: limit)
        }
        try transport.check()
        return page
    }
}
#endif
