import Foundation

public enum TranscodingPolicy: String, Sendable {
    case never, audioOnly, whenNeeded

    // Only an automatic choice may substitute a compatible rendition. An explicit
    // stream index must never resolve to a different track or another language.
    func audioTrack(_ tracks: [Track], preferred: Int?, explicit: Bool) throws -> Track? {
        guard let preferred else { return nil }
        guard let track = tracks.first(where: { $0.id == preferred }) else { throw PlaybackIssue.missing }
        if track.canCopyAudio { return track }
        if !explicit, let language = Track.languageCode(track.Language),
            let alternate = tracks.first(where: {
                $0.canCopyAudio && Track.languageCode($0.Language) == language
                    && ($0.IsHearingImpaired == true) == (track.IsHearingImpaired == true)
                    && ($0.IsCommentary == true) == (track.IsCommentary == true)
            })
        {
            return alternate
        }
        guard self != .never else { throw PlaybackIssue.audioConversionRequired }
        return track
    }

    func route(video: String?, sound: Track?, direct: Bool, exceedsLimit: Bool) throws -> PlaybackReport.Route {
        guard ["h264", "hevc"].contains(video?.lowercased() ?? ""), !exceedsLimit else {
            guard self == .whenNeeded else { throw PlaybackIssue.videoConversionRequired }
            return .transcode
        }
        if let sound, !sound.canCopyAudio {
            guard self != .never else { throw PlaybackIssue.audioConversionRequired }
            return .audioOnly
        }
        return direct ? .direct : .remux
    }
}

/// The selected language needs conversion. Let the viewer explicitly choose
/// another playable track on this exact media source before starting playback.
public struct AudioChoiceRequired: Error, Sendable {
    public let tracks: [Track]
    public let source: String
    public let captions: Int
}

extension Jellyfin {
    private struct Response: Decodable {
        struct Stream: Decodable {
            let Id: String
            let SupportsDirectPlay: Bool?
            let Bitrate: Int?
            let TranscodingUrl: String?
            let DefaultAudioStreamIndex, DefaultSubtitleStreamIndex: Int?
            let MediaStreams: [Track]?
        }
        let MediaSources: [Stream]
        let PlaySessionId: String?
    }

    private static let profile = Data(
        """
        {"DeviceProfile":{"Name":"Player","MaxStreamingBitrate":1000000000,"MaxStaticBitrate":1000000000,
         "DirectPlayProfiles":[{"Type":"Video","Container":"mp4,mov,m4v","VideoCodec":"h264,hevc","AudioCodec":"aac,ac3,eac3"}],
         "TranscodingProfiles":[{"Container":"mp4","Type":"Video","VideoCodec":"h264,hevc","AudioCodec":"aac,ac3,eac3",
          "Protocol":"hls","Context":"Streaming","MinSegments":1,"SegmentLength":3,"EnableSubtitlesInManifest":false}],
         "SubtitleProfiles":[{"Format":"srt","Method":"External"},{"Format":"subrip","Method":"External"},
          {"Format":"vtt","Method":"External"},{"Format":"ass","Method":"External"}]}}
        """.utf8)

    public typealias TrackSelection = @Sendable ([Track], [Track]) -> (audio: Int?, captions: Int?, missing: Bool)

    public func prepare(
        _ film: Film, audio: Int? = nil, captions: Int? = nil, requireStream: Bool = false,
        policy: TranscodingPolicy = .never, maxBitrate: Int? = nil, mediaSource: String? = nil,
        preferences: TrackSelection? = nil
    ) async throws -> Ticket {
        var parameters = [
            "userId": account.userID, "enableDirectPlay": String(!requireStream),
            "enableDirectStream": "true", "enableTranscoding": String(policy != .never),
            "allowVideoStreamCopy": "true", "allowAudioStreamCopy": "true",
        ]
        let limit = policy == .whenNeeded ? maxBitrate : nil
        if let mediaSource { parameters["mediaSourceId"] = mediaSource }
        if let limit { parameters["maxStreamingBitrate"] = String(limit) }
        if let audio { parameters["audioStreamIndex"] = String(audio) }
        if let captions { parameters["subtitleStreamIndex"] = String(captions) }
        let data = try await request("Items/\(film.itemID)/PlaybackInfo", parameters, post: Self.profile)
        let info = try JSONDecoder().decode(Response.self, from: data)
        guard let source = info.MediaSources.first(where: { mediaSource == nil || $0.Id == mediaSource }) else {
            throw PlaybackIssue.missing
        }
        let tracks = source.MediaStreams ?? []
        let sound = tracks.filter { $0.Type == "Audio" }
        let text = tracks.filter { $0.Type == "Subtitle" }
        let match = film.position == 0 && audio == nil && captions == nil ? preferences?(sound, text) : nil
        let original = sound.first(where: { $0.IsOriginal == true })?.id
        let saved = sound.first(where: { $0.id == source.DefaultAudioStreamIndex })?.id
        let preferred = film.position > 0 ? saved ?? original : original ?? saved
        let captionIndex = captions ?? match?.captions ?? source.DefaultSubtitleStreamIndex ?? -1
        if captionIndex >= 0, !text.contains(where: { $0.id == captionIndex }) { throw PlaybackIssue.missing }
        let selected: Track?
        do {
            selected = try policy.audioTrack(
                sound, preferred: audio ?? match?.audio ?? preferred ?? sound.first?.id, explicit: audio != nil)
        } catch PlaybackIssue.audioConversionRequired {
            let alternatives = sound.filter(\.canCopyAudio)
            guard !alternatives.isEmpty else { throw PlaybackIssue.audioConversionRequired }
            throw AudioChoiceRequired(tracks: alternatives, source: source.Id, captions: captionIndex)
        }

        let route = try policy.route(
            video: tracks.first(where: { $0.Type == "Video" })?.Codec, sound: selected,
            direct: source.SupportsDirectPlay == true && !requireStream,
            exceedsLimit: limit.map { (source.Bitrate ?? Int.max) > $0 } ?? false)
        let session = info.PlaySessionId ?? ""
        let url = try playbackURL(
            film.itemID, path: source.TranscodingUrl, route: route, source: source.Id,
            session: session, audio: selected?.id, limit: limit)
        return Ticket(
            item: film, url: url, session: session, mediaSource: source.Id, route: route,
            audio: sound, captions: text, audioIndex: selected?.id, captionIndex: captionIndex,
            missingPreference: match?.missing ?? false)
    }

    /// Stop only this HLS job. A device-wide stop could also kill the next
    /// rendition or a session that started on a different screen.
    public func endStream(_ ticket: Ticket) async {
        guard !ticket.direct, !ticket.session.isEmpty,
            ticket.item.id.hasPrefix(account.id.uuidString + "/")
        else { return }
        _ = try? await request(
            "Videos/ActiveEncodings",
            ["deviceId": account.id.uuidString, "PlaySessionId": ticket.session], delete: true)
    }

    // Jellyfin can advertise an encoder, bitrate limits and subtitle burn-in even
    // with enableTranscoding=false. Build a single, unambiguous set of parameters.
    func playbackURL(
        _ item: String, path: String?, route: PlaybackReport.Route, source: String, session: String,
        audio: Int?, limit: Int?
    ) throws -> URL {
        var values = [
            "api_key": account.secret, "MediaSourceId": source, "DeviceId": account.id.uuidString,
            "PlaySessionId": session,
        ]
        if route == .direct {
            values["static"] = "true"
            return try HTTP.query(account.address.appending(path: "Videos/\(item)/stream.mp4"), values)
        }
        guard let path, let parts = URLComponents(string: path), parts.scheme == nil, parts.host == nil,
            parts.path.lowercased().hasSuffix("/master.m3u8")
        else { throw PlaybackIssue.unsupported }
        // Jellyfin versions differ on the HLS authentication parameter spelling.
        if parts.queryItems?.contains(where: { $0.name.lowercased() == "apikey" }) == true {
            values["ApiKey"] = values.removeValue(forKey: "api_key")
        }
        values["SegmentContainer"] = "mp4"
        values["MinSegments"] = "1"
        values["SegmentLength"] = "3"
        values["BreakOnNonKeyFrames"] = "false"
        values["SubtitleStreamIndex"] = "-1"
        if let audio { values["AudioStreamIndex"] = String(audio) }
        values["VideoCodec"] = route == .transcode ? "h264" : "copy"
        values["AllowVideoStreamCopy"] = String(route != .transcode)
        values["AudioCodec"] = route == .remux ? "copy" : "aac"
        values["AllowAudioStreamCopy"] = String(route != .audioOnly)
        if route == .transcode { values["VideoBitrate"] = String(max(1, (limit ?? 20_000_000) - 192_000)) }
        if route != .remux { values["AudioBitrate"] = "192000" }
        return try HTTP.query(account.address.appending(path: "Videos/\(item)/master.m3u8"), values)
    }
}
