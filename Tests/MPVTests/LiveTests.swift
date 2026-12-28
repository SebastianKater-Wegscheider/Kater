#if os(macOS)
    import AppKit
    import MediaCore
    import MPVPlayback
    import MPVUI
    import SwiftUI
    import Testing
    import VideoToolbox

    @MainActor private func makeLiveWindow() -> NSWindow {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        app.finishLaunching()
        let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 680, height: 384),
            styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        return window
    }

    @MainActor private func usesHardware(in view: NSView) -> Bool? {
        if let surface = view as? MPVPlatformVideoPlayer {
            return surface.player.playbackDiagnostics.decoder.videoToolboxSessionUsesHardware
        }
        for child in view.subviews {
            if let value = usesHardware(in: child) { return value }
        }
        return nil
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["KATER_LIVE_RECOVERY_PORT"] != nil))
    @MainActor func mpvLiveDecoderRecovery() async throws {
        let port = try #require(ProcessInfo.processInfo.environment["KATER_LIVE_RECOVERY_PORT"])
        let window = makeLiveWindow()
        defer { window.close() }
        for path in ["interlaced", "join", "early", "stall", "progressive"] {
            let url = try #require(URL(string: "http://127.0.0.1:\(port)/\(path).ts"))
            let session = try MPVSession(muted: true, liveURL: url, extendedWindow: false)
            defer { session.stop(); window.contentView = nil }
            let view = NSHostingView(rootView: session.surface().frame(width: 680, height: 384))
            window.contentView = view
            window.orderBack(nil)
            window.displayIfNeeded()
            if path == "stall" {
                do {
                    try await session.openLive()
                    Issue.record("A partial header cannot start playback")
                } catch PlaybackIssue.startupTimeout {}
            } else {
                let start = ContinuousClock.now
                try await session.openLive()
                #expect(session.paused && session.hasFrame)
                session.play()
                // The first timestamp on a midstream join can jump several seconds.
                var previous = session.position
                var progress = 0.0
                let deadline = ContinuousClock.now + .seconds(5)
                while progress < 1, ContinuousClock.now < deadline, !session.failed {
                    try await Task.sleep(for: .milliseconds(50))
                    let current = session.position
                    let step = current - previous
                    if step > 0 && step < 0.5 { progress += step }
                    previous = current
                }
                print(path, "progress", start.duration(to: .now), session.hardwareDecoder ?? "unknown")
                #expect(!session.failed && progress >= 1)
                if path != "interlaced", VTIsHardwareDecodeSupported(kCMVideoCodecType_H264) {
                    #expect(usesHardware(in: view) == true)
                }
            }
            session.stop()
            await session.waitForClose()
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["PLAYER_FIXTURES"] == "1"))
    @MainActor func mpvLiveTransport() async throws {
        let window = makeLiveWindow()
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
            session.setAudioDelay(50)
            session.play()
            let position = session.position
            let advance: Double = path == "/cases/burst.ts" ? 19 : 1
            let deadline = ContinuousClock.now + .seconds(advance + 4)
            var displayed = 0
            var measuredDrift = false
            while session.position < position + advance, ContinuousClock.now < deadline, !session.failed {
                if let issue = session.liveIssue { throw issue }
                displayed = max(displayed, session.liveTiming.frames?.displayed ?? 0)
                measuredDrift = measuredDrift || session.liveTiming.driftMS != nil
                try await Task.sleep(for: .milliseconds(50))
            }
            if path == "/cases/burst.ts" {
                #expect(displayed > 0)
                #expect(measuredDrift)
            }
            session.pause()
            #expect(session.liveTiming.frames == nil)
            #expect(session.liveTiming.automaticMS == 0)
            #expect(session.position >= position + advance && !session.failed)
            #expect(session.audioCodec != nil)
            session.stop()
            await session.waitForClose()
            try await Task.sleep(for: .milliseconds(300))
        }
    }
#endif
