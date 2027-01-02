import Foundation

public enum TranscodingPolicy: String, Sendable {
    case directOnly, never, audioOnly, whenNeeded

    public var allowsConversion: Bool { self == .audioOnly || self == .whenNeeded }

    // Only an automatic choice may substitute a compatible rendition. An explicit
    // stream index must never resolve to a different track or another language.
    func audioTrack(_ tracks: [Track], preferred: Int?, explicit: Bool, native: Set<String> = []) throws -> Track? {
        guard let preferred else { return nil }
        guard let track = tracks.first(where: { $0.id == preferred }) else { throw PlaybackIssue.missing }
        func compatible(_ candidate: Track) -> Bool {
            native.contains(candidate.Codec?.lowercased() ?? "") || (self != .directOnly && candidate.canCopyAudio)
        }
        if compatible(track) { return track }
        if !explicit, let alternate = tracks.first(where: { compatible($0) && $0.matchesRole(of: track) }) {
            return alternate
        }
        guard allowsConversion else { throw PlaybackIssue.audioConversionRequired }
        return track
    }

    func route(video: String?, sound: Track?, direct: Bool, exceedsLimit: Bool) throws -> PlaybackReport.Route {
        if self == .directOnly && !direct { throw PlaybackIssue.directRequired }
        guard ["h264", "hevc"].contains(video?.lowercased() ?? ""), !exceedsLimit else {
            guard self == .whenNeeded else { throw PlaybackIssue.videoConversionRequired }
            return .transcode
        }
        if let sound, !sound.canCopyAudio {
            guard allowsConversion else { throw PlaybackIssue.audioConversionRequired }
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
    struct Response: Decodable {
        struct Stream: Decodable {
            let Id: String
            let Name: String?
            let Container: String?
            let RunTimeTicks: Int64?
            let SupportsDirectPlay: Bool?
            var SupportsTranscoding: Bool? = nil
            var VideoType: String? = nil
            let Bitrate: Int?
            let TranscodingUrl: String?
            let DefaultAudioStreamIndex, DefaultSubtitleStreamIndex: Int?
            let MediaStreams: [Track]?
        }
        let MediaSources: [Stream]
        let PlaySessionId: String?
    }

    static func profile(enableMPV: Bool) -> Data {
        let extra = enableMPV ? "," + MPVFormats.profile() : ""
        // A selected embedded subtitle can prevent Direct Play even when
        // the container, video and audio are all supported.
        let embedded = enableMPV ? [
            "pgssub", "hdmv_pgs_subtitle", "dvdsub", "dvd_subtitle", "dvbsub", "ass", "ssa",
            "srt", "subrip", "vtt", "webvtt", "mov_text",
        ].map { #"{"Format":"\#($0)","Method":"Embed"},"# }.joined() : ""
        return Data(
        """
        {"DeviceProfile":{"Name":"Kater","MaxStreamingBitrate":1000000000,"MaxStaticBitrate":1000000000,
         "DirectPlayProfiles":[\(NativeFormats.device.directProfiles)\(extra)],
         "TranscodingProfiles":[{"Container":"mp4","Type":"Video","VideoCodec":"h264,hevc","AudioCodec":"aac,ac3,eac3",
          "Protocol":"hls","Context":"Streaming","MinSegments":1,"SegmentLength":3,"EnableSubtitlesInManifest":false}],
         "SubtitleProfiles":[\(embedded){"Format":"srt","Method":"External"},{"Format":"subrip","Method":"External"},
          {"Format":"vtt","Method":"External"},{"Format":"ass","Method":"External"}]}}
        """.utf8)
    }

    public typealias TrackSelection = MediaCore.TrackSelection

    public func prepare(
        _ film: Film, audio: Int? = nil, captions: Int? = nil, requireStream: Bool = false,
        policy: TranscodingPolicy = .never, maxBitrate: Int? = nil, mediaSource: String? = nil,
        preferredSource: String? = nil, enableMPV: Bool = false, forcedOnly: Bool = false,
        preferences: TrackSelection? = nil
    ) async throws -> Ticket {
        guard account.owns(film.id) else { throw PlaybackIssue.rejected }
        if account.source == .plex {
            guard !requireStream else { throw PlaybackIssue.directRequired }
            return try await PlexServer(account).prepare(film, audio: audio, captions: captions,
                mediaSource: mediaSource, preferredSource: preferredSource, enableMPV: enableMPV,
                forcedOnly: forcedOnly, preferences: preferences, maxBitrate: policy == .whenNeeded ? maxBitrate : nil)
        }
        var parameters = [
            "userId": account.userID, "enableDirectPlay": String(!requireStream),
            "enableDirectStream": String(policy != .directOnly), "enableTranscoding": String(policy.allowsConversion),
            "allowVideoStreamCopy": "true", "allowAudioStreamCopy": "true",
        ]
        let limit = policy == .whenNeeded ? maxBitrate : nil
        if let mediaSource { parameters["mediaSourceId"] = mediaSource }
        if let limit { parameters["maxStreamingBitrate"] = String(limit) }
        if let audio { parameters["audioStreamIndex"] = String(audio) }
        if let captions { parameters["subtitleStreamIndex"] = String(captions) }
        let hybrid = enableMPV && !requireStream
        let path = "Items/\(film.itemID)/PlaybackInfo"
        let profile = Self.profile(enableMPV: hybrid)
        let data = try await request(path, parameters, post: profile)
        let info = try JSONDecoder().decode(Response.self, from: data)
        func plan(_ response: Response) throws -> Ticket {
            try resolve(film, info: response, audio: audio, captions: captions, requireStream: requireStream,
                        policy: policy, limit: limit, mediaSource: mediaSource, preferredSource: preferredSource,
                        enableMPV: hybrid, forcedOnly: forcedOnly, preferences: preferences)
        }
        let first = Result { try plan(info) }
        guard hybrid, account.source == .jellyfin, captions != -1 || mediaSource == nil,
              let source = Self.separateSubtitleSource(info, pinned: mediaSource, first: first) else {
            return try first.get()
        }

        // Jellyfin can reject a supported file because it would have to burn
        // in a sidecar. Negotiate the file independently. The normal caption
        // path still handles the original choice, including the indices
        // explicitly carried by Retry. Never override a refusal locally.
        try Task.checkCancellation()
        parameters["mediaSourceId"] = source.Id
        parameters["subtitleStreamIndex"] = "-1"
        do {
            let second = try await request(path, parameters, post: profile)
            try Task.checkCancellation()
            let reply = try JSONDecoder().decode(Response.self, from: second)
            guard let confirmed = Self.confirmDirectFile(source, reply: reply) else { return try first.get() }
            let candidate = try plan(confirmed)
            return candidate.direct ? candidate : try first.get()
        } catch {
            try Task.checkCancellation()
            if case .success(let original) = first, error as? PlaybackIssue == .unsupported { return original }
            throw error
        }
    }

    static func separateSubtitleSource(
        _ info: Response, pinned: String?, first: Result<Ticket, Error>
    ) -> Response.Stream? {
        switch first {
        case .success(let planned):
            // A remux drops embedded image captions. Prefer a confirmed
            // original if that would let the local decoder render them.
            guard !planned.direct, planned.captions.contains(where: {
                $0.id == planned.captionIndex && $0.bitmapFormat != nil
            }) else { return nil }
        case .failure(is AudioChoiceRequired):
            break
        case .failure(let error):
            guard let issue = error as? PlaybackIssue,
                  [.directRequired, .audioConversionRequired, .unsupported].contains(issue) else { return nil }
        }
        // Never reselect an edition on the strength of a subtitle retry.
        let sources = info.MediaSources.filter { pinned == nil || $0.Id == pinned }
        guard sources.count == 1, let source = sources.first, !source.Id.isEmpty,
              source.SupportsDirectPlay == false, let streams = source.MediaStreams,
              streams.contains(where: {
                  $0.Type == "Subtitle" && $0.IsExternal == true &&
                  ($0.IsTextSubtitleStream == false || $0.bitmapFormat != nil)
              }) else { return nil }
        return source
    }

    static func confirmDirectFile(_ original: Response.Stream, reply: Response) -> Response? {
        guard reply.MediaSources.count == 1, let file = reply.MediaSources.first,
              file.Id == original.Id, file.SupportsDirectPlay == true,
              file.Container == original.Container, file.RunTimeTicks == original.RunTimeTicks,
              file.VideoType == original.VideoType,
              file.MediaStreams == original.MediaStreams else { return nil }
        var confirmed = Response.Stream(
            Id: file.Id, Name: file.Name, Container: file.Container, RunTimeTicks: file.RunTimeTicks,
            SupportsDirectPlay: true, Bitrate: file.Bitrate, TranscodingUrl: file.TranscodingUrl,
            DefaultAudioStreamIndex: original.DefaultAudioStreamIndex,
            DefaultSubtitleStreamIndex: original.DefaultSubtitleStreamIndex, MediaStreams: file.MediaStreams)
        confirmed.VideoType = file.VideoType
        confirmed.SupportsTranscoding = file.SupportsTranscoding
        return Response(MediaSources: [confirmed], PlaySessionId: reply.PlaySessionId)
    }

    /// Compare metadata for every version before issuing a single media request.
    /// A track index is only meaningful on the version that supplied it.
    func resolve(
        _ film: Film, response data: Data, audio: Int? = nil, captions: Int? = nil, requireStream: Bool = false,
        policy: TranscodingPolicy = .never, limit: Int? = nil, mediaSource: String? = nil,
        preferredSource: String? = nil, enableMPV: Bool = false, forcedOnly: Bool = false,
        preferences: TrackSelection? = nil
    ) throws -> Ticket {
        let info = try JSONDecoder().decode(Response.self, from: data)
        return try resolve(film, info: info, audio: audio, captions: captions, requireStream: requireStream,
            policy: policy, limit: limit, mediaSource: mediaSource, preferredSource: preferredSource,
            enableMPV: enableMPV, forcedOnly: forcedOnly, preferences: preferences)
    }

    /// Shared version and track selection. A Plex URL here is only a planning
    /// placeholder. The selected part is leased through FileRelay before use.
    func resolve(
        _ film: Film, info: Response, audio: Int?, captions: Int?, requireStream: Bool,
        policy: TranscodingPolicy, limit: Int?, mediaSource: String?, preferredSource: String?,
        enableMPV: Bool, forcedOnly: Bool, preferences: TrackSelection?
    ) throws -> Ticket {
        let sources = info.MediaSources.filter { !$0.Id.isEmpty && (mediaSource == nil || $0.Id == mediaSource) }
        guard let initial = sources.first else { throw PlaybackIssue.missing }
        let pinned = mediaSource != nil || audio != nil || captions != nil
        let savedSource = sources.first { $0.Id == preferredSource }
        let first = pinned ? initial : (savedSource ?? initial)
        let session = info.PlaySessionId ?? ""
        var choices = [PlaybackVersion]()
        var candidates = [(ticket: Ticket, rank: Int)]()
        var primaryFailure: Error = PlaybackIssue.unsupported
        var baselineAudio: Track?
        var baselineText: Track?
        var missingAudioPreference = false
        var missingTextPreference = false
        var seen = Set<String>()
        for source in [first] + sources where seen.insert(source.Id).inserted {
            let primary = source.Id == first.Id
            if !primary && pinned { continue }
            let streams = source.MediaStreams ?? []
            let video = streams.first { $0.Type == "Video" }
            let sound = streams.filter { $0.Type == "Audio" }
            let text = streams.filter { $0.Type == "Subtitle" }
            let duration = source.RunTimeTicks.flatMap { $0 > 0 ? Double($0) / 10_000_000 : nil }
            let container = source.Container?.lowercased().split(separator: ",").first.map(String.init) ?? ""
            let label = source.Name.flatMap { value in
                value.count <= 100 && !value.contains(where: { "/\\?&=".contains($0) }) ? value : nil
            }
            func version(_ route: PlaybackReport.Route?) -> PlaybackVersion {
                PlaybackVersion(
                    id: source.Id, name: label, container: container, duration: duration, video: video,
                    audio: sound, bitrate: source.Bitrate, route: route)
            }
            let usePreferences = (film.position == 0 || mediaSource != nil) && audio == nil && captions == nil
            let match = usePreferences ? preferences?(sound, text) : nil
            let original = sound.first {
                $0.IsOriginal == true && !$0.commentary && !$0.audioDescription && $0.IsHearingImpaired != true
            }?.id
            let saved = sound.first { $0.id == source.DefaultAudioStreamIndex }
            let local = account.source == .jellyfin && primary && audio == nil
                ? rememberedAudio?.resolve(item: film, source: source.Id, duration: duration, tracks: sound) : nil
            let ordinary = sound.filter { !$0.commentary && !$0.audioDescription && $0.IsHearingImpaired != true }
            let standard = ordinary.first { $0.id == saved?.id } ?? ordinary.first { $0.IsDefault == true }
            let preferred = film.position > 0 ? saved?.id ?? original : original ?? standard?.id
            var wanted = audio ?? local ?? match?.audio ?? preferred ?? ordinary.first?.id ?? sound.first?.id
            var captionIndex = captions ?? match?.captions ?? source.DefaultSubtitleStreamIndex ?? -1
            if primary {
                baselineAudio = sound.first { $0.id == wanted }
                baselineText = text.first { $0.id == captionIndex }
                missingAudioPreference = match?.missing == true && match?.audio == nil
                missingTextPreference = match?.missing == true && match?.captions == nil
            }
            var preservesTracks = true
            if !primary {
                if let baselineAudio, !(missingAudioPreference && match?.audio != nil) {
                    if let other = sound.first(where: { $0.matchesRole(of: baselineAudio) }) {
                        wanted = other.id
                    } else {
                        preservesTracks = false
                    }
                }
                if !(missingTextPreference && match?.captions != nil) {
                    if let baselineText {
                        if let other = text.first(where: { $0.matchesRole(of: baselineText) }) {
                            captionIndex = other.id
                        } else {
                            preservesTracks = false
                        }
                    } else {
                        captionIndex = -1
                    }
                }
            }
            do {
                guard let video else { throw PlaybackIssue.videoConversionRequired }
                let formats = NativeFormats.device
                let overLimit = (policy == .whenNeeded || account.source == .plex) && (limit.map { (source.Bitrate ?? Int.max) > $0 } ?? false)
                // A disc may report the elementary stream container. A static
                // request still points at the image, not the selected title.
                let disc = account.source == .jellyfin && (container == "iso" ||
                    ["iso", "bluray", "dvd"].contains(source.VideoType?.lowercased() ?? ""))
                if disc {
                    guard policy != .directOnly else { throw PlaybackIssue.directRequired }
                    guard policy == .whenNeeded else { throw PlaybackIssue.videoConversionRequired }
                    guard source.SupportsTranscoding == true else { throw PlaybackIssue.unsupported }
                }
                let originalAllowed = !disc && source.SupportsDirectPlay == true && !requireStream && !overLimit
                let appleAudio = originalAllowed ? formats.directAudio(in: container, video: video) : []
                let mpv = originalAllowed && enableMPV && MPVFormats.containers.contains(container)
                    && MPVFormats.video.contains(video.Codec?.lowercased() ?? "")
                let directAudio = mpv ? appleAudio.union(MPVFormats.audio) : appleAudio
                let canDirect = !directAudio.isEmpty
                let copyableVideo =
                    !disc && formats.supportsProfile(video) && ["h264", "hevc"].contains(video.Codec?.lowercased() ?? "")
                if !canDirect && policy == .directOnly { throw PlaybackIssue.directRequired }
                let selected: Track?
                do {
                    selected = try policy.audioTrack(
                        sound, preferred: wanted, explicit: audio != nil || local != nil, native: canDirect ? directAudio : [])
                } catch PlaybackIssue.audioConversionRequired {
                    let alternatives = sound.filter {
                        (canDirect && directAudio.contains($0.Codec?.lowercased() ?? ""))
                            || (policy != .directOnly && copyableVideo && $0.canCopyAudio)
                    }
                    guard !alternatives.isEmpty else { throw PlaybackIssue.audioConversionRequired }
                    throw AudioChoiceRequired(tracks: alternatives, source: source.Id, captions: captionIndex)
                }
                if forcedOnly, captions == nil, match?.captions == nil {
                    captionIndex = Track.forcedSubtitle(for: selected, in: text) ?? -1
                }
                if account.source == .jellyfin, captions == nil,
                   let sidecar = text.first(where: { $0.id == captionIndex }),
                   sidecar.IsForced == true, sidecar.IsExternal == true, sidecar.bitmapFormat != nil,
                   let equivalent = text.first(where: {
                       $0.matchesRole(of: sidecar) && ($0.IsTextSubtitleStream == true ||
                           (mpv && $0.IsExternal != true && $0.bitmapFormat != nil))
                   }) {
                    captionIndex = equivalent.id
                }
                if captionIndex >= 0, !text.contains(where: { $0.id == captionIndex }) { throw PlaybackIssue.missing }
                let route: PlaybackReport.Route
                var engine = PlaybackEngine.avPlayer
                if canDirect && (selected.map { directAudio.contains($0.Codec?.lowercased() ?? "") } ?? true) {
                    route = .direct
                    let appleSound = selected.map { appleAudio.contains($0.Codec?.lowercased() ?? "") } ?? true
                    let nativeImage = text.contains {
                        $0.id == captionIndex && (($0.IsExternal != true && $0.IsTextSubtitleStream == false)
                            || (account.source == .jellyfin && $0.bitmapFormat != nil))
                    }
                    if mpv && (appleAudio.isEmpty || !appleSound || nativeImage) { engine = .mpv }
                } else {
                    route = try policy.route(
                        video: copyableVideo ? video.Codec : nil, sound: selected,
                        direct: false, exceedsLimit: overLimit)
                }
                if account.source == .jellyfin, source.SupportsTranscoding == false,
                   route == .transcode || route == .audioOnly { throw PlaybackIssue.unsupported }
                let url = account.source == .plex ? account.address : try playbackURL(
                    film.itemID, path: source.TranscodingUrl, route: route, source: source.Id,
                    session: session, audio: selected?.id, limit: limit, container: container)
                var choice = version(route)
                choice.engine = engine
                choice.exceedsBitrate = overLimit
                choices.append(choice)
                var item = film
                if let duration { item.duration = duration }
                let ticket = Ticket(
                    item: item, url: url, session: session, mediaSource: source.Id, route: route,
                    audio: sound, captions: text, audioIndex: selected?.id, captionIndex: captionIndex,
                    missingPreference: match?.missing ?? false, directAudioCodecs: engine == .mpv ? MPVFormats.audio : appleAudio,
                    engine: engine, supportsMPV: mpv && route == .direct)
                if !primary {
                    // Unknown runtimes, different edits and a saved version require an explicit choice.
                    guard savedSource == nil, preservesTracks, let initial = choices.first,
                        choice.sameTimeline(as: initial)
                    else { continue }
                }
                let rank: Int = switch route {
                case .direct: engine == .avPlayer ? 0 : 1
                case .remux: 2
                case .audioOnly: 3
                default: 4
                }
                candidates.append((ticket, rank + (ticket.missingPreference ? 5 : 0)))
            } catch {
                var disabled = version(nil)
                disabled.blockedBy = error is AudioChoiceRequired ? .audioConversionRequired : error as? PlaybackIssue
                choices.append(disabled)
                if primary { primaryFailure = error }
            }
        }
        // Jellyfin positions are per item. A position from another device
        // cannot tell us which cut was playing. Never guess on resume.
        if !pinned, film.position > 0, savedSource == nil, let initial = choices.first,
            choices.contains(where: { $0.route != nil }),
            preferredSource != nil || choices.contains(where: { !$0.sameTimeline(as: initial) })
        {
            throw VersionChoiceRequired(versions: choices, position: film.position)
        }
        guard var best = candidates.min(by: { $0.rank < $1.rank })?.ticket else {
            if choices.count > 1, choices.contains(where: { $0.route != nil }) {
                throw VersionChoiceRequired(versions: choices, position: film.position)
            }
            throw primaryFailure
        }
        best.versions = choices
        return best
    }

    /// Only request burn-in after local delivery fails, and only after the
    /// server approves the selected streams in the very same edition.
    public func renderedSubtitles(_ ticket: Ticket, policy: TranscodingPolicy, limit: Int?) async throws -> Ticket {
        guard ticket.canRenderBitmap(policy: policy) else { throw PlaybackIssue.unsupported }
        return try await convertedStream(ticket, route: .transcode, limit: limit, burn: ticket.captionIndex)
    }

    public func recoverOpening(_ ticket: Ticket, failure: PlaybackIssue, policy: TranscodingPolicy,
                               limit: Int?) async throws -> Ticket {
        guard let route = ticket.conversionAfterFailure(failure, policy: policy) else { throw failure }
        let burn = ticket.canRenderBitmap(policy: policy) ? ticket.captionIndex : nil
        return try await convertedStream(ticket, route: route, limit: policy == .whenNeeded ? limit : nil, burn: burn)
    }

    private func convertedStream(_ ticket: Ticket, route: PlaybackReport.Route, limit: Int?, burn: Int?) async throws -> Ticket {
        guard account.source == .jellyfin, account.owns(ticket.item.id) else { throw PlaybackIssue.unsupported }
        var parameters = [
            "userId": account.userID, "mediaSourceId": ticket.mediaSource,
            "enableDirectPlay": "false", "enableDirectStream": "false",
            "enableTranscoding": "true", "allowVideoStreamCopy": String(route == .audioOnly),
            "allowAudioStreamCopy": "false", "subtitleStreamIndex": String(burn ?? -1),
        ]
        if let index = ticket.audioIndex { parameters["audioStreamIndex"] = String(index) }
        if let limit { parameters["maxStreamingBitrate"] = String(limit) }
        let data = try await request("Items/\(ticket.item.itemID)/PlaybackInfo", parameters,
                                     post: Self.profile(enableMPV: false))
        try Task.checkCancellation()
        return try confirmedStream(ticket, reply: JSONDecoder().decode(Response.self, from: data),
                                   route: route, limit: limit, burn: burn)
    }

    func confirmedStream(_ ticket: Ticket, reply: Response, route: PlaybackReport.Route,
                         limit: Int?, burn: Int?) throws -> Ticket {
        guard route == .transcode || (route == .audioOnly && burn == nil), reply.MediaSources.count == 1,
              let file = reply.MediaSources.first, file.Id == ticket.mediaSource, file.SupportsTranscoding == true,
              let session = reply.PlaySessionId, !session.isEmpty, let streams = file.MediaStreams,
              streams.filter({ $0.Type == "Audio" }) == ticket.audio,
              streams.filter({ $0.Type == "Subtitle" }) == ticket.captions,
              streams.first(where: { $0.Type == "Video" }) == ticket.version?.video,
              file.RunTimeTicks.map({ Double($0) / 10_000_000 }) == ticket.version?.duration
        else { throw PlaybackIssue.unsupported }
        let url = try playbackURL(ticket.item.itemID, path: file.TranscodingUrl, route: route,
            source: file.Id, session: session, audio: ticket.audioIndex, limit: limit, burn: burn)
        var new = Ticket(item: ticket.item, url: url, session: session, mediaSource: file.Id, route: route,
            audio: ticket.audio, captions: ticket.captions, audioIndex: ticket.audioIndex, captionIndex: ticket.captionIndex)
        new.renderedCaption = burn != nil
        new.versions = ticket.versions
        if let index = new.versions.firstIndex(where: { $0.id == file.Id }) {
            new.versions[index].route = route
            new.versions[index].engine = .avPlayer
        }
        return new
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
        audio: Int?, limit: Int?, container: String = "mp4", burn: Int? = nil
    ) throws -> URL {
        var values = [
            "api_key": account.secret, "MediaSourceId": source, "DeviceId": account.id.uuidString,
            "PlaySessionId": session,
        ]
        if route == .direct {
            values["static"] = "true"
            let ext = MPVFormats.containers.contains(container) ? container : "mp4"
            return try HTTP.query(account.address.appending(path: "Videos/\(item)/stream.\(ext)"), values)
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
        if route == .transcode, let burn, burn >= 0 {
            values["SubtitleStreamIndex"] = String(burn)
            values["SubtitleMethod"] = "Encode"
        }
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

extension Ticket {
    /// A startup failure does not grant conversion permission. Copyable
    /// standard streams still take the existing remux path. A new HLS
    /// ticket cannot recursively qualify for another attempt.
    public func conversionAfterFailure(_ failure: PlaybackIssue, policy: TranscodingPolicy) -> PlaybackReport.Route? {
        guard direct, engine == .mpv, policy.allowsConversion, !url.isFileURL, lease == nil,
              let version, let video = version.video,
              [.unsupported, .startupTimeout, .unavailableAudio].contains(failure) else { return nil }
        let copyVideo = NativeFormats.device.supportsProfile(video) &&
            ["h264", "hevc"].contains(video.Codec?.lowercased() ?? "")
        let bitmap = captions.contains { $0.id == captionIndex && $0.bitmapFormat != nil }
        let highRate = (version.bitrate ?? 0) > 45_000_000
        let videoRisk = !copyVideo || video.DvProfile != nil || (highRate && failure == .startupTimeout)
        if policy == .whenNeeded, bitmap || (videoRisk && failure != .unavailableAudio) {
            return .transcode
        }
        if copyVideo, !bitmap, audioIndex != nil, failure == .unavailableAudio || !canRepackage {
            return .audioOnly
        }
        return nil
    }

    public func canRenderBitmap(policy: TranscodingPolicy) -> Bool {
        policy == .whenNeeded && !renderedCaption && !url.isFileURL && lease == nil &&
            captions.contains { $0.id == captionIndex && $0.bitmapFormat != nil }
    }

    public var equivalentOriginals: [PlaybackVersion] {
        guard let current = version, route == .audioOnly || route == .transcode else { return [] }
        return versions.filter { other in
            other.id != mediaSource && (other.route == .direct || other.route == .remux) && other.sameTimeline(as: current)
        }
    }

    public var compatibleAudio: [Track] {
        guard route == .audioOnly else { return [] }
        return audio.filter { $0.id != audioIndex && $0.canCopyAudio }
    }
}
