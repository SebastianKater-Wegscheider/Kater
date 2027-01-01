#if os(macOS)
    import AppKit
    import MediaCore
    @testable import MPVPlayback
    import SwiftUI
    import Testing

    @MainActor @Test func sidecarNumberingCannotSelectTheNextLanguage() {
        func offset(_ index: Int, _ preceding: Int, _ ordinal: Int, _ ids: [Int?]) -> Int? {
            MPVSession.localTrackIndex(selected: index, sidecars: preceding, ordinal: ordinal,
                                       embeddedCount: 2, fileIndices: ids)
        }
        // The raw server ID for the first track collides with the second
        // demuxer ID. A language check alone cannot distinguish commentary.
        #expect(offset(2, 1, 0, [1, 2]) == 0)
        #expect(offset(4, 3, 0, [1, 2]) == 0)
        #expect(offset(5, 3, 1, [1, 2]) == 1)
        #expect(offset(5, 3, 1, [nil, nil]) == 1)
        #expect(offset(4, 3, 0, [2]) == nil)
        #expect(offset(7, 0, 1, [3, 7]) == 1)
    }

    // Exercise a real surface against the isolated server without playback reports.
    @MainActor private func verifyOriginal(_ client: Jellyfin, film: Film) async throws {
        let ticket = try await client.prepare(
            film, audio: 1, captions: 3, policy: .directOnly, enableMPV: true)
        try #require(ticket.direct && ticket.engine == .mpv)
        try #require(ticket.url.pathExtension == "mkv")
        try #require(ticket.url.query?.contains("static=true") == true)
        let session = try MPVSession(muted: true, ticket: ticket)
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        app.finishLaunching()
        let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 680, height: 384),
            styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: session.surface().frame(width: 680, height: 384))
        window.orderBack(nil)
        window.displayIfNeeded()
        defer { session.stop(); window.close() }

        let start = 1122.0
        try await session.open(ticket, at: start)
        #expect(session.paused && session.hasFrame)
        #expect(abs(session.position - start) < 1)
        #expect(session.selectSubtitle(ticket))
        #expect(session.selectedAudioIndex == 1)
        #expect(session.audioCodec == "aac")
        let subtitleDeadline = ContinuousClock.now + .seconds(5)
        while session.text != "Back at the lake", ContinuousClock.now < subtitleDeadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(session.text == "Back at the lake")
        let next = ticket.selecting(audio: 2, captions: -1)
        try await session.selectAudio(next)
        #expect(session.selectedAudioIndex == 2)
        #expect(session.selectSubtitle(next))
        #expect(session.text == nil)
        #expect(session.paused)
        let result = try await session.seek(to: 1132)
        #expect(abs(result - 1132) < 1)
        let before = session.position
        session.play()
        let deadline = ContinuousClock.now + .seconds(10)
        while session.position < before + 1, ContinuousClock.now < deadline, !session.failed {
            try await Task.sleep(for: .milliseconds(50))
        }
        session.pause()
        #expect(session.position >= before + 1 && !session.failed)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["PLAYER_FIXTURES"] == "1"))
    @MainActor func mpvLocalMKV() async throws {
        let password = try String(contentsOfFile: ".local/jf/test-password", encoding: .utf8)
        let input = try Account(source: .jellyfin, address: "http://127.0.0.1:18792", username: "Fixture", secret: password)
        let server = Jellyfin(try await Jellyfin(input).login())
        do {
            let library = try await server.library()
            let episode = try #require(library.films.first(where: { $0.episode == "S1 E1" }))
            try await verifyOriginal(server, film: episode)
        } catch {
            try? await server.logout()
            throw error
        }
        try? await server.logout()
    }
#endif
