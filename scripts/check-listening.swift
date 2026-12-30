// SPDX-License-Identifier: MPL-2.0
import Foundation
import MediaCore
import Security

// The isolated audiobook probe has no library or live music session.
@MainActor final class MusicPlayback {
    private(set) var handoffs = 0
    func relinquish() { handoffs += 1 }
}

// Keep the test's silent players out of the system media controls.
@MainActor final class SystemPlayback {
    enum Action { case play, pause, toggle, stop, next, previous, skip, back, scrub }
    var listeningRate: Float?
    func startListening(_ audio: Listening) {}
    func updateListening(_ audio: Listening) { listeningRate = audio.effectiveRate }
    func end() {}
}

@main @MainActor
struct CheckListening {
    enum Failure: Error { case fixture, download, timeout, playback, position, conflict }
    static let origin = "http://127.0.0.1:18796"

    static func fixture(_ action: String) async throws {
        var request = URLRequest(url: URL(string: origin + "/fixture/" + action)!)
        request.httpMethod = "POST"
        let (_, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure.fixture }
    }

    static func wait(_ condition: () async throws -> Bool) async throws {
        for _ in 0..<200 {
            if try await condition() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw Failure.timeout
    }

    static func ready(_ audio: Listening, at expected: Double) async throws {
        try await wait { !audio.loading }
        guard audio.issue == nil, audio.conflict == nil, audio.playing else { throw Failure.playback }
        guard abs(audio.position - expected) < 1 else { throw Failure.position }
    }

    static func connect(_ suite: String) async throws -> (Listening, Audiobook, Audiobookshelf) {
        let client = try await Audiobookshelf.login(address: origin, username: "Alex", password: "listen")
        let audio = Listening()
        await audio.restore(vault: Vault(service: suite), defaults: UserDefaults(suiteName: suite)!)
        try await audio.connect(client, catalogue: client.catalogue())
        guard let book = audio.books.first(where: { $0.id == "ferry" }) else { throw Failure.fixture }
        audio.download(try await audio.downloadInfo(book))
        await audio.transfers[book.id]?.value
        guard audio.copy(for: book)?.finished == true else { throw Failure.download }
        return (audio, book, client)
    }

    static func main() async throws {
        let suites = (1...2).map { _ in "cloud.kater.listening-check." + UUID().uuidString }
        defer {
            for suite in suites {
                UserDefaults.standard.removePersistentDomain(forName: suite)
                try? FileManager.default.removeItem(at: URL.applicationSupportDirectory.appending(component: suite))
                SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: suite] as CFDictionary)
            }
        }
        let (first, book, _) = try await connect(suites[0])
        let (second, cached, client) = try await connect(suites[1])
        func server(_ value: Double) async throws -> Bool {
            let time = try await client.remotePosition(book.id)?.seconds ?? -1
            return abs(time - value) < 1
        }

        let music = MusicPlayback()
        first.music = music
        first.start(book)
        try await ready(first, at: 97)
        guard music.handoffs == 1 else { throw Failure.playback }
        first.seek(180)
        try await ready(first, at: 180)
        try await fixture("hold")
        first.pause()
        try await fixture("reading")
        first.seek(153)
        first.stop()
        try await fixture("release")
        try await wait { try await server(153) }
        print("A stop during the previous save sent the final rewind.")

        second.start(cached)
        try await ready(second, at: 153)
        second.pause()
        first.start(book)
        try await ready(first, at: 153)
        first.seek(65)
        try await ready(first, at: 65)
        try await fixture("fail-next")
        first.pause()
        first.stop()
        try await wait { try await server(65) }
        second.play()
        try await ready(second, at: 65)
        second.pause()
        second.stop()
        print("A fresh open and a paused player both followed the server, including after a failed upload.")

        first.start(book)
        try await ready(first, at: 65)
        try await fixture("offline")
        first.seek(115)
        try await ready(first, at: 115)
        first.stop()
        try await fixture("failed")
        second.start(cached)
        try await ready(second, at: 65)
        second.seek(128)
        try await ready(second, at: 128)
        try await fixture("online")
        second.stop()
        try await wait { try await server(128) }
        first.start(book)
        try await wait { !first.loading }
        guard first.conflict?.position.seconds == 115, first.session?.progress?.seconds == 128 else { throw Failure.conflict }
        first.stop()
        guard try await server(128) else { throw Failure.position }
        print("Divergent offline progress required a choice. Cancellation preserved both positions.")
        try await fixture("hold")
        second.start(cached)
        try await fixture("reading")
        try await ready(second, at: 128)
        try await fixture("release")
        second.pause()
        second.stop()
        print("A stalled server still allowed listening from the saved copy.")

        try await fixture("short")
        second.start(cached)
        try await ready(second, at: 128)
        second.stop()
        try await fixture("original")
        print("A replacement recording could not supply a resume position.")
        second.start(cached)
        try await ready(second, at: 128)
        second.seek(240)
        try await wait { try await server(240) }
        second.stop()
        guard let chapter = try await second.chapters(for: cached).last else { throw Failure.fixture }
        second.start(cached, at: chapter)
        try await ready(second, at: 150)
        second.stop()
        try await wait { try await server(150) }
        print("An explicit chapter selection after completion synced the new position.")
        try await first.remove()
        try await second.remove()
    }
}
