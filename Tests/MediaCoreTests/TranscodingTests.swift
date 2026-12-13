import Foundation
import Testing

@testable import MediaCore

private func sound(_ index: Int, _ language: String?, _ codec: String?, commentary: Bool = false) -> Track {
    Track(
        Index: index, Type: "Audio", Language: language, DisplayTitle: nil,
        IsOriginal: nil, IsForced: nil, IsDefault: nil, IsHearingImpaired: nil, IsTextSubtitleStream: nil,
        Codec: codec, IsCommentary: commentary)
}

@Test func compatibleAudioPreservesLanguageAndRole() throws {
    let tracks = [
        sound(1, "ger", "dts"), sound(2, "eng", "aac"), sound(3, "de-DE", "ac3", commentary: true),
        sound(4, "deu", "EAC3"),
    ]
    for policy in [TranscodingPolicy.never, .audioOnly, .whenNeeded] {
        let automatic = try policy.audioTrack(tracks, preferred: 1, explicit: false)
        #expect(automatic?.id == 4)
    }
    #expect(throws: PlaybackIssue.audioConversionRequired) {
        try TranscodingPolicy.never.audioTrack(tracks, preferred: 1, explicit: true)
    }
    #expect(throws: PlaybackIssue.audioConversionRequired) {
        try TranscodingPolicy.never.audioTrack(Array(tracks.prefix(3)), preferred: 1, explicit: false)
    }
    #expect(try TranscodingPolicy.audioOnly.audioTrack(tracks, preferred: 1, explicit: true)?.id == 1)
    #expect(throws: PlaybackIssue.missing) {
        try TranscodingPolicy.whenNeeded.audioTrack(tracks, preferred: 77, explicit: true)
    }
}

@Test func unknownAudioCannotSilentlyChangeLanguage() {
    #expect(throws: PlaybackIssue.audioConversionRequired) {
        try TranscodingPolicy.never.audioTrack(
            [sound(1, "und", nil), sound(2, nil, "aac")], preferred: 1, explicit: false)
    }
}

@Test func playbackRoutesRespectPermission() throws {
    let native = sound(1, "eng", "aac")
    let lossless = sound(2, "eng", "truehd")
    for policy in [TranscodingPolicy.never, .audioOnly, .whenNeeded] {
        #expect(try policy.route(video: "h264", sound: native, direct: true, exceedsLimit: false) == .direct)
        #expect(try policy.route(video: "hevc", sound: native, direct: false, exceedsLimit: false) == .remux)
        if policy != .whenNeeded {
            #expect(throws: PlaybackIssue.videoConversionRequired) {
                try policy.route(video: "mpeg2video", sound: native, direct: false, exceedsLimit: false)
            }
        }
    }
    #expect(throws: PlaybackIssue.audioConversionRequired) {
        try TranscodingPolicy.never.route(video: "hevc", sound: lossless, direct: true, exceedsLimit: false)
    }
    #expect(
        try TranscodingPolicy.audioOnly.route(video: "hevc", sound: lossless, direct: false, exceedsLimit: false)
            == .audioOnly)
    #expect(
        try TranscodingPolicy.whenNeeded.route(video: "hevc", sound: native, direct: true, exceedsLimit: true)
            == .transcode)
}

@Test func copyStreamRejectsConflictingEncoderAndSubtitleParameters() throws {
    let client = Jellyfin(try Account(source: .jellyfin, address: "https://example.org/media", secret: "synthetic"))
    let path =
        "/media/Videos/title/master.m3u8?VideoCodec=h264&AudioCodec=aac&AudioStreamIndex=2&audioStreamIndex=1&SubtitleMethod=Encode&VideoBitrate=1000&ApiKey=unused"
    let url = try client.playbackURL(
        "title", path: path, route: .remux, source: "version", session: "one", audio: 4, limit: 3_000_000)
    #expect(url.path == "/media/Videos/title/master.m3u8")
    let parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
    func values(_ key: String) -> [String] {
        parts.filter { $0.name.lowercased() == key.lowercased() }.compactMap(\.value)
    }
    #expect(values("VideoCodec") == ["copy"])
    #expect(values("AudioCodec") == ["copy"])
    #expect(values("MediaSourceId") == ["version"])
    #expect(values("AudioStreamIndex") == ["4"])
    #expect(values("SegmentContainer") == ["mp4"])
    #expect(values("VideoBitrate").isEmpty)
    #expect(values("SubtitleMethod").isEmpty)
    #expect(values("SubtitleStreamIndex") == ["-1"])
    #expect(values("ApiKey") == ["synthetic"])
    #expect(values("api_key").isEmpty)
    for invalid in ["https://other.invalid/master.m3u8", "//other.invalid/master.m3u8", "/video.mkv"] {
        #expect(throws: PlaybackIssue.unsupported) {
            try client.playbackURL(
                "title", path: invalid, route: .remux, source: "version", session: "one", audio: 4, limit: nil)
        }
    }
}
