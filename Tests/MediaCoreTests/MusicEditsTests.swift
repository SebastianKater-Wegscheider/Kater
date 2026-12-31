// SPDX-License-Identifier: MPL-2.0
#if DEBUG && !KATER_IOS15
import Foundation
import Synchronization
import Testing
@testable import MediaCore

struct MusicEditsTests {
    private struct Store: Sendable {
        var order = ["one", "two", "one"]
        var revision = 1
        var favourite = false
        var missing = false
        var readOnly = false
        var restricted = false
        var supportsForms = true
        var deliveredWithoutReply = false
        var changes: [String] = []
    }

    private final class Library: Sendable {
        let scope = LibraryScope(connectionID: UUID(), profileID: UUID())
        let state = Mutex(Store())
        var playlist: MusicID { MusicID(scope: scope, kind: .playlist, value: "after") }
        var song: MusicID { MusicID(scope: scope, kind: .track, value: "one") }

        func writer(_ service: MusicService) throws -> MusicEdits {
            let root = try OpenSubsonic.address("https://session.example/music", service: service)
            return try MusicEdits(client: OpenSubsonic(scope: scope, root: root) { request in
                let url = try #require(request.url)
                #expect(url.deletingLastPathComponent().path == root.path + "/rest")
                let route = url.deletingPathExtension().lastPathComponent
                let fields = request.httpBody.map { String(decoding: $0, as: UTF8.self) }
                let params = URLComponents(string: "?" + (fields ?? ""))?.queryItems ?? []
                func values(_ key: String) -> [String] { params.filter { $0.name == key }.compactMap(\.value) }
                func result(_ fields: [String: Any]) throws -> OpenSubsonic.Reply {
                    let object = ["subsonic-response": fields.merging(["status": "ok"]) { old, _ in old }]
                    return try .init(status: 200, data: JSONSerialization.data(withJSONObject: object))
                }
                func entry(_ id: String) -> [String: String] { ["id": id, "title": "Fähre " + id] }
                return try self.state.withLock { store in
                    switch route {
                    case "getOpenSubsonicExtensions":
                        return try result(["openSubsonicExtensions": store.supportsForms ? [["name":"formPost","versions":[1]]] : []])
                    case "getStarred2":
                        return try result(["starred2": ["song": store.favourite ? [entry("one")] : []]])
                    case "getPlaylist":
                        let entries = store.missing ? ["one", "one"] : store.order
                        let list: [String: Any] = ["id":"after","name":"After Hours","changed":String(store.revision),
                            "owner":"Mara","readonly":store.readOnly,"songCount":store.order.count,"entry":entries.map(entry)]
                        return try result(["playlist":list])
                    default: break
                    }
                    #expect(request.httpMethod == "POST")
                    #expect(url.query == nil)
                    #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded")
                    #expect(values("c") == ["Kater"])
                    store.changes.append(route)
                    if store.restricted { return .init(status: 403, data: Data()) }
                    switch route {
                    case "star", "unstar":
                        #expect(values("id") == ["one"])
                        store.favourite = route == "star"
                    case "createPlaylist":
                        if values("playlistId").isEmpty {
                            #expect(values("name") == ["Mára + Elin & 西"])
                        } else {
                            #expect(values("playlistId") == ["after"])
                            #expect(values("name").isEmpty)
                        }
                        store.order = values("songId")
                        store.revision += 1
                        return try result(["playlist":["id":"after","name":"After Hours"]])
                    case "updatePlaylist":
                        #expect(values("playlistId") == ["after"])
                        if let raw = values("songIndexToRemove").first, let index = Int(raw) {
                            store.order.remove(at: index)
                        } else {
                            store.order += values("songIdToAdd")
                        }
                        store.revision += 1
                        if store.deliveredWithoutReply { throw URLError(.timedOut) }
                    default:
                        Issue.record("Unexpected route")
                        throw MusicLibraryError.invalidRequest
                    }
                    return try result([:])
                }
            })
        }
    }

    @Test(arguments: MusicService.allCases)
    func oneOccurrenceAndNoMembershipOrRequest(_ service: MusicService) async throws {
        let library = Library()
        let writer = try library.writer(service)
        let song = library.song
        let fav = try await writer.favourite(song, value: true)
        #expect(fav.map(\.id) == [song])
        _ = try await writer.favourite(song, value: true)
        let removed = try await writer.favourite(song, value: false)
        #expect(removed.isEmpty)
        let initial = try await writer.list(library.playlist)
        let second = MusicOccurrence.ID(playlist: library.playlist, index: 2)
        let moved = try await writer.apply(.move(second, to: 1), to: initial)
        #expect(moved.tracks.map { $0.id.value } == ["one", "one", "two"])
        let shortened = try await writer.apply(.remove(.init(playlist: library.playlist, index: 1)), to: moved)
        #expect(shortened.tracks.map { $0.id.value } == ["one", "two"])
        let saved = try await writer.apply(.append(song), to: shortened)
        #expect(saved.tracks.map { $0.id.value } == ["one", "two", "one"])
        let new = try await writer.create("  Mára + Elin & 西  ", with: song)
        #expect(new.tracks.map(\.id) == [song])
        #expect(library.state.withLock { $0.changes } == ["star","unstar","createPlaylist","updatePlaylist","updatePlaylist","createPlaylist"])
    }

    @Test(arguments: MusicService.allCases)
    func changesRejectedWhenServerListIsUnsafe(_ service: MusicService) async throws {
        let library = Library()
        let writer = try library.writer(service)
        let current = try await writer.list(library.playlist)
        let other = Library()
        await #expect(throws: MusicLibraryError.invalidRequest) { try await writer.apply(.append(other.song), to: current) }
        await #expect(throws: MusicLibraryError.invalidRequest) {
            try await writer.apply(.remove(.init(playlist: other.playlist, index: 1)), to: current)
        }
        library.state.withLock { $0.missing = true }
        let missing = try await writer.list(library.playlist)
        #expect(!missing.complete && !missing.editable)
        await #expect(throws: MusicEditFailure.readOnly) { try await writer.apply(.append(library.song), to: missing) }
        library.state.withLock { $0.missing = false; $0.readOnly = true }
        await #expect(throws: MusicEditFailure.readOnly) { try await writer.apply(.append(library.song), to: current) }
        library.state.withLock { $0.readOnly = false; $0.revision += 1 }
        await #expect(throws: MusicEditFailure.changed) { try await writer.apply(.append(library.song), to: current) }
        library.state.withLock { $0.revision -= 1; $0.order.swapAt(1, 2) }
        await #expect(throws: MusicEditFailure.changed) { try await writer.apply(.append(library.song), to: current) }
        #expect(library.state.withLock { $0.changes.isEmpty })
    }

    @Test(arguments: MusicService.allCases)
    func timeoutAndDenialNeverResend(_ service: MusicService) async throws {
        let library = Library()
        library.state.withLock { $0.supportsForms = false }
        let old = try library.writer(service)
        await #expect(throws: MusicEditFailure.unavailable) { try await old.favourite(library.song, value: true) }
        library.state.withLock { $0.supportsForms = true; $0.restricted = true }
        let writer = try library.writer(service)
        let snapshot = try await writer.list(library.playlist)
        await #expect(throws: MusicLibraryError.forbidden) { try await writer.favourite(library.song, value: true) }
        #expect(library.state.withLock { !$0.favourite })
        library.state.withLock { $0.restricted = false; $0.deliveredWithoutReply = true }
        await #expect(throws: MusicEditFailure.uncertain) { try await writer.apply(.append(library.song), to: snapshot) }
        await #expect(throws: MusicEditFailure.changed) { try await writer.apply(.append(library.song), to: snapshot) }
        let refreshed = try await writer.list(library.playlist)
        #expect(refreshed.tracks.count == 4)
        #expect(library.state.withLock { $0.changes } == ["star", "updatePlaylist"])
    }
}
#endif
