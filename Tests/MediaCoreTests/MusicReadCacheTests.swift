// SPDX-License-Identifier: MPL-2.0
#if DEBUG && !KATER_IOS15
import Foundation
import Testing
@testable import MediaCore

struct MusicReadCacheTests {
    private actor Source {
        var count = 0
        func fetch() async throws -> Int {
            count += 1
            try await Task.sleep(for: .milliseconds(90))
            return count
        }
    }

    @Test func duplicateReadersShareOnlyTheirCurrentSession() async throws {
        let source = Source()
        let cache = MusicReadCache<String, Int>(seconds: 8, capacity: 2)
        let another = MusicReadCache<String, Int>(seconds: 8, capacity: 2)
        let values = try await withThrowingTaskGroup(of: Int.self) { group in
            for _ in 0..<12 {
                group.addTask { try await cache.value(for: "Dawn") { try await source.fetch() } }
            }
            var values = [Int]()
            for try await value in group { values.append(value) }
            return values
        }
        #expect(values == Array(repeating: 1, count: 12))
        let warm = try await cache.value(for: "Dawn") { 9 }
        #expect(warm == 1)
        let separate = try await another.value(for: "Dawn") { try await source.fetch() }
        #expect(separate == 2)
    }

    @Test func expirationCapacityAndErrorsAllowNewReads() async throws {
        let cache = MusicReadCache<String, Int>(seconds: 10, capacity: 2) { $0 }
        _ = try await cache.value(for: "one") { 1 }
        _ = try await cache.value(for: "two") { 2 }
        #expect(try await cache.value(for: "one") { 3 } == 3)
        #expect(try await cache.value(for: "one") { 1 } == 1)
        let expired = MusicReadCache<String, Int>(seconds: 0, capacity: 1)
        _ = try await expired.value(for: "soon") { 1 }
        #expect(try await expired.value(for: "soon") { 2 } == 2)
        await #expect(throws: MusicLibraryError.offline) {
            try await cache.value(for: "failure") { throw MusicLibraryError.offline }
        }
        #expect(try await cache.value(for: "failure") { 1 } == 1)
    }

    @Test func cancellationAllowsReplacement() async throws {
        let cache = MusicReadCache<String, Int>(seconds: 5, capacity: 2)
        let (ready, signal) = AsyncStream<Void>.makeStream()
        let abandoned = Task {
            try await cache.value(for: "song") {
                signal.yield()
                try await Task.sleep(for: .seconds(15))
                return 0
            }
        }
        for await _ in ready { break }
        abandoned.cancel()
        await #expect(throws: CancellationError.self) { try await abandoned.value }
        #expect(try await cache.value(for: "song") { 1 } == 1)
    }
}
#endif
