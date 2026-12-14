#if os(macOS)
    import AppKit
    import MediaCore
    import MPVPlayback
    import SwiftUI
    import Testing

    @Test(.enabled(if: ProcessInfo.processInfo.environment["PLAYER_FIXTURES"] == "1"))
    @MainActor func mpvLiveTransport() async throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        app.finishLaunching()
        let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 680, height: 384),
            styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let base = "http://127.0.0.1:18791"
        for path in ["/hd/2.ts", "/hd/4.ts", "/cases/unmarked.ts", "/cases/burst.ts"] {
            let start = ContinuousClock.now
            let session = try MPVSession(muted: true, liveURL: URL(string: base + path)!, extendedWindow: false)
            defer { session.stop() }
            window.contentView = NSHostingView(rootView: session.surface().frame(width: 680, height: 384))
            window.orderBack(nil)
            window.displayIfNeeded()
            try await session.openLive()
            print(path, "frame", start.duration(to: .now), session.audioCodec ?? "no audio", session.hardwareDecoder ?? "no hw")
            #expect(session.paused && session.hasFrame)
            session.play()
            let position = session.position
            let advance: Double = path == "/cases/burst.ts" ? 19 : 1
            let deadline = ContinuousClock.now + .seconds(advance + 4)
            while session.position < position + advance, ContinuousClock.now < deadline, !session.failed {
                if let issue = session.liveIssue { throw issue }
                try await Task.sleep(for: .milliseconds(50))
            }
            session.pause()
            #expect(session.position >= position + advance && !session.failed)
            #expect(session.audioCodec != nil)
            session.stop()
            await session.waitForClose()
            try await Task.sleep(for: .milliseconds(300))
        }
    }
#endif
