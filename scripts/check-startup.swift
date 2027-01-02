// SPDX-License-Identifier: MPL-2.0
import Foundation
import MediaCore
import Security
#if os(iOS) && targetEnvironment(simulator)
import XCTest
#if canImport(KaterTouch)
@testable import KaterTouch
#else
@testable import Kater
#endif

@MainActor
final class StartupTests: XCTestCase {
    func testOpeningSavedLibrary() async throws {
        let env = ProcessInfo.processInfo.environment
        let count = try XCTUnwrap(env["KATER_START_COUNT"].flatMap(Int.init))
        let port = try XCTUnwrap(env["KATER_START_PORT"].flatMap(UInt16.init))
        try await LaunchCheck.run(count: count, port: port, verify: true)
    }
}
#endif

/// Run with check-startup.py. Use a disposable service for all saved state.
#if os(macOS)
@main
#endif
@MainActor
private struct LaunchCheck {
    #if os(macOS)
    static func main() async throws {
        let count = Int(CommandLine.arguments[1])!
        let port = UInt16(CommandLine.arguments[2])!
        try await run(count: count, port: port, verify: CommandLine.arguments.contains("--verify"))
    }
    #endif
    static func run(count: Int, port: UInt16, verify: Bool) async throws {
        let service = "cloud.kater.launch-check." + UUID().uuidString
        let defaults = UserDefaults(suiteName: service)!
        defer {
            defaults.removePersistentDomain(forName: service)
            SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: service] as CFDictionary)
            for kind in [FileManager.SearchPathDirectory.applicationSupportDirectory, .cachesDirectory] {
                let root = FileManager.default.urls(for: kind, in: .userDomainMask)[0]
                try? FileManager.default.removeItem(at: root.appendingPathComponent(service))
            }
        }
        let vault = Vault(service: service)
        let account = try Account(source: .jellyfin, address: "http://127.0.0.1:\(port)",
                                  username: "A", secret: "fixture", userID: "test")
        var saved = Shelf()
        let rows: [[String: Any]] = (0..<count).map { number in
            let item = String(number)
            return ["id": account.mediaID(item), "itemID": item, "title": "Station " + item,
                    "overview": "", "position": number < 5 ? 420 : 0, "duration": 5400]
        }
        saved.films = try JSONDecoder().decode([Film].self, from: JSONSerialization.data(withJSONObject: rows))
        saved.resumeIDs = Array(saved.films.prefix(5).map(\.id))
        let empty = Library(vault: vault, defaults: defaults)
        let first = Date()
        await empty.restore()
        precondition(empty.restored && empty.accounts.isEmpty)
        let cold = Date().timeIntervalSince(first)
        try await vault.save(account, shelf: saved)

        let library = Library(vault: Vault(service: service), defaults: defaults)
        var last = Date()
        var longest = 0.0
        let start = last
        let heartbeat = Task { @MainActor in
            while !Task.isCancelled {
                let now = Date()
                longest = max(longest, now.timeIntervalSince(last))
                last = now
                try? await Task.sleep(for: .milliseconds(5))
            }
        }
        await library.restore()
        let opened = Date()
        heartbeat.cancel()
        await heartbeat.value
        longest = max(longest, opened.timeIntervalSince(last))
        precondition(library.restored && library.catalogue.movies.count == count)
        let read = Date()
        for _ in 0..<24 {
            precondition(library.resumed.map(\.id) == saved.resumeIDs)
        }
        let repeatTime = Date().timeIntervalSince(read)
        var measurements = ["empty_ms": cold * 1000, "saved_ms": opened.timeIntervalSince(start) * 1000,
                            "main_gap_ms": longest * 1000, "resume_24_ms": repeatTime * 1000]
        #if canImport(KaterTouch)
        let browse = Date()
        let movies = library.compactTitles(series: false)
        precondition(movies.count == count)
        measurements["movies_ms"] = Date().timeIntervalSince(browse) * 1000
        let repeatBrowse = Date()
        for _ in 0..<3 {
            precondition(library.compactTitles(series: false).map(\.id) == movies.map(\.id))
        }
        measurements["movies_3_ms"] = Date().timeIntervalSince(repeatBrowse) * 1000
        let details = Date()
        for film in saved.films.suffix(24) {
            precondition(library.compactFilm(film.id)?.id == film.id)
        }
        measurements["detail_24_ms"] = Date().timeIntervalSince(details) * 1000
        let query = Date()
        let hits = library.compactTitles(series: false, query: "station 1")
        measurements["query_ms"] = Date().timeIntervalSince(query) * 1000
        precondition(hits.map(\.id) == movies.filter { $0.name.localizedStandardContains("station 1") }.map(\.id))
        precondition(library.compactTitles(series: false, source: account.id).map(\.id) == movies.map(\.id))
        precondition(library.compactTitles(series: false, source: UUID()).isEmpty)
        var started = LibraryFilter()
        started.status = .started
        precondition(Set(library.compactTitles(series: false, filter: started).map(\.id)) == Set(saved.resumeIDs))
        precondition(library.compactTitles(series: true).isEmpty)
        precondition(library.compactFilm("unknown") == nil)
        #endif
        print(String(decoding: try JSONEncoder().encode(measurements), as: UTF8.self))
        defer { library.setServerForeground(false) }
        guard verify else { return }
        let index = library.filmGeneration
        // The script holds the server response until this client has opened
        // the saved library. Repeated activations must not queue more reads.
        func signal(_ path: String) async throws {
            let url = URL(string: "http://127.0.0.1:\(port)/fixture/" + path)!
            let (_, response) = try await URLSession.shared.data(from: url)
            try PlaybackIssue.check(response)
        }
        try await Task.sleep(for: .milliseconds(100))
        precondition(library.busy.contains(account.id))
        for _ in 0..<3 { library.refreshOnReturn(resumeOtherServers: true) }
        try await signal("opened")
        for _ in 0..<500 where !library.busy.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        precondition(library.busy.isEmpty && library.failures.isEmpty && library.filmGeneration == index)
        try await signal("offline")
        await library.refresh(connection: account.id, resumeOnly: true)
        precondition(library.failures[account.id] == .offline && library.resumed.map(\.id) == saved.resumeIDs)
        try await signal("online")
        await library.refresh(connection: account.id, resumeOnly: true)
        precondition(library.failures.isEmpty && library.resumed.first?.position == 485)
        #if canImport(KaterTouch)
        precondition(library.compactFilm(saved.resumeIDs[0])?.position == 485)
        #endif
        await library.restore()
        precondition(library.restored && library.catalogue.movies.count == count)
    }
}
