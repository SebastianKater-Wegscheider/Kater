import AppKit
import MPVPlayback
import SwiftUI
import Testing

@testable import MediaCore

// An original local MKV. No server, transcoder, credentials or saved preferences.
@Test @MainActor func directMKV() async throws {
    let tracks = try JSONDecoder().decode([Track].self, from: Data("""
        [
          {"Index":1,"Type":"Audio","Codec":"dts","Language":"deu"},
          {"Index":2,"Type":"Audio","Codec":"truehd","Language":"eng"},
          {"Index":3,"Type":"Subtitle","Codec":"subrip","Language":"eng","IsTextSubtitleStream":true}
        ]
        """.utf8))
    let movie = Film(id: "test", itemID: "test", title: "Test", series: nil, seriesID: nil,
        episode: nil, overview: "", position: 0, duration: 16, imageID: nil, year: nil)
    let ticket = Ticket(item: movie, url: URL(fileURLWithPath: "sample.mkv"), session: "", mediaSource: "test",
        route: .direct, audio: Array(tracks.prefix(2)), captions: [tracks[2]], audioIndex: 1, captionIndex: 3,
        engine: .mpv, supportsMPV: true)
    let session = try MPVSession(muted: true, ticket: ticket)
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    app.finishLaunching()
    let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 640, height: 360),
        styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(rootView: session.surface().frame(width: 640, height: 360))
    window.orderBack(nil)
    window.displayIfNeeded()
    defer { session.stop(); window.close() }

    try await session.open(ticket, at: 2)
    try #require(session.hasFrame && session.paused)
    #expect(session.selectedAudioIndex == 1)
    #expect(session.audioCodec == "dts" || session.audioCodec == "dca")
    #expect(session.selectSubtitle(ticket))
    session.play()
    let deadline = ContinuousClock.now + .seconds(5)
    while session.text != "Kater MKV" && ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(50))
    }
    #expect(session.text == "Kater MKV")
    session.pause()
    let changed = ticket.selecting(audio: 2, captions: -1)
    try await session.selectAudio(changed)
    #expect(session.selectSubtitle(changed))
    #expect(session.selectedAudioIndex == 2)
    let result = try await session.seek(to: 9)
    #expect(abs(result - 9) < 1)
    session.play()
    let end = ContinuousClock.now + .seconds(6)
    while session.position < 10 && ContinuousClock.now < end && !session.failed {
        try await Task.sleep(for: .milliseconds(50))
    }
    #expect(session.audioCodec == "truehd")
    #expect(session.position >= 10 && !session.failed)
}
