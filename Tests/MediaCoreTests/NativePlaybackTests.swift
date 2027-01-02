import Foundation
import Testing

@testable import MediaCore

private let movie = Film(
    id: "movie", itemID: "movie", title: "Movie", series: nil, seriesID: nil,
    episode: nil, overview: "", position: 0, duration: 1200, imageID: nil, year: nil)

private func version(
    _ id: String, container: String = "mp4", video: String = "h264", audio: String = "aac",
    language: String = "eng", seconds: Int = 1200, commentary: Bool = false, index: Int = 1
) -> [String: Any] {
    [
        "Id": id, "Name": id, "Container": container, "RunTimeTicks": seconds * 10_000_000,
        "SupportsDirectPlay": container != "mkv", "TranscodingUrl": "/Videos/movie/master.m3u8?AudioCodec=aac",
        "MediaStreams": [
            ["Type": "Video", "Index": 0, "Codec": video],
            ["Type": "Audio", "Index": index, "Language": language, "Codec": audio, "IsCommentary": commentary],
        ],
    ]
}

private func select(
    _ sources: [[String: Any]], policy: TranscodingPolicy = .never, pinned: String? = nil,
    preferred: String? = nil, audio: Int? = nil, requireStream: Bool = false, position: Double = 0,
    enableMPV: Bool = false, limit: Int? = nil
) throws -> Ticket {
    let client = Jellyfin(try Account(source: .jellyfin, address: "https://example.org", secret: "test"))
    let info = try JSONSerialization.data(withJSONObject: ["MediaSources": sources, "PlaySessionId": "session"])
    var title = movie
    title.position = position
    return try client.resolve(
        title, response: info, audio: audio, requireStream: requireStream, policy: policy,
        limit: limit, mediaSource: pinned, preferredSource: preferred, enableMPV: enableMPV)
}

@Test func forcedOnlyUsesSelectedAudioAndRespectsExplicitCaptions() throws {
    let client = Jellyfin(try Account(source: .jellyfin, address: "https://example.invalid"))
    var source = version("cut")
    var streams = try #require(source["MediaStreams"] as? [[String: Any]])
    streams += [
        ["Type": "Audio", "Index": 2, "Language": "fra", "Codec": "aac"],
        ["Type": "Subtitle", "Index": 3, "Language": "fr", "IsForced": false],
        ["Type": "Subtitle", "Index": 4, "Language": "en-US", "IsForced": true],
    ]
    source["MediaStreams"] = streams
    source["DefaultSubtitleStreamIndex"] = 3
    let response = try JSONSerialization.data(withJSONObject: ["MediaSources": [source], "PlaySessionId": "s"])
    #expect(try client.resolve(movie, response: response, forcedOnly: true).captionIndex == 4)
    #expect(try client.resolve(movie, response: response, audio: 2, forcedOnly: true).captionIndex == -1)
    #expect(try client.resolve(movie, response: response, audio: 2, captions: 3, forcedOnly: true).captionIndex == 3)
    #expect(try client.resolve(movie, response: response, captions: -1, forcedOnly: true).captionIndex == -1)
    #expect(try client.resolve(movie, response: response, forcedOnly: true) { _, _ in (2, 3, false) }.captionIndex == 3)
}

@Test func alignDialogueRejectsDriftAndRepetition() {
    func track(_ offsets: [Int], repeated: Bool = false) -> Captions {
        let cues = offsets.enumerated().map { index, offset in
            let start = 10 + index * 6 + offset
            let text = repeated ? "The same dialogue again" : "The next landmark is number \(index)"
            return "00:00:\(start).000 --> 00:00:\(start + 1).000\n\(text)"
        }
        return Captions(vtt: cues.joined(separator: "\n\n"))
    }
    let base = track([0, 0, 0, 0, 0, 0, 0])
    let shifted = track([2, 2, 2, 2, 2, 3, 2])
    #expect(base.alignment(to: shifted) == 2000)
    #expect(shifted.alignment(to: base) == -2000)
    #expect(base.alignment(to: track([0, 0, 1, 2, 3, 4, 5])) == nil)
    #expect(base.alignment(to: track([0, 0, 0])) == nil)
    let duplicate = track([0, 0, 0, 0, 0, 0, 0], repeated: true)
    #expect(duplicate.alignment(to: duplicate) == nil)
}

@Test func surpriseMeHonoursRuntimeGenreAndHistory() throws {
    var filter = SurpriseFilter()
    filter.minutes = 19
    #expect(filter.pick(from: [movie], metadata: [:], excluding: nil) == nil)
    filter.minutes = 20
    #expect(filter.matches(movie, genres: []))
    filter.genre = "Mystery"
    #expect(!filter.matches(movie, genres: ["Documentary"]))
    #expect(filter.matches(movie, genres: ["Mystery"]))
    var watched = movie
    watched.setWatched(true)
    #expect(!filter.matches(watched, genres: ["Mystery"]))
    filter.unwatched = false
    #expect(filter.matches(watched, genres: ["Mystery"]))
    filter.genre = ""
    let other = Film(id: "other", itemID: "2", title: "Short", series: nil, seriesID: nil,
        episode: nil, overview: "", position: 0, duration: 300, imageID: nil, year: nil)
    let single = filter.selection(from: [movie], metadata: [:], excluding: movie.id)
    #expect(single.film?.id == movie.id && !single.hasAlternative)
    let pair = filter.selection(from: [movie, other], metadata: [:], excluding: movie.id)
    #expect(pair.film?.id == other.id && pair.hasAlternative)
    #expect(!filter.selection(from: [], metadata: [:], excluding: nil).hasAlternative)
    var shelf = Shelf()
    shelf.recordViewing(watched)
    let restored = try JSONDecoder().decode(Shelf.self, from: JSONEncoder().encode(shelf))
    #expect(restored.viewingDates?["movie"] != nil && restored.resumeIDs.isEmpty)
    #expect(Shelf().viewingDates == nil)
}

@Test func separateTimingAndSeriesSpeedSurviveRestart() throws {
    func episode(_ series: String, _ id: String) -> Film {
        Film(id: "scope/" + id, itemID: id, title: "Pilot", series: "Series", seriesID: series,
            episode: id, overview: "", position: 0, duration: 1200, imageID: nil, year: nil)
    }
    var shelf = Shelf()
    let ticket = try select([version("cut")]).selecting(audio: 1, captions: 2)
    shelf.setSubtitleDelay(-800, for: ticket)
    shelf.setAudioDelay(250, for: ticket)
    shelf.setSpeed(1.5, for: episode("one", "1"))
    var cold = try JSONDecoder().decode(Shelf.self, from: JSONEncoder().encode(shelf))
    #expect(cold.audioDelay(for: ticket) == 250)
    #expect(cold.subtitleDelay(for: ticket) == -800)
    let otherTrack = ticket.selecting(audio: 3, captions: 4)
    #expect(cold.audioDelay(for: otherTrack) == 250)
    #expect(cold.subtitleDelay(for: otherTrack) == 0)
    #expect(try cold.audioDelay(for: select([version("other")])) == 0)
    #expect(cold.speed(for: episode("one", "2")) == 1.5)
    #expect(cold.speed(for: episode("two", "1")) == 1)
    #expect(cold.speed(for: movie) == 1)
    cold.setSpeed(1, for: episode("one", "2"))
    cold.setAudioDelay(0, for: ticket)
    #expect(cold.seriesSpeeds == nil && cold.audioOffsets == nil)
    #expect(cold.subtitleDelay(for: ticket) == -800)
    cold.setSubtitleDelay(0, for: ticket)
    #expect(cold.subtitleOffsets == nil)
}

@Test func resumeWithoutLocalVersionDoesNotGuessTheCut() throws {
    let standard = version("Cinema", container: "mkv")
    let extended = version("Director's Cut")
    let choices = [standard, extended]
    #expect(try select(choices).mediaSource == "Cinema")
    #expect(throws: VersionChoiceRequired.self) { try select(choices, position: 120) }
    #expect(throws: VersionChoiceRequired.self) { try select([standard], preferred: "deleted", position: 120) }
    #expect(try select(choices, preferred: "Director's Cut", position: 120).mediaSource == "Director's Cut")
    #expect(try select([standard, version("1080p")], position: 120).mediaSource == "1080p")
}

@Test func originalBeatsRepackagingAndConversion() throws {
    let dts = version("dts", container: "mkv", audio: "dts")
    let copy = version("copy", container: "mkv")
    let direct = version("direct", audio: "eac3", index: 4)
    for policy in [TranscodingPolicy.never, .audioOnly, .whenNeeded, .directOnly] {
        let ticket = try select([dts, copy, direct], policy: policy)
        #expect(ticket.mediaSource == "direct")
        #expect(ticket.audioIndex == 4)
        #expect(ticket.versions.count == 3)
        #expect(ticket.direct)
        #expect(ticket.url.query?.contains("static=true") == true)
        #expect(ticket.url.query?.contains("Codec") == false)
    }
    let stream = try select([dts, copy], policy: .whenNeeded)
    #expect(stream.route == .remux)
    #expect(stream.url.query?.contains("AudioCodec=copy") == true)
    #expect(stream.url.query?.contains("VideoCodec=copy") == true)
}

@Test func versionsNeverSilentlyChangeEditsOrRoles() throws {
    let unavailable = version("main", audio: "dts")
    for option in [
        version("commentary", commentary: true), version("dub", language: "deu"),
        version("uncut", seconds: 1230), version("unknown", seconds: 0),
    ] {
        #expect(throws: VersionChoiceRequired.self) { try select([unavailable, option]) }
    }
    let options = [version("director", container: "mkv", seconds: 1230), version("cinema")]
    let director = try select(options)
    #expect(director.mediaSource == "director")
    #expect(director.item.duration == 1230)
    #expect(try select(options, preferred: "cinema").mediaSource == "cinema")
    #expect(try select(options, pinned: "director").mediaSource == "director")
    #expect(throws: PlaybackIssue.missing) { try select(options, pinned: "deleted") }
    #expect(throws: PlaybackIssue.audioConversionRequired) { try select([unavailable, version("other")], audio: 1) }
}

@Test func noConversionWithoutPermission() throws {
    let blocked = version("dts", audio: "dts")
    #expect(throws: PlaybackIssue.audioConversionRequired) { try select([blocked]) }
    #expect(throws: PlaybackIssue.videoConversionRequired) { try select([version("vp9", video: "vp9")]) }
    #expect(throws: PlaybackIssue.directRequired) {
        try select([version("mkv", container: "mkv")], policy: .directOnly)
    }
    #expect(throws: PlaybackIssue.directRequired) {
        try select([version("mp4")], policy: .directOnly, requireStream: true)
    }
    #expect(try select([blocked], policy: .audioOnly).route == .audioOnly)
    #expect(throws: PlaybackIssue.audioConversionRequired) { try select([version("silent", audio: "mp3")]) }
}

@Test func nativeProfileAndRoleChecksUseJellyfinMetadata() throws {
    for (codec, field, value) in [
        ("h264", "Profile", "High 10"), ("hevc", "PixelFormat", "yuv422p10le"),
        ("hevc", "Profile", "Main 12"),
    ] {
        var source = version("unsupported", video: codec)
        var streams = try #require(source["MediaStreams"] as? [[String: Any]])
        streams[0][field] = value
        source["MediaStreams"] = streams
        #expect(throws: PlaybackIssue.videoConversionRequired) { try select([source]) }
        #expect(try select([source, version("mp4")]).mediaSource == "mp4")
    }
    for title in ["Director commentary", "Audiodeskription", "English Audio Description"] {
        var source = version("other")
        var streams = try #require(source["MediaStreams"] as? [[String: Any]])
        streams[1].removeValue(forKey: "IsCommentary")
        streams[1]["Title"] = title
        source["MediaStreams"] = streams
        #expect(throws: VersionChoiceRequired.self) { try select([version("main", audio: "dts"), source]) }
    }
}

@Test func directLosslessTracksDoNotLeakIntoCopyProfiles() throws {
    for codec in ["alac", "flac"] where NativeFormats.device.mp4Audio.contains(codec) {
        let original = try select([version(codec, audio: codec)])
        #expect(original.direct)
        #expect(original.playsOriginalAudio(original.audio[0]))
        #expect(throws: PlaybackIssue.audioConversionRequired) {
            try select([version(codec, container: "mkv", audio: codec)])
        }
    }
    if NativeFormats.device.movVideo.contains("prores") && NativeFormats.device.movAudio.contains("pcm_s16le") {
        let source = version("mov", container: "mov", video: "prores", audio: "pcm_s16le")
        #expect(try select([source]).url.pathExtension == "mov")
    }
    if !NativeFormats.device.av1 {
        #expect(throws: PlaybackIssue.videoConversionRequired) { try select([version("av1", video: "av1")]) }
    }
}

@Test func subtitleReplayEndsAtLineBoundary() {
    let cues = Captions(vtt: "WEBVTT\n\n00:00:09.000 --> 00:00:11.500\nHi\n\n00:00:13.000 --> 00:00:29.000\nLong")
    #expect(cues.endOfReplay(at: 10) == 11.5)
    #expect(cues.endOfReplay(at: 12) == 12)
    #expect(cues.endOfReplay(at: 15) == 20)
}

@Test func previewsStayOnSelectedVersionAndClampPartialSheets() throws {
    let data = Data(
        """
        {"Chapters":[{"StartPositionTicks":0,"Name":"Opening","ImageTag":"a"},{"StartPositionTicks":200000000,"Name":"Lake"}],
         "Trickplay":{"main":{"240":{"Width":240,"Height":135,"TileWidth":2,"TileHeight":2,"ThumbnailCount":5,"Interval":1000}}}}
        """.utf8)
    let main = try Scenes(data: data, item: "film", source: "main", duration: 100, useChapters: true)
    #expect(main.preview(at: 3.99) == .tile(page: 0, x: 1, y: 1))
    #expect(main.preview(at: 4) == .tile(page: 1, x: 0, y: 0))
    #expect(main.preview(at: 99) == .tile(page: 1, x: 0, y: 0))
    #expect(main.preview(at: .nan) == nil)
    #expect(main.chapter(at: 20)?.name == "Lake")
    let fallback = try Scenes(data: data, item: "film", source: "missing", duration: 100, useChapters: true)
    #expect(fallback.preview(at: 1) == .chapter(0))
    #expect(fallback.preview(at: 50) == nil)
    let other = try Scenes(data: data, item: "film", source: "uncut", duration: 140, useChapters: false)
    #expect(other.preview(at: 1) == nil)
}

@Test func hybridPlaysOriginalMatroskaWithDTSAndPGS() throws {
    var source = version("main", container: "mkv", video: "hevc", audio: "dts", language: "deu")
    source["SupportsDirectPlay"] = true
    source["DefaultAudioStreamIndex"] = 1
    source["DefaultSubtitleStreamIndex"] = 3
    var tracks = try #require(source["MediaStreams"] as? [[String: Any]])
    tracks[0]["BitDepth"] = 10
    tracks[0]["Profile"] = "Main 10"
    tracks.append(["Type": "Audio", "Index": 2, "Codec": "truehd", "Language": "eng"])
    tracks.append(["Type": "Subtitle", "Index": 3, "Codec": "pgssub", "IsTextSubtitleStream": false])
    source["MediaStreams"] = tracks
    for policy in [TranscodingPolicy.directOnly, .never, .audioOnly, .whenNeeded] {
        let result = try select([source], policy: policy, enableMPV: true)
        #expect(result.engine == .mpv)
        #expect(result.url.pathExtension == "mkv")
        #expect(result.url.query?.contains("static=true") == true)
        #expect(result.url.query?.contains("Codec") == false)
        #expect(result.direct && !result.canRepackage)
        #expect(result.audioIndex == 1 && result.captionIndex == 3)
        #expect(result.audio.allSatisfy(result.playsOriginalAudio))
    }
    #expect(try select([source], audio: 2, enableMPV: true).audioIndex == 2)
    #expect(throws: PlaybackIssue.audioConversionRequired) { try select([source]) }
    #expect(throws: PlaybackIssue.audioConversionRequired) { try select([source], requireStream: true, enableMPV: true) }
    source["SupportsDirectPlay"] = false
    #expect(throws: PlaybackIssue.directRequired) { try select([source], policy: .directOnly, enableMPV: true) }
}

@Test func externalBitmapAndDTSRespectServerDirectPlayDecision() throws {
    // A server can refuse the entire original when it selects a separate
    // bitmap subtitle, even though the client can decode both audio tracks.
    var file = version("cut", container: "mkv", audio: "dts", index: 3)
    file["DefaultAudioStreamIndex"] = 3
    file["DefaultSubtitleStreamIndex"] = 0
    file["MediaStreams"] = [
        ["Type": "Subtitle", "Index": 0, "Codec": "dvdsub", "IsExternal": true, "IsTextSubtitleStream": false],
        ["Type": "Subtitle", "Index": 1, "Codec": "dvdsub", "IsExternal": true, "IsTextSubtitleStream": false],
        ["Type": "Video", "Index": 2, "Codec": "h264"],
        ["Type": "Audio", "Index": 3, "Codec": "dts", "Profile": "DTS-HD MA", "Language": "deu"],
        ["Type": "Audio", "Index": 4, "Codec": "dts", "Profile": "DTS-HD MA", "Language": "eng"],
    ] as [[String: Any]]
    for index in [3, 4] {
        #expect(throws: PlaybackIssue.directRequired) {
            try select([file], policy: .directOnly, audio: index, enableMPV: true)
        }
        #expect(throws: PlaybackIssue.audioConversionRequired) {
            try select([file], policy: .never, audio: index, enableMPV: true)
        }
    }
    file["SupportsDirectPlay"] = true
    file["DefaultSubtitleStreamIndex"] = -1
    let allowed = try select([file], policy: .directOnly, audio: 4, enableMPV: true)
    #expect(allowed.engine == .mpv && allowed.direct)
    #expect(allowed.audioIndex == 4 && allowed.captionIndex == -1)
}

@Test func hybridNegotiatesEmbeddedSubtitlesOnlyWithMPV() throws {
    for enabled in [false, true] {
        let data = try JSONSerialization.jsonObject(with: Jellyfin.profile(enableMPV: enabled)) as? [String: Any]
        let profile = try #require(data?["DeviceProfile"] as? [String: Any])
        let video = try #require(profile["DirectPlayProfiles"] as? [[String: String]])
        let subtitles = try #require(profile["SubtitleProfiles"] as? [[String: String]])
        #expect(video.contains { $0["Container"]?.contains("mkv") == true && $0["AudioCodec"]?.contains("dts") == true } == enabled)
        let advertised = Set(video.flatMap { ($0["Container"] ?? "").split(separator: ",") })
        for ext in ["avi", "ts", "m2ts", "mts", "mpegts", "mpg", "mpeg", "vob"] {
            #expect(advertised.contains(Substring(ext)) == enabled)
        }
        let hls = try #require(profile["TranscodingProfiles"] as? [[String: Any]])
        #expect(hls.compactMap { $0["Container"] as? String } == ["mp4"])
        #expect(hls.compactMap { $0["AudioCodec"] as? String } == ["aac,ac3,eac3"])
        #expect(subtitles.contains { $0["Format"] == "pgssub" && $0["Method"] == "Embed" } == enabled)
    }
}

@Test func hybridPrefersAppleThenMPVThenStreamCopy() throws {
    let apple = version("apple")
    let copy = version("copy", container: "mkv")
    var direct = version("direct", container: "mkv")
    direct["SupportsDirectPlay"] = true
    let best = try select([copy, direct, apple], enableMPV: true)
    #expect(best.engine == .avPlayer && best.mediaSource == "apple")
    #expect(try best.usingMPV().url == best.url)
    let second = try select([copy, direct], enableMPV: true)
    #expect(second.engine == .mpv && second.mediaSource == "direct")
    #expect(second.canRepackage)
    let retry = try select([direct], requireStream: true, enableMPV: true)
    #expect(retry.engine == .avPlayer && retry.route == .remux)
    #expect(!retry.supportsMPV)
    #expect(throws: PlaybackIssue.unsupported) { try retry.usingMPV() }
    direct["Bitrate"] = 10_000_000
    let limited = try select([direct], policy: .whenNeeded, enableMPV: true, limit: 3_000_000)
    #expect(limited.route == .transcode && !limited.supportsMPV)
}

@Test func avOnlyDistributionNeverFallsBackToMPV() throws {
    let apple = try select([version("original")], enableMPV: false)
    #expect(apple.engine == .avPlayer && apple.route == .direct && !apple.supportsMPV)
    #expect(throws: PlaybackIssue.unsupported) { try apple.usingMPV() }

    // Jellyfin can advertise direct play for MKV despite the device profile.
    var mkv = version("container", container: "mkv")
    mkv["SupportsDirectPlay"] = true
    let copy = try select([mkv], enableMPV: false)
    #expect(copy.engine == .avPlayer && copy.route == .remux && !copy.supportsMPV)
    #expect(throws: PlaybackIssue.directRequired) { try select([mkv], policy: .directOnly) }
    var dts = version("audio", container: "mkv", audio: "dts")
    dts["SupportsDirectPlay"] = true
    #expect(throws: PlaybackIssue.audioConversionRequired) { try select([dts], enableMPV: false) }
    let audio = try select([dts], policy: .audioOnly, enableMPV: false)
    #expect(audio.route == .audioOnly && !audio.supportsMPV)
}

@Test func conversionReasonsOfferOnlyEquivalentTimelines() throws {
    let source = version("stored", container: "mkv", audio: "dts")
    let ticket = try select([source, version("direct"), version("long", seconds: 1450)],
        policy: .audioOnly, preferred: "stored", position: 1122)
    #expect(ticket.route == .audioOnly)
    #expect(ticket.version?.explanation?.contains("audio") == true)
    #expect(ticket.equivalentOriginals.map(\.id) == ["direct"])
    #expect(ticket.item.position == 1122)
    let constrained = try select([version("hd")], policy: .whenNeeded, limit: 500000)
    #expect(constrained.route == .transcode)
    #expect(constrained.version?.explanation?.contains("bitrate") == true)
    var multi = source
    var tracks = try #require(source["MediaStreams"] as? [[String: Any]])
    tracks.append(["Type": "Audio", "Index": 3, "Codec": "aac", "Language": "fra"])
    multi["MediaStreams"] = tracks
    let alternatives = try select([multi], policy: .audioOnly, audio: 1)
    #expect(alternatives.compatibleAudio.map(\.id) == [3])
    #expect(try select([multi], policy: .never, audio: 3).route == .remux)
    #expect(throws: AudioChoiceRequired.self) { try select([multi], policy: .never, audio: 1) }
}

@Test func remoteWheelWrapsAndResetsBetweenTouches() {
    var wheel = JogWheel()
    #expect(wheel.change(x: 0, y: 1) == 0)
    var seconds = 0.0
    for (x, y) in [(1.0, 0.0), (0, -1), (-1, 0), (0, 1)] {
        seconds += wheel.change(x: x, y: y)
    }
    #expect(abs(seconds - 60) < 0.001)
    #expect(wheel.change(x: 0, y: 0) == 0)
    #expect(wheel.change(x: -1, y: 0) == 0)
    #expect(abs(wheel.change(x: 0, y: -1) + 15) < 0.001)
    #expect(wheel.change(x: 0, y: 1) == 0)
}

@Test func mpvCanPlayServerRecordingsWithoutConversion() throws {
    let recordings = [
        ("avi", "mpeg4", "mp3"), ("avi", "mjpeg", "pcm_s16le"), ("ts", "mpeg2video", "mp2"),
        ("mpegts", "h264", "ac3"), ("m2ts", "h264", "pcm_bluray"), ("mts", "h264", "ac3"),
        ("mpg", "mpeg1video", "mp2"), ("mpeg", "mpeg2video", "mp2"), ("vob", "mpeg2video", "pcm_dvd"),
    ]
    for (container, video, audio) in recordings {
        var file = version("recording", container: container.uppercased(), video: video, audio: audio)
        let result = try select([file], policy: .directOnly, audio: 1, enableMPV: true)
        #expect(result.engine == .mpv && result.direct && result.audioIndex == 1)
        #expect(result.url.pathExtension == container && result.url.query?.contains("static=true") == true)
        #expect(throws: PlaybackIssue.directRequired) { try select([file], policy: .directOnly) }
        file["SupportsDirectPlay"] = false
        #expect(throws: PlaybackIssue.directRequired) { try select([file], policy: .directOnly, enableMPV: true) }
    }
    let file = version("copy", container: "ts", audio: "ac3")
    #expect(try select([file], requireStream: true, enableMPV: true).route == .remux)
    #expect(try select([file], policy: .whenNeeded, enableMPV: true, limit: 500_000).route == .transcode)
    #expect(throws: PlaybackIssue.audioConversionRequired) {
        try select([version("unknown", container: "avi", audio: "unknown")], policy: .directOnly, audio: 1, enableMPV: true)
    }
}

@Test func negotiateOriginalSeparatelyFromBitmapSidecars() throws {
    let client = Jellyfin(try Account(source: .jellyfin, address: "https://example.invalid"))
    var source = version("cut", container: "mkv", audio: "dts")
    source["DefaultSubtitleStreamIndex"] = 0
    source["DefaultAudioStreamIndex"] = 4
    source["MediaStreams"] = [
        ["Type": "Subtitle", "Index": 0, "Codec": "DVDSUB", "Language": "de", "IsExternal": true, "IsForced": true],
        ["Type": "Subtitle", "Index": 1, "Codec": "DVDSUB", "Language": "en", "IsExternal": true],
        ["Type": "Video", "Index": 2, "Codec": "h264"],
        ["Type": "Audio", "Index": 3, "Codec": "dts", "Language": "ger"],
        ["Type": "Audio", "Index": 4, "Codec": "dts", "Language": "eng"],
        ["Type": "Subtitle", "Index": 5, "Codec": "subrip", "Language": "ger", "IsTextSubtitleStream": true],
    ] as [[String: Any]]
    func response(_ versions: [[String: Any]]) throws -> Jellyfin.Response {
        let data = try JSONSerialization.data(withJSONObject: ["MediaSources": versions, "PlaySessionId": "new"])
        return try JSONDecoder().decode(Jellyfin.Response.self, from: data)
    }
    let initial = try response([source])
    let failure = Result<Ticket, Error>.failure(PlaybackIssue.audioConversionRequired)
    let retry = try #require(Jellyfin.separateSubtitleSource(initial, pinned: nil, first: failure))
    #expect(Jellyfin.separateSubtitleSource(initial, pinned: nil, first: .failure(PlaybackIssue.rejected)) == nil)
    #expect(try Jellyfin.separateSubtitleSource(response([source, version("other")]), pinned: nil, first: failure) == nil)
    #expect(Jellyfin.confirmDirectFile(retry, reply: initial) == nil)
    source["SupportsDirectPlay"] = true
    source["DefaultSubtitleStreamIndex"] = -1
    source["DefaultAudioStreamIndex"] = 3
    let approved = try #require(Jellyfin.confirmDirectFile(retry, reply: response([source])))
    for index in [3, 4] {
        let ticket = try client.resolve(movie, info: approved, audio: index, captions: nil,
            requireStream: false, policy: .never, limit: nil, mediaSource: nil, preferredSource: nil,
            enableMPV: true, forcedOnly: false, preferences: nil)
        #expect(ticket.direct && ticket.engine == .mpv && ticket.session == "new")
        #expect(ticket.audioIndex == index && ticket.captionIndex == 0)
    }
    source["Id"] = "other"
    #expect(try Jellyfin.confirmDirectFile(retry, reply: response([source])) == nil)
    source["Id"] = "cut"
    source["MediaStreams"] = version("cut")["MediaStreams"]
    #expect(try Jellyfin.confirmDirectFile(retry, reply: response([source])) == nil)
}

@Test func rememberAmbiguousAudioOnlyForTheChosenFile() throws {
    for tag in ["und", "ger"] {
        var client = Jellyfin(try Account(source: .jellyfin, address: "https://example.invalid"))
        func file(_ id: String = "edition", second: String = "dts", duration: Int = 1200) throws -> Data {
            var source = version(id, container: "mkv", seconds: duration)
            source["SupportsDirectPlay"] = true
            source["DefaultAudioStreamIndex"] = 1
            source["MediaStreams"] = [
                ["Index": 0, "Type": "Video", "Codec": "h264"],
                ["Index": 1, "Type": "Audio", "Language": tag, "Codec": "dts", "Channels": 6],
                ["Index": 2, "Type": "Audio", "Language": tag, "Codec": second, "Channels": 6],
            ] as [[String: Any]]
            return try JSONSerialization.data(withJSONObject: ["MediaSources": [source]])
        }
        let info = try file()
        let choice = try client.resolve(movie, response: info, audio: 2, enableMPV: true)
        var shelf = Shelf()
        shelf.selectedAudio = [movie.itemID: try #require(SavedAudioTrack(choice))]
        let restored = try JSONDecoder().decode(Shelf.self, from: JSONEncoder().encode(shelf))
        client.rememberedAudio = restored.selectedAudio?[movie.itemID]
        #expect(try client.resolve(movie, response: info, enableMPV: true).audioIndex == 2)
        #expect(try client.resolve(movie, response: info, audio: 1, enableMPV: true).audioIndex == 1)
        #expect(try client.resolve(movie, response: file("alternate"), enableMPV: true).audioIndex == 1)
        #expect(try client.resolve(movie, response: file(second: "ac3"), enableMPV: true).audioIndex == 1)
        #expect(try client.resolve(movie, response: file(duration: 1300), enableMPV: true).audioIndex == 1)
        let next = Film(id: "other", itemID: "other", title: "Next", series: nil, seriesID: nil,
                        episode: nil, overview: "", position: 0, duration: 1200, imageID: nil, year: nil)
        #expect(try client.resolve(next, response: info, enableMPV: true).audioIndex == 1)
    }
}

@Test func defaultCommentaryDoesNotDisplaceAnOrdinaryTrackOnFirstPlay() throws {
    var source = version("cut", commentary: true)
    var streams = try #require(source["MediaStreams"] as? [[String: Any]])
    streams.append(["Index": 2, "Type": "Audio", "Language": "eng", "Codec": "aac"])
    source["MediaStreams"] = streams
    source["DefaultAudioStreamIndex"] = 1
    #expect(try select([source]).audioIndex == 2)
    #expect(try select([source], audio: 1).audioIndex == 1)
    #expect(try select([source], position: 10).audioIndex == 1)
}

@Test func seriesRoleUsesDefaultMixWhenEquivalentTracksMove() throws {
    var source = version("cut")
    var streams = try #require(source["MediaStreams"] as? [[String: Any]])
    streams.append(["Index": 3, "Type": "Audio", "Language": "eng", "Codec": "ac3", "IsDefault": true])
    source["MediaStreams"] = streams
    let choice = try select([source], audio: 1)
    #expect(choice.selection.resolve(audio: choice.audio, captions: []).audio == 3)
    let single = try select([version("single", language: "und")])
    #expect(single.audioIndex == 1 && SavedAudioTrack(single) == nil)
}

@Test func jellyfinBitmapKeepsForcedRoleAndRequiresPermissionForRendering() throws {
    let client = Jellyfin(try Account(source: .jellyfin, address: "https://example.invalid"))
    var source = version("cut", container: "mkv", audio: "dts", language: "ger")
    var streams = try #require(source["MediaStreams"] as? [[String: Any]])
    streams += [
        ["Type": "Subtitle", "Index": 2, "Codec": "DVDSUB", "IsExternal": true, "IsForced": true, "Language": "de"],
        ["Type": "Subtitle", "Index": 3, "Codec": "subrip", "IsTextSubtitleStream": true, "Language": "deu"],
        ["Type": "Subtitle", "Index": 4, "Codec": "subrip", "IsForced": true, "IsTextSubtitleStream": true, "Language": "en"],
        ["Type": "Subtitle", "Index": 5, "Codec": "subrip", "IsForced": true, "IsTextSubtitleStream": true, "Language": "deu"],
    ]
    source["SupportsDirectPlay"] = true
    source["DefaultSubtitleStreamIndex"] = 2
    source["MediaStreams"] = streams
    func data() throws -> Data {
        try JSONSerialization.data(withJSONObject: ["MediaSources": [source], "PlaySessionId": "new"])
    }
    #expect(try client.resolve(movie, response: data(), enableMPV: true).captionIndex == 5)
    #expect(try client.resolve(movie, response: data(), captions: -1, enableMPV: true).captionIndex == -1)
    let selected = try client.resolve(movie, response: data(), captions: 2, enableMPV: true)
    #expect(selected.captionIndex == 2 && selected.engine == .mpv)
    func render(_ policy: TranscodingPolicy) throws -> Ticket {
        let reply = try JSONDecoder().decode(Jellyfin.Response.self, from: data())
        guard selected.canRenderBitmap(policy: policy) else { throw PlaybackIssue.unsupported }
        return try client.confirmedStream(selected, reply: reply, route: .transcode, limit: 3_000_000, burn: selected.captionIndex)
    }
    #expect(throws: PlaybackIssue.unsupported) { try render(.whenNeeded) }
    source["SupportsTranscoding"] = true
    for policy in [TranscodingPolicy.directOnly, .never, .audioOnly] {
        #expect(throws: PlaybackIssue.unsupported) { try render(policy) }
    }
    let stream = try render(.whenNeeded)
    #expect(stream.method == "Transcode" && stream.captionIndex == 2 && stream.renderedCaption)
    #expect(!stream.canRenderBitmap(policy: .whenNeeded) && stream.engine == .avPlayer)
    let query = try #require(URLComponents(url: stream.url, resolvingAgainstBaseURL: false)?.queryItems)
    #expect(query.contains(URLQueryItem(name: "SubtitleMethod", value: "Encode")))
    #expect(query.contains(URLQueryItem(name: "SubtitleStreamIndex", value: "2")))
    #expect(query.contains(URLQueryItem(name: "AllowVideoStreamCopy", value: "false")))
    #expect(query.contains(URLQueryItem(name: "VideoBitrate", value: "2808000")))
    source["Id"] = "other"
    #expect(throws: PlaybackIssue.unsupported) { try render(.whenNeeded) }
    #expect(throws: PlaybackIssue.invalidData) { try BitmapSubtitle(Data("#EXTM3U".utf8)) }
    #expect(throws: PlaybackIssue.invalidData) { try BitmapSubtitle(Data("PG".utf8)) }
    #expect(try BitmapSubtitle(Data([0x1a, 0x45, 0xdf, 0xa3] + Array(repeating: 0, count: 16))).fileExtension == "mks")
}

@Test func jellyfinVideoRecoveryRespectsTheOptInAndOriginalTimeline() throws {
    func direct(_ video: String = "hevc", audio: String = "ac3", profile: Int? = nil,
                rate: Int = 5_000_000) throws -> Ticket {
        var source = version("cut", container: "mkv", video: video, audio: audio)
        source["SupportsDirectPlay"] = true
        source["Bitrate"] = rate
        if let profile {
            var tracks = try #require(source["MediaStreams"] as? [[String: Any]])
            tracks[0]["DvProfile"] = profile
            source["MediaStreams"] = tracks
        }
        return try select([source], enableMPV: true)
    }
    for track in try [direct("av1"), direct(profile: 5), direct(profile: 7), direct(profile: 8)] {
        for policy in [TranscodingPolicy.directOnly, .never, .audioOnly] {
            #expect(track.conversionAfterFailure(.unsupported, policy: policy) == nil)
        }
        #expect(track.conversionAfterFailure(.unsupported, policy: .whenNeeded) == .transcode)
        #expect(track.conversionAfterFailure(.rejected, policy: .whenNeeded) == nil)
        #expect(track.conversionAfterFailure(.offline, policy: .whenNeeded) == nil)
    }
    for audio in ["dts", "truehd"] {
        let track = try direct(audio: audio)
        #expect(track.conversionAfterFailure(.unavailableAudio, policy: .audioOnly) == .audioOnly)
        #expect(track.conversionAfterFailure(.unavailableAudio, policy: .never) == nil)
    }
    let large = try direct(rate: 80_000_000)
    #expect(large.direct && large.conversionAfterFailure(.startupTimeout, policy: .whenNeeded) == .transcode)
    #expect(large.conversionAfterFailure(.startupTimeout, policy: .never) == nil)
    #expect(try direct().conversionAfterFailure(.startupTimeout, policy: .whenNeeded) == nil)

    let client = Jellyfin(try Account(source: .jellyfin, address: "https://example.invalid"))
    var source = version("cut", container: "mkv", video: "hevc", audio: "ac3")
    source["SupportsTranscoding"] = true
    func recovery() throws -> Ticket {
        let data = try JSONSerialization.data(withJSONObject: ["MediaSources": [source], "PlaySessionId": "hls"])
        let reply = try JSONDecoder().decode(Jellyfin.Response.self, from: data)
        return try client.confirmedStream(large, reply: reply, route: .transcode, limit: 6_000_000, burn: nil)
    }
    let recovered = try recovery()
    #expect(recovered.audioIndex == large.audioIndex && recovered.mediaSource == large.mediaSource)
    #expect(recovered.session == "hls" && recovered.engine == .avPlayer && recovered.route == .transcode)
    #expect(recovered.conversionAfterFailure(.unsupported, policy: .whenNeeded) == nil)
    #expect(recovered.url.query?.contains("VideoBitrate=5808000") == true)
    source["RunTimeTicks"] = 60_000_000
    #expect(throws: PlaybackIssue.unsupported) { try recovery() }
}

@Test func discImagesRequireAnApprovedServerStreamEvenWithAPlayableContainer() throws {
    for container in ["iso", "m2ts"] {
        var source = version("disc", container: container, video: "h264", audio: "ac3")
        source["VideoType"] = "Iso"
        source["SupportsDirectPlay"] = true
        source["SupportsTranscoding"] = false
        #expect(throws: PlaybackIssue.directRequired) { try select([source], policy: .directOnly, enableMPV: true) }
        #expect(throws: PlaybackIssue.videoConversionRequired) { try select([source], policy: .audioOnly, enableMPV: true) }
        #expect(throws: PlaybackIssue.unsupported) { try select([source], policy: .whenNeeded, enableMPV: true) }
        source["SupportsTranscoding"] = true
        #expect(try select([source], policy: .whenNeeded, enableMPV: true).route == .transcode)
    }
}
