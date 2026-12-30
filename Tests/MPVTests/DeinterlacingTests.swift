#if os(macOS)
    import AppKit
    import MediaCore
    import MPVPlayback
    import MPVUI
    import SwiftUI
    import Testing
    import VideoToolbox

    @MainActor private func renderer(in view: NSView) -> MPVPlatformVideoPlayer? {
        if let surface = view as? MPVPlatformVideoPlayer { return surface }
        for child in view.subviews {
            if let surface = renderer(in: child) { return surface }
        }
        return nil
    }

    // Run with scripts/check-deinterlacing.py. Use the actual player attached to
    // Kater's offscreen surface, including its hardware and live cache policies.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["KATER_CADENCE_FOLDER"] != nil))
    @MainActor func mpvFieldCadence() async throws {
        let environment = ProcessInfo.processInfo.environment
        let folder = try #require(environment["KATER_CADENCE_FOLDER"])
        let port = try #require(environment["KATER_CADENCE_PORT"])
        let library = try await FileLibrary(opening: URL(filePath: folder))
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        app.finishLaunching()
        let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 680, height: 384),
            styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }

        let samples: [(String, Double)] = [("480i", 60000.0 / 1001), ("576i", 50), ("1080i", 60000.0 / 1001),
            ("avc1080i", 50), ("720p", 50)]
        for (name, fps) in samples {
            let video = try #require(library.index.videos.first { $0.path == "\(name).ts" })
            let file = try await library.open(video)
            let ticket = try await file.ticket(enableMPV: true).usingMPV()
            let url = try #require(URL(string: "http://127.0.0.1:\(port)/\(name).ts"))
            for live in [false, true] {
                let session = try live ? MPVSession(muted: true, liveURL: url, extendedWindow: false)
                    : MPVSession(muted: true, ticket: ticket)
                defer { session.stop(); window.contentView = nil }
                let view = NSHostingView(rootView: session.surface().frame(width: 680, height: 384))
                window.contentView = view
                window.orderBack(nil)
                window.displayIfNeeded()
                if live { try await session.openLive() }
                else { try await session.open(ticket, at: 0) }
                let player = try #require(renderer(in: view)?.player)
                #expect(player.videoOutput == .sampleBuffer)
                #expect(session.hasFrame && session.paused)
                player.setDiagnosticsEnabled(true)
                session.play()
                let start = session.position
                let deadline = ContinuousClock.now + .seconds(5)
                while ContinuousClock.now < deadline, !session.failed {
                    if session.position > start + 1,
                        let rate = player.playbackDiagnostics.estimatedFilterFramesPerSecond,
                        abs(rate - fps) < 0.4 { break }
                    try await Task.sleep(for: .milliseconds(50))
                }
                let diagnostics = player.playbackDiagnostics
                let interlaced = name.hasSuffix("i")
                let rate = try #require(diagnostics.estimatedFilterFramesPerSecond)
                print(name, live ? "live" : "file", String(format: "%.2f fps", rate), diagnostics.decoder.session)
                #expect(!session.failed && session.position > start + 1)
                #expect(diagnostics.deinterlace.isActive == interlaced)
                #expect(abs(rate - fps) < 0.4)
                if !interlaced, VTIsHardwareDecodeSupported(kCMVideoCodecType_H264) {
                    #expect(diagnostics.deinterlace.requiresSoftwareFrames == false)
                    #expect(session.hardwareDecoder == "videotoolbox")
                    #expect(diagnostics.decoder.videoToolboxSessionUsesHardware == true)
                }
            }
        }
    }
#endif
