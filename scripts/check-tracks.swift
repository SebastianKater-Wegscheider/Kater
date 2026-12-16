import AVFoundation
import Foundation
import MediaCore

private enum Check: Error {
    case setup, timeout, selection, progress, caption, playlist, decode, wrongAudio, localOnly
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

/// The test server emits one HLS video rendition with in-band audio. Resolve
/// the media in memory. Never pass signed URLs to a process, log or file.
private enum Sample {
    static func fetch(_ url: URL, session: URLSession) async throws -> Data {
        guard url.host() == "127.0.0.1", url.port == 18792, url.scheme == "http" else { throw Check.localOnly }
        let (bytes, response) = try await session.data(from: url)
        try PlaybackIssue.check(response)
        return bytes
    }

    static func segment(_ url: URL, seconds: Double) async throws -> Data {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.timeoutIntervalForResource = 15
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var playlist = url
        for _ in 0..<2 {
            let text = String(decoding: try await fetch(playlist, session: session), as: UTF8.self)
            guard text.hasPrefix("#EXTM3U"), !text.contains("TYPE=AUDIO") else { throw Check.playlist }
            var end = 0.0
            var next: URL?
            var initialization: URL?
            for line in text.split(whereSeparator: \.isNewline) {
                if line.hasPrefix("#EXT-X-MAP:"), let target = line.split(separator: "\"").dropFirst().first {
                    initialization = URL(string: String(target), relativeTo: playlist)?.absoluteURL
                }
                if line.hasPrefix("#EXTINF:"), let length = line.dropFirst(8).split(separator: ",").first,
                    let duration = Double(length)
                {
                    end += duration
                }
                guard !line.hasPrefix("#"), let link = URL(string: String(line), relativeTo: playlist)?.absoluteURL
                else { continue }
                if link.pathExtension == "m3u8" {
                    next = link
                    break
                }
                if end > seconds {
                    let segment = try await fetch(link, session: session)
                    if let initialization { return try await fetch(initialization, session: session) + segment }
                    return segment
                }
            }
            guard let next else { throw Check.playlist }
            playlist = next
        }
        throw Check.playlist
    }

    static func frequency(_ data: Data) async throws -> Int {
        let process = Process()
        let input = Pipe()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = [
            "ffmpeg", "-v", "error", "-nostdin", "-protocol_whitelist", "pipe",
            "-i", "pipe:0", "-map", "0:a:0", "-ac", "1", "-ar", "8000", "-t", "0.75", "-f", "s16le", "pipe:1",
        ]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let sender = Task.detached {
            defer { try? input.fileHandleForWriting.close() }
            try? input.fileHandleForWriting.write(contentsOf: data)
        }
        let bytes = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        await sender.value
        guard process.terminationStatus == 0, bytes.count >= 9600 else { throw Check.decode }
        let samples = bytes.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)[800..<4800]) }
        func energy(_ frequency: Double) -> Double {
            var a = 0.0
            var b = 0.0
            for (index, sample) in samples.enumerated() {
                let angle = Double(index) * 2 * Double.pi * frequency / 8000
                a += Double(sample) * cos(angle)
                b += Double(sample) * sin(angle)
            }
            return hypot(a, b) / Double(samples.count)
        }
        let low = energy(440)
        let high = energy(880)
        guard max(low, high) > 5, max(low, high) > 10 * min(low, high) else { throw Check.decode }
        return low > high ? 440 : 880
    }
}

@main @MainActor
struct CheckTracks {
    static func ready(_ player: Playback) async throws -> Ticket {
        let start = ContinuousClock.now
        while !player.ready {
            if let issue = player.issue { throw issue }
            if start.duration(to: .now) > .seconds(25) { throw Check.timeout }
            try await Task.sleep(for: .milliseconds(20))
        }
        guard let ticket = player.ticket, ticket.route == .remux, player.paused else { throw Check.selection }
        guard abs(player.player.currentTime().seconds - 1122) < 2 else { throw Check.progress }
        return ticket
    }

    static func session(_ library: Library, password: String) async throws -> Playback.Choice {
        let input = try Account(
            source: .jellyfin, address: "http://127.0.0.1:18792", username: "Fixture", secret: password)
        try await library.connect(input, remember: false)
        guard let film = library.films.first(where: { $0.episode == "S1 E1" }),
            let account = library.accounts[.jellyfin]
        else { throw Check.setup }
        return .film(film, account)
    }

    static func seek(_ playback: Playback, steps: [Double], expected: Double, caption: Bool) async throws {
        for step in steps { playback.seek(step) }
        let started = ContinuousClock.now
        while playback.seekPreview != nil {
            if let error = playback.issue { throw error }
            guard started.duration(to: .now) < .seconds(15) else { throw Check.timeout }
            try await Task.sleep(for: .milliseconds(50))
        }
        let actual = playback.player.currentTime().seconds
        guard abs(actual - expected) < 0.5, playback.paused else { throw Check.progress }
        guard (playback.displayedCaption != nil) == caption else { throw Check.caption }
    }

    static func main() async {
        UserDefaults.standard.register(defaults: [ViewingPreferences.replayCaptions: true])
        let a = Library()
        let b = Library()
        let source = Playback()
        let destination = Playback()
        source.player.isMuted = true
        destination.player.isMuted = true
        source.history = { _ in a.history }
        destination.history = { _ in b.history }
        do {
            let password = try String(contentsOfFile: ".local/jf/test-password", encoding: .utf8)
            let first = try await session(a, password: password)
            let second = try await session(b, password: password)
            for (from, to, start, resume, audio, captions, hz) in [
                (source, destination, first, second, 2, 3, 880), (destination, source, second, first, 1, -1, 440),
            ] {
                from.play(
                    start, audio: audio == 1 ? 2 : 1, captions: captions == 3 ? -1 : 3, at: 1122, startPaused: true)
                _ = try await ready(from)
                from.changeTracks(audio: audio, captions: captions)
                let changed = try await ready(from)
                guard changed.audioIndex == audio, changed.captionIndex == captions else { throw Check.selection }
                // Close immediately, before the next ten-second progress report.
                await from.finish()
                to.play(resume, startPaused: true)
                let ticket = try await ready(to)
                guard ticket.audioIndex == audio, ticket.captionIndex == captions else { throw Check.selection }
                let cue = captions == 3 ? "Back at the lake" : nil
                let start = ContinuousClock.now
                while to.displayedCaption != cue {
                    guard start.duration(to: .now) < .seconds(5) else { throw Check.caption }
                    try await Task.sleep(for: .milliseconds(50))
                }
                let item = to.player.currentItem
                to.changeTracks(audio: audio, captions: captions == 3 ? -1 : 3)
                to.changeTracks(audio: audio, captions: captions)
                guard to.player.currentItem === item, to.ready, to.ticket?.session == ticket.session else {
                    throw Check.selection
                }
                if audio == 2, case .film(var fresh, let account) = resume {
                    fresh.position = 0
                    let initial = try await Jellyfin(account).prepare(fresh)
                    guard initial.audioIndex == 1, initial.audio.first(where: { $0.id == 1 })?.IsOriginal == true
                    else { throw Check.selection }
                    print("A fresh start prefers the marked original audio")
                }
                let data = try await Sample.segment(ticket.url, seconds: 1122)
                let measured = try await Sample.frequency(data)
                print(
                    "Resumed at", to.player.currentTime().seconds, "seconds, expected", hz, "Hz, measured", measured,
                    "Hz, captions", cue == nil ? "off" : "on")
                guard measured == hz else { throw Check.wrongAudio }
                if captions == 3 {
                    try await seek(to, steps: [10, 10], expected: 1142, caption: false)
                    try await seek(to, steps: [-10, -10], expected: 1122, caption: true)
                    let afterSeek = try await Sample.segment(ticket.url, seconds: 1142)
                    guard try await Sample.frequency(afterSeek) == hz else { throw Check.wrongAudio }
                    print("Decoded the same", hz, "Hz track at 19:02 after seeking")
                    print("Rapid seeks reached 19:02 and returned to 18:42 with captions while paused")
                } else {
                    try await seek(to, steps: [10], expected: 1132, caption: false)
                    to.seek(-10)
                    let start = ContinuousClock.now
                    while to.seekPreview != nil || to.displayedCaption != "Back at the lake" {
                        guard start.duration(to: .now) < .seconds(15) else { throw Check.caption }
                        try await Task.sleep(for: .milliseconds(50))
                    }
                    guard to.ticket?.captionIndex == -1, to.captions == nil, to.player.currentItem === item else {
                        throw Check.selection
                    }
                    try await seek(to, steps: [10], expected: 1132, caption: false)
                    print("Replay briefly showed text with subtitles still off on the same player item")
                }
                await to.finish()
            }
            await a.endTemporarySessions()
            await b.endTemporarySessions()
        } catch {
            await source.finish()
            await destination.finish()
            await a.endTemporarySessions()
            await b.endTemporarySessions()
            if let error = error as? Check {
                print("Failed", error)
            } else if let error = error as? PlaybackIssue {
                print("Failed", error.localizedDescription)
            } else {
                print("Failed", type(of: error))
            }
            exit(1)
        }
    }
}
