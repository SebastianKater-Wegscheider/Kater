// SPDX-License-Identifier: MPL-2.0
import AVFoundation
import Foundation
import MediaCore
import Security

// Keep the muted probe off the real Mac's system media controls. Record each
// Now Playing handoff, including repeat plays of a single queue occurrence.
@MainActor final class SystemPlayback {
    enum Action { case play, pause, toggle, stop, next, previous, skip, back, scrub }
    static var starts: [UUID] = []
    func startMusic(_ music: MusicPlayback) { Self.starts.append(music.queue.current!.id) }
    func updateMusic(_ music: MusicPlayback) {}
    func end() {}
}

@MainActor final class Playback {
    var choice: String?
    func stop() { choice = nil }
}

@MainActor final class Library {
    let selectingProfile = false
    let listening = Book()
    @MainActor final class Book {
        var current: String?
        func stop() { current = nil }
    }
}

@main @MainActor
struct CheckMusic {
    enum Failure: Error { case fixture, timeout(Int), playback, replacement, order, restore, handoff }
    static let origin = "http://127.0.0.1:" + CommandLine.arguments[1]

    static func wait(line: Int = #line, _ condition: () async throws -> Bool) async throws {
        for _ in 0..<600 {
            if try await condition() { return }
            try await Task.sleep(for: .milliseconds(15))
        }
        throw Failure.timeout(line)
    }

    static func fixture(_ path: String) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(from: URL(string: origin + "/fixture/" + path)!)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure.fixture }
        return data
    }

    @MainActor final class Probe {
        let library = Library()
        let video = Playback()
        let vault: Vault
        var engine: AVQueuePlayer?

        init(_ suite: String) { vault = Vault(service: suite) }

        func makePlayer() -> MusicPlayback {
            let music = MusicPlayback { [weak self] in
                let player = AVQueuePlayer()
                player.isMuted = true
                self?.engine = player
                return player
            }
            music.library = library
            music.video = video
            music.accounts.activate(profile: .primary, vault: vault)
            return music
        }

        func session() async -> MusicPlayback {
            let music = makePlayer()
            await music.restore()
            return music
        }
    }

    static func run(_ mode: String) async throws {
        let suite = "cloud.kater.music-check." + UUID().uuidString
        defer { SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: suite] as CFDictionary) }
        let probe = Probe(suite)
        let music = await probe.session()
        let navidrome = mode == "alac" || mode == "failure"
        try await music.accounts.save(service: navidrome ? .navidrome : .droppedNeedle,
            address: origin + "/" + mode,
            credential: navidrome ? .apiKey("demo") : .password(username: "demo", password: "demo"))
        guard let client = music.accounts.client,
              let album = try await client.albums(offset: 0, limit: 1).first else { throw Failure.fixture }
        let tracks = try await client.tracks(in: album.id)
        guard tracks.count == 3 else { throw Failure.fixture }
        SystemPlayback.starts = []
        probe.library.listening.current = "Fictional book"
        if mode == "revoked" {
            music.start(tracks, at: 0, collection: .album(album))
            try await wait { music.issue == .reauthenticate }
            guard !music.playing, music.queue.index == 0 else { throw Failure.order }
            await music.suspend()
            print("A revoked music transfer requested sign-in at the same occurrence.")
            return
        }
        let pending = ["warm", "partial"].contains(mode) ? MusicWarmup(tracks[0], client: client) : nil
        if pending != nil {
            try await Task.sleep(for: .milliseconds(mode == "warm" ? 550 : 160))
            guard !music.playing, music.current == nil, probe.engine == nil,
                  probe.library.listening.current != nil else { throw Failure.handoff }
        }
        let start = ProcessInfo.processInfo.systemUptime
        if let pending {
            music.start(tracks, at: 0, collection: .album(album), warmup: pending)
            pending.discard()  // The view disappears as playback takes ownership.
        } else {
            let first = try await client.stream(tracks[0])
            music.start(tracks, at: 1, collection: .album(album), prepared: first)
            guard music.current == nil, !first.matches(tracks[0], readerID: UUID()) else { throw Failure.replacement }
            music.start(tracks, at: 0, collection: .album(album), prepared: first)
        }
        try await wait { music.playing && (probe.engine?.currentTime().seconds ?? 0) > 0.1 }
        let elapsed = ProcessInfo.processInfo.systemUptime - start
        print("\(mode) reached 100 ms of muted playback in \(Int(elapsed * 1000)) ms.")
        guard let engine = probe.engine, probe.library.listening.current == nil else { throw Failure.handoff }
        switch mode {
        case "cold", "warm", "partial", "lossless", "native-alac", "high-rate":
            guard music.current?.id == tracks[0].id else { throw Failure.order }
        case "progressive":
            _ = try await fixture("finish")
            print("The muted player clock advanced before the lengthless transcode finished.")
        case "failure":
            try await wait { music.elapsed > 0.8 }
            guard music.issue == nil, music.current?.id == tracks[0].id else { throw Failure.playback }
            try await wait { music.issue == .reauthenticate }
            guard music.current?.id == tracks[1].id, !music.playing else { throw Failure.order }
            music.perform(.next)
            try await wait { music.playing && music.current?.id == tracks[2].id }
            print("A refused successor left the first track playing, stopped on the second and allowed Skip.")
        case "late":
            try await wait { try await fixture("held") == Data("yes".utf8) }
            let removed = music.queue.order[1].id
            let last = music.queue.order[2].id
            music.edit { queue in
                queue.move(last, to: 0)
                queue.remove(removed)
            }
            _ = try await fixture("release")
            try await wait { music.queue.current?.id == last }
            guard probe.engine === engine, SystemPlayback.starts == [music.queue.order[0].id, last] else {
                throw Failure.replacement
            }
            print("Reordering during a held audio request ignored the late result from the removed song.")
        default:
            let origin = ProcessInfo.processInfo.systemUptime - engine.currentTime().seconds
            try await wait { engine.items().count == 2 }
            guard music.queue.index == 0 else { throw Failure.order }
            try await wait { music.queue.index == 1 && engine.currentTime().seconds > 0.15 }
            let delta = ProcessInfo.processInfo.systemUptime - engine.currentTime().seconds - origin - 3
            guard music.queue.history.map(\.id) == [music.queue.order[0].id],
                  engine === probe.engine, SystemPlayback.starts == music.queue.order.prefix(2).map(\.id)
                else { throw Failure.replacement }
            print("MP3 from \(mode): muted AVQueuePlayer boundary, signed clock gap (+) / overlap (−) \(Int(delta * 1000)) ms.")
            music.perform(.pause)
            music.perform(.scrub, seconds: 1.3)
            try await wait { abs(engine.currentTime().seconds - 1.3) < 0.08 }
            music.perform(.play)
            music.perform(.next)
            music.perform(.previous)
            music.perform(.next)
            try await wait { music.playing && music.queue.index == 2 }
            music.edit { $0.repeatMode = .all }
            try await wait { music.queue.index == 0 }
            let first = music.queue.current!.id
            music.edit { $0.repeatMode = .one }
            let before = SystemPlayback.starts.count
            try await wait { SystemPlayback.starts.count > before }
            guard SystemPlayback.starts.count == before + 1, music.queue.current?.id == first else { throw Failure.order }
            music.edit { $0.repeatMode = .off }
            try await wait { probe.engine?.items().count == 2 }
            music.edit { $0.clearUpcoming() }
            guard probe.engine?.items().count == 1 else { throw Failure.order }
            try await wait { !music.playing }
            guard music.queue.current?.id == first, music.issue == nil else { throw Failure.order }
            music.start([tracks[0], tracks[1], tracks[0], tracks[2]], at: 2, collection: nil)
            try await wait { music.playing && music.elapsed > 0.4 }
            music.perform(.pause)
            music.perform(.scrub, seconds: 1.4)
            let duplicate = music.queue.current!.id
            music.relinquish()
            probe.video.choice = "Fictional channel"
            guard !music.visible, !music.playing else { throw Failure.handoff }
            await music.suspend()
            guard music.queue.order.isEmpty, probe.engine?.items().isEmpty == true else { throw Failure.restore }
            let restored = await probe.session()
            guard restored.queue.current?.id == duplicate, restored.queue.index == 2, !restored.playing,
                  restored.elapsed == 1.4, !restored.loading, !restored.storageIssue else { throw Failure.restore }
            restored.perform(.play)
            try await wait { restored.playing && restored.elapsed > 1.5 }
            guard probe.video.choice == nil, restored.queue.current?.id == duplicate else { throw Failure.handoff }
            await restored.suspend()
            print("Repeat, clear, rapid commands and a paused second occurrence survived handoff and relaunch.")
            return
        }
        await music.suspend()
    }

    static func main() async throws {
        #if KATER_DOWNLOAD_PROBE
        try await checkDownloads()
        #else
        for mode in ["revoked", "progressive", "cold", "warm", "partial", "lossless", "native-alac",
                     "high-rate", "wav", "alac", "late", "failure"] { try await run(mode) }
        #endif
    }
}
