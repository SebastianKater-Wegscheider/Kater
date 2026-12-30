#if os(macOS)
    import AppKit
    @testable import MediaCore
    import MPVPlayback
    import SwiftUI
    import Testing

    @Test(.enabled(if: ProcessInfo.processInfo.environment["KATER_RECORDINGS"] != nil))
    @MainActor func mpvServerRecordings() async throws {
        let path = try #require(ProcessInfo.processInfo.environment["KATER_RECORDINGS"])
        let source = try LocalFileSource(root: URL(fileURLWithPath: path))
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        app.finishLaunching()
        let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 640, height: 360),
            styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }

        let item = Film(id: "film", itemID: "film", title: "Test", series: nil, seriesID: nil, episode: nil,
                        overview: "", position: 0, duration: 8, imageID: nil, year: nil)
        let client = Jellyfin(try Account(source: .jellyfin, address: "https://example.invalid"))
        for (file, video, audio) in [
            ("reel.avi", "mpeg4", "mp3"), ("motion.avi", "mjpeg", "pcm_s16le"),
            ("broadcast.ts", "mpeg2video", "mp2"), ("camera.m2ts", "h264", "ac3"),
            ("disc.m2ts", "h264", "pcm_bluray"), ("film.mpg", "mpeg1video", "mp2"),
            ("segment.vob", "mpeg2video", "pcm_dvd"),
        ] {
            let ext = (file as NSString).pathExtension
            let data = Data("""
            {"MediaSources":[{"Id":"test","Container":"\(ext)","SupportsDirectPlay":true,"MediaStreams":[
                {"Index":0,"Type":"Video","Codec":"\(video)"},{"Index":1,"Type":"Audio","Codec":"\(audio)"}]}]}
            """.utf8)
            var ticket = try client.resolve(item, response: data, audio: 1, policy: .directOnly, enableMPV: true)
            try #require(ticket.engine == .mpv && ticket.direct && ticket.url.pathExtension == ext)
            let relay = FileRelay()
            let size = try #require(try await source.info(file).size)
            ticket.url = try await relay.start(source: source, path: file, size: size)
            ticket.lease = FileAccess(streaming: ticket.url, relay: relay)
            let session = try MPVSession(muted: true, ticket: ticket)
            defer { session.stop() }
            window.contentView = NSHostingView(rootView: session.surface().frame(width: 640, height: 360))
            window.orderBack(nil)
            window.displayIfNeeded()
            let start = ContinuousClock.now
            print("Opening", file)
            try await session.open(ticket, at: 0)
            print(file, "frame", start.duration(to: .now), session.audioCodec ?? "none", session.hardwareDecoder ?? "software")
            #expect(session.paused && session.hasFrame && session.audioCodec == audio)
            #expect(session.selectedAudioIndex == 1)
            let actual = try await session.seek(to: 3)
            #expect(abs(actual - 3) < 1)
            session.play()
            let deadline = ContinuousClock.now + .seconds(5)
            while session.position < actual + 0.6 && !session.failed && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(50))
            }
            #expect(!session.failed && session.position >= actual + 0.6)
            withExtendedLifetime(ticket) {}
        }
    }
#endif
