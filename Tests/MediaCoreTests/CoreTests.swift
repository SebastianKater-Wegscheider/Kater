import AVFoundation
import Foundation
import Testing

@testable import MediaCore

@Test func invalidAddresses() {
    for input in ["file:///etc/hosts", "http://user:pass@example.com", "https:", "server"] {
        #expect(throws: PlaybackIssue.self) { try HTTP.address(input) }
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["PLAYER_FIXTURES"] == "1"))
@MainActor func jellyfinRoundTrip() async throws {
    let password = try String(contentsOfFile: ".local/jf/test-password", encoding: .utf8)
    func signIn() async throws -> Jellyfin {
        let input = try Account(
            source: .jellyfin, address: "http://127.0.0.1:18792", username: "Fixture", secret: password)
        let authentication: any ServerAuthentication = Jellyfin(input)
        return Jellyfin(try await authentication.login())
    }
    let one = try await signIn()
    let two = try await signIn()
    let provider: any CatalogueProvider = one
    let library = try await provider.library()
    #expect(library.films.count == 4)
    let film = try #require(library.films.first { $0.series == nil })
    let playback: any FilmPlayback = one
    let movie = try await playback.prepare(film, audio: nil, captions: nil, requireStream: false,
        policy: .directOnly, maxBitrate: nil, mediaSource: nil, preferredSource: nil, enableMPV: false, forcedOnly: false, preferences: nil)
    await #expect(throws: PlaybackIssue.rejected) { try await two.prepare(film) }
    #expect(movie.direct)
    let scenes = try await one.scenes(for: movie)
    #expect(scenes.source == movie.mediaSource)
    let item = try #require(library.films.first { $0.episode == "S1 E1" })
    await #expect(throws: PlaybackIssue.directRequired) { try await one.prepare(item, policy: .directOnly) }
    let episode = try await one.prepare(item, audio: 1, captions: 3)
    #expect(episode.route == .remux)
    #expect(episode.method == "DirectStream")
    #expect(episode.audio.count == 2)
    #expect(episode.captions.first?.Language == "eng")
    let cues = try await one.subtitles(episode)
    #expect(cues.text(at: 1122) == "Back at the lake")
    for ticket in [movie, episode] {
        let playerItem = AVPlayerItem(url: ticket.url)
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: nil)
        playerItem.add(output)
        let player = AVPlayer(playerItem: playerItem)
        player.isMuted = true
        player.play()
        let start = ContinuousClock.now
        var decoded = false
        while start.duration(to: .now) < .seconds(15), playerItem.status != .failed {
            if output.hasNewPixelBuffer(forItemTime: playerItem.currentTime()),
                output.copyPixelBuffer(forItemTime: playerItem.currentTime(), itemTimeForDisplay: nil) != nil
            {
                decoded = true
                break
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        player.pause()
        player.replaceCurrentItem(with: nil)
        #expect(decoded)
    }
    for (a, b, seconds, selected) in [(one, two, 1137.0, 2), (two, one, 1122.0, 1)] {
        let own = try await a.library()
        let episode = try #require(own.films.first(where: { $0.itemID == item.itemID }))
        let ticket = try await a.prepare(episode, audio: selected, captions: 3)
        try await a.report(.play, ticket: ticket, seconds: seconds - 10, paused: false)
        try await a.report(.progress, ticket: ticket, seconds: seconds, paused: true)
        try await a.report(.stop, ticket: ticket, seconds: seconds, paused: true)
        let reporter: any ProgressServer = a
        let actual = try await reporter.watchState(ticket.item.itemID)
        #expect(abs(actual.seconds - seconds) <= 2)
        let other = try await b.library()
        let resume = try #require(other.films.first { $0.itemID == item.itemID })
        #expect(other.resumeIDs.contains(resume.id))
        #expect(abs(resume.position - seconds) <= 2)
        let pick = try await b.prepare(resume)
        #expect(pick.audioIndex == selected)
        #expect(pick.captionIndex == 3)
    }
    try await one.logout()
    try await two.logout()
}

@Test func playlistHandlesCommasAndRelativePaths() throws {
    let source = try Account(source: .playlist, address: "https://example.org/tv/list.m3u")
    let body = """
        #EXTM3U url-tvg="https://example.org/guide.xml"
        #EXTINF:-1 tvg-id="a" group-title="News, Local",News, West
        ../live/first.ts
        #EXTINF:-1,Unsafe
        file:///private/video
        #EXTINF:-1 tvg-name="Fallback",
        #EXTGRP:Sports
        https://example.org/second.m3u8
        """
    let list = try IPTV(source).parse(Data(body.utf8))
    #expect(list.guide?.lastPathComponent == "guide.xml")
    #expect(list.channels.map(\.name) == ["News, West", "Fallback"])
    #expect(list.channels.map(\.group) == ["News, Local", "Sports"])
    #expect(list.channels.first?.url.absoluteString == "https://example.org/live/first.ts")
    let second = try Account(source: .playlist, address: source.address.absoluteString)
    let other = try IPTV(second).parse(Data(body.utf8))
    #expect(list.channels.first?.id != other.channels.first?.id)
}

@Test func playlistPreservesIdentityAndQuotedValues() throws {
    let account = try Account(source: .playlist, address: "https://example.invalid/list.m3u")
    let rows = [
        "\u{FEFF}#EXTM3U URL-TVG=\"guide.xml,second.xml\"",
        "#EXTINF:-1 TVG-ID=\"n\" tvg-name=\"News\" group-title=\"Local, East\" tvg-logo=\"image.png\",News, West",
        "live/news.ts?token=fixture",
        "#EXTINF:-1 tvg-name=\"Café\",",
        "live/cafe.ts",
    ]
    let playlist = try IPTV(account).parse(Data(rows.joined(separator: "\r\n").utf8))
    #expect(playlist.guide?.lastPathComponent == "guide.xml")
    #expect(playlist.channels.map(\.name) == ["News, West", "Café"])
    let first = try #require(playlist.channels.first)
    #expect(first.id == account.mediaID("07bf21fff0ee1af00728964639d7037d"))
    #expect(first.logo?.lastPathComponent == "image.png")
    #expect(playlist.channels.last?.logo == nil)
    #expect(lowercaseHex(UInt8.min...UInt8.max) == (0...255).map { String(format: "%02x", $0) }.joined())
}

@Test func cancelledPlaylistImportDoesNotPublishChannels() async throws {
    let account = try Account(source: .playlist, address: "https://example.invalid/list.m3u")
    let task = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try IPTV(account).parse(Data("#EXTINF:-1,Channel\n/live.ts".utf8))
    }
    await #expect(throws: CancellationError.self) { try await task.value }
}

@Test func guideHonoursOffsetsAndBoundaries() throws {
    let now = try #require(ISO8601DateFormatter().date(from: "2026-03-29T01:00:00Z"))
    let xml = """
        <tv>
        <programme channel="a" start="20260329050000 +0300" stop="20260329060000 +0300"><title>Next</title></programme>
        <programme channel="a" start="20260329030000 +0200" stop="20260329040000 +0200"><title>Now &amp; then</title></programme>
        <programme channel="a" start="20260329010000 +0100" stop="20260329020000 +0100"><title>Before</title></programme>
        </tv>
        """
    let schedule = try Guide.read(Data(xml.utf8), ids: ["a"], now: now)
    #expect(schedule["a"]?.map(\.title) == ["Now & then", "Next"])
    #expect(schedule["a"]?.first?.start == now)
    #expect(schedule["a"]?.last?.start == now.addingTimeInterval(3600))
}

@Test func cachedStreamsAreEncrypted() throws {
    var shelf = Shelf()
    let url = try HTTP.address("https://example.org/list?key=private-marker")
    shelf.channels = [Channel(id: "0", name: "One", group: "", guideID: "", url: url)]
    let key = Data(repeating: 42, count: 32)
    let encrypted = try Vault.seal(shelf, key: key)
    #expect(encrypted.range(of: Data("private-marker".utf8)) == nil)
    #expect(try Vault.open(encrypted, key: key).channels.first?.url == url)
    #expect(throws: (any Error).self) { try Vault.open(encrypted, key: Data(repeating: 0, count: 32)) }
}

@Test func malformedTransportIsRejected() {
    var ts = TransportStream()
    #expect(throws: PlaybackIssue.self) { try ts.append(Data(repeating: 0x11, count: 1600)) }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["PLAYER_FIXTURES"] == "1"))
func liveCatalogues() async throws {
    let base = "http://127.0.0.1:18791"
    let source = try Account(source: .playlist, address: base + "/channels.m3u")
    let playlist = try await IPTV(source).load()
    #expect(playlist.channels.count == 3)
    #expect(playlist.channels.first?.current(at: .now) != nil)
    #expect(playlist.channels.last?.current(at: .now) == nil)
    #expect(playlist.channels.allSatisfy { $0.catchUp == nil })
    let replaySource = try Account(source: .playlist, address: base + "/catch-up.m3u")
    let lineup = try await IPTV(replaySource).load()
    let field = try #require(lineup.channels.first { $0.name == "Field One" })
    let previous = try #require(field.programmes.first { $0.title == "First whistle" })
    #expect(previous.end <= .now)
    let replay = try #require(field.replay(previous))
    #expect(replay.id == field.id)
    #expect(replay.url.query == "start=\(Int(previous.start.timeIntervalSince1970))&length=3600")
    let xtream = try Account(source: .xtream, address: base, username: "demo", secret: "demo")
    let second = try await IPTV(xtream).load()
    #expect(second.channels.map(\.name) == playlist.channels.map(\.name))
    #expect(second.channels.first?.url.pathExtension == "ts")
    let station = try #require(second.channels.first)
    let provider = IPTV(xtream)
    let alternative = try #require(provider.hlsAlternative(for: station, formats: ["ts", "m3u8"]))
    #expect(alternative.id == station.id && alternative.programmes == station.programmes)
    #expect(alternative.url.pathExtension == "m3u8")
    #expect(provider.hlsAlternative(for: alternative, formats: ["ts", "m3u8"]) == nil)
    #expect(provider.hlsAlternative(for: station, formats: ["ts"]) == nil)
    #expect(IPTV(source).hlsAlternative(for: station, formats: ["m3u8"]) == nil)
    let hls = try Account(source: .xtream, address: base, username: "hls", secret: "demo")
    let direct = try await IPTV(hls).load()
    #expect(direct.channels.first?.url.pathExtension == "m3u8")
    let bad = try Account(source: .playlist, address: base + "/channels.m3u", guide: base + "/missing")
    let missing = try await IPTV(bad).load()
    #expect(missing.guideFailed)
    #expect(missing.channels.count == 3)
    let relay = LiveRelay()
    do {
        _ = try await relay.start(url: HTTP.address(base + "/busy"))
        Issue.record("Expected a busy response")
    } catch PlaybackIssue.busy {}
    await relay.stop()
}

@Test func webVTTAfterASeek() {
    let captions = Captions(
        vtt: """
            WEBVTT

            1
            00:01.000 --> 00:03.200 align:center
            <i>Near</i> &amp; far

            00:00:02.500 --> 00:00:04.000
            Behind us
            """)
    #expect(captions.text(at: 2.6) == "Near & far\nBehind us")
    #expect(captions.text(at: 4) == nil)
    #expect(captions.text(at: 1) == "Near & far")
    #expect(captions.text(at: 3.2) == "Behind us")
}

@Test func transportDetection() throws {
    let source = try Account(source: .playlist, address: "https://example.org/list")
    let content = """
        #EXTM3U
        #EXTINF:-1,One
        https://example.org/proxy/ts/stream/a
        #EXTINF:-1,Two
        https://example.org/proxy/hls/stream/b
        #EXTINF:-1,Three
        https://example.org/get?id=42&output=ts
        """
    let playlist = try IPTV(source).parse(Data(content.utf8))
    #expect(playlist.channels.map(\.requiresRelay) == [true, false, true])
}

#if os(macOS)
    @Test(.enabled(if: ProcessInfo.processInfo.environment["PLAYER_FIXTURES"] == "1"
        || ProcessInfo.processInfo.environment["PLAYER_STORAGE_FIXTURES"] == "1"))
    func keychainLifecycle() async throws {
        let service = "cloud.kater.player.test-" + UUID().uuidString
        let vault = Vault(service: service)
        let file = URL.applicationSupportDirectory.appending(component: service)
        let account = try Account(source: .playlist, address: "https://example.org/playlist?token=synthetic")
        var shelf = Shelf()
        shelf.favourites.insert("synthetic-station")
        do {
            try await vault.save(account, shelf: shelf)
            let restored = try await Vault(service: service).restore(.playlist)
            #expect(restored?.0.id == account.id)
            #expect(restored?.1.favourites.contains("synthetic-station") == true)
            let other = try Account(source: .playlist, address: "https://example.org/other")
            try await vault.save(other, shelf: Shelf(), replacing: account.id)
            #expect(!FileManager.default.fileExists(atPath: file.appending(component: account.id.uuidString).path()))
            let updated = try await vault.restore(.playlist)
            #expect(updated?.0.id == other.id)
            #expect(updated?.1.favourites.isEmpty == true)
            try await vault.remove(.playlist)
            let gone = try await vault.restore(.playlist)
            #expect(gone == nil)
            #expect(!FileManager.default.fileExists(atPath: file.appending(component: other.id.uuidString).path()))
        } catch {
            try? await vault.remove(.playlist)
            throw error
        }
        try? FileManager.default.removeItem(at: file)
    }
#endif

@Test func compressedGuide() throws {
    let xml = Data(#"<tv><channel id="station"/></tv>"#.utf8)
    let compressed = try #require(
        Data(base64Encoded: "H4sIAAAAAAAC/7MpKbOzSc5IzMtLzVHITLFVKi5JLMnMz1PSt7PRB8oBANT36pQgAAAA"))
    #expect(try Guide.uncompressed(compressed) == xml)
    #expect(try Guide.uncompressed(xml) == xml)
    #expect(throws: PlaybackIssue.self) { try Guide.uncompressed(compressed, limit: 3) }
    #expect(throws: PlaybackIssue.self) { try Guide.uncompressed(compressed.dropLast()) }
}

@Test func filteredChannelOrder() throws {
    let source = try Account(source: .playlist, address: "https://example.org/list")
    let playlist = try IPTV(source).parse(Data("#EXTINF:-1,A\na.ts\n#EXTINF:-1,B\nb.ts\n#EXTINF:-1,C\nc.ts".utf8))
    let channels = playlist.channels
    try #require(channels.count == 3)
    let choices = ChannelOrder([channels[0], channels[2]])
    #expect(choices.neighbour(of: channels[0].id, forward: true) == channels[2].id)
    #expect(choices.neighbour(of: channels[2].id, forward: true) == channels[0].id)
    #expect(choices.neighbour(of: channels[0].id, forward: false) == channels[2].id)
    #expect(choices.neighbour(of: channels[1].id, forward: true) == nil)
    #expect(!ChannelOrder([channels[0]]).canStep)
}

@Test func languageMatchingAcrossEpisodes() throws {
    func track(_ index: Int, _ type: String, _ language: String, forced: Bool = false, original: Bool = false) -> Track
    {
        Track(
            Index: index, Type: type, Language: language, DisplayTitle: nil,
            IsOriginal: original, IsForced: forced, IsDefault: nil, IsHearingImpaired: nil, IsTextSubtitleStream: true)
    }
    let marked = TrackPreference(audio: track(1, "Audio", "ger", original: true), subtitle: nil)
    let reordered = marked.resolve(
        audio: [track(1, "Audio", "eng", original: true), track(3, "Audio", "de-DE")], captions: [])
    #expect(reordered.audio == 3)
    #expect(!reordered.missing)
    let forcedGerman = track(4, "Audio", "de", forced: true)
    let forcedPreference = TrackPreference(audio: forcedGerman, subtitle: nil)
    let normalGerman = track(7, "Audio", "deu")
    let defaultEnglish = track(1, "Audio", "eng", original: true)
    let forcedOnly = marked.resolve(audio: [defaultEnglish, forcedGerman], captions: [])
    #expect(forcedOnly.audio == 4 && !forcedOnly.missing)
    #expect(forcedPreference.resolve(audio: [defaultEnglish, normalGerman], captions: []).audio == 7)
    #expect(forcedPreference.resolve(audio: [normalGerman, forcedGerman], captions: []).audio == 4)
    #expect(marked.resolve(audio: [forcedGerman, normalGerman], captions: []).audio == 7)
    #expect(marked.resolve(audio: [defaultEnglish], captions: []).missing)
    #expect(Track.languageCode("und") == nil)
    #expect(Track.languageCode("ger") == Track.languageCode("deu"))
    #expect(Track.languageCode("eng") != Track.languageCode("ger"))
    let german = track(1, "Audio", "deu")
    let english = track(2, "Subtitle", "eng")
    let preference = TrackPreference(audio: german, subtitle: english)
    let match = preference.resolve(
        audio: [track(1, "Audio", "eng"), track(7, "Audio", "de")],
        captions: [track(2, "Subtitle", "en", forced: true), track(4, "Subtitle", "en")])
    #expect(match.audio == 7)
    #expect(match.captions == 4)
    #expect(!match.missing)
    let unavailable = preference.resolve(audio: [german], captions: [track(2, "Subtitle", "eng", forced: true)])
    #expect(unavailable.captions == nil)
    #expect(unavailable.missing)
    let off = TrackPreference(audio: german, subtitle: nil)
    #expect(off.resolve(audio: [german], captions: [english]).captions == -1)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["PLAYER_FIXTURES"] == "1"))
func relayPreservesCompressedTracksAndTimestamps() throws {
    // Match the exact H.264 and AAC TS packets, including every PES timestamp.
    let folder = URL(fileURLWithPath: ".local/media", isDirectory: true)
    var input = Data()
    for i in 0..<4 { input.append(try Data(contentsOf: folder.appending(component: "test\(i).ts"))) }
    var relay = TransportStream()
    var offset = 0
    while offset < input.count {
        let end = min(offset + 1021, input.count)
        try relay.append(input[offset..<end])
        offset = end
    }
    try #require(relay.segments.count >= 5)
    let pieces = relay.segments.reduce(into: Data()) { $0.append($1.bytes) }
    func pes(_ data: Data, pid: Int) -> Data {
        var result = Data()
        for i in stride(from: 0, to: data.count - 187, by: 188) {
            if Int(data[i + 1] & 31) << 8 | Int(data[i + 2]) == pid { result.append(data[i..<(i + 188)]) }
        }
        return result
    }
    for pid in [0x100, 0x101] {
        let original = pes(input, pid: pid)
        let sliced = pes(pieces, pid: pid)
        #expect(sliced.count > 1880)
        #expect(original.range(of: sliced) != nil)
    }
    for i in 4..<12 {
        try relay.append(Data(contentsOf: folder.appending(component: "test\(i).ts")))
    }
    #expect(relay.segments.count <= 8)
    #expect((relay.segments.first?.sequence ?? 0) > 0)
    #expect(relay.segments.allSatisfy { abs(1 - $0.duration) < 0.01 })
}
