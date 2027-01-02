import AVFoundation
import VideoToolbox

public enum PlaybackEngine: String, Sendable {
    case avPlayer = "AVPlayer"
    case mpv = "MPV"
}

/// File formats consumed by MPV, never by Jellyfin's HLS copy profile.
/// The same lists drive both PlaybackInfo and local source selection.
enum MPVFormats {
    static let containers: Set<String> = [
        "mkv", "webm", "mp4", "m4v", "mov", "avi",
        "ts", "mpegts", "mts", "m2ts", "mpg", "mpeg", "vob",
    ]
    static let video: Set<String> = [
        "h264", "hevc", "av1", "vp8", "vp9", "mpeg1video", "mpeg2video", "mpeg4", "vc1", "prores", "mjpeg",
    ]
    static let audio: Set<String> = [
        "aac", "ac3", "eac3", "alac", "flac", "dts", "dca", "truehd", "mp2", "mp3", "opus", "vorbis",
        "pcm_s16le", "pcm_s24le", "pcm_s32le", "pcm_f32le", "pcm_bluray", "pcm_dvd",
    ]

    static func profile() -> String {
        let c = containers.sorted().joined(separator: ",")
        let v = video.sorted().joined(separator: ",")
        let a = audio.sorted().joined(separator: ",")
        return #"{"Type":"Video","Container":"\#(c)","VideoCodec":"\#(v)","AudioCodec":"\#(a)"}"#
    }
}

/// A direct file and a fragmented HLS stream have different compatibility
/// rules. In particular, accepting ALAC in a movie must not enable ALAC in
/// every server remux. Keep the two sets separate throughout negotiation.
struct NativeFormats: Sendable {
    let av1: Bool
    let mp4Audio: Set<String>
    let movAudio: Set<String>
    let movVideo: Set<String>
    let mp4Video: Set<String>

    static let device: Self = {
        func supports(_ type: String, _ codec: String) -> Bool {
            AVURLAsset.isPlayableExtendedMIMEType("video/\(type); codecs=\"\(codec)\"")
        }
        let av1 = VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1) && supports("mp4", "av01.0.08M.08")
        var mp4Video: Set<String> = ["h264", "hevc"]
        if av1 { mp4Video.insert("av1") }
        if supports("mp4", "mp4v.20.9") { mp4Video.insert("mpeg4") }
        var movVideo: Set<String> = ["h264", "hevc"]
        if supports("quicktime", "apcn") { movVideo.insert("prores") }
        if supports("quicktime", "mp4v.20.9") { movVideo.insert("mpeg4") }
        var mp4Audio: Set<String> = ["aac", "ac3", "eac3"]
        var movAudio = mp4Audio
        if supports("mp4", "alac") { mp4Audio.insert("alac") }
        if supports("mp4", "fLaC") { mp4Audio.insert("flac") }
        if supports("quicktime", "alac") { movAudio.insert("alac") }
        if supports("quicktime", "lpcm") { movAudio.formUnion(["pcm_s16le", "pcm_s24le"]) }
        return Self(av1: av1, mp4Audio: mp4Audio, movAudio: movAudio, movVideo: movVideo, mp4Video: mp4Video)
    }()

    var directProfiles: String {
        func profile(_ container: String, _ video: Set<String>, _ audio: Set<String>) -> String {
            let v = video.sorted().joined(separator: ",")
            let a = audio.sorted().joined(separator: ",")
            return #"{"Type":"Video","Container":"\#(container)","VideoCodec":"\#(v)","AudioCodec":"\#(a)"}"#
        }
        return profile("mp4,m4v", mp4Video, mp4Audio) + "," + profile("mov", movVideo, movAudio)
    }

    func directAudio(in container: String, video: Track) -> Set<String> {
        guard let codec = video.Codec?.lowercased(), supportsProfile(video) else { return [] }
        switch container {
        case "mov" where movVideo.contains(codec): return movAudio
        case "mp4", "m4v": return mp4Video.contains(codec) ? mp4Audio : []
        default: return []
        }
    }

    func supportsProfile(_ video: Track) -> Bool {
        let depth = video.BitDepth ?? 0
        let profile = video.Profile?.lowercased() ?? ""
        let pixels = video.PixelFormat?.lowercased() ?? ""
        let chroma = !pixels.contains("422") && !pixels.contains("444")
            && !profile.contains("4:2:2") && !profile.contains("4:4:4")
        switch video.Codec?.lowercased() {
        case "h264":
            return depth <= 8 && chroma && !profile.contains("10") && !pixels.contains("p10")
        case "hevc": return depth <= 10 && chroma && !profile.contains("12") && !pixels.contains("p12")
        case "av1": return av1 && depth <= 10 && chroma && (profile.isEmpty || profile == "main")
        default: return true
        }
    }
}

public struct PlaybackVersion: Sendable, Identifiable {
    public let id: String
    public let name: String?
    public let container: String
    public let duration: Double?
    public let video: Track?
    public let audio: [Track]
    public let bitrate: Int?
    public internal(set) var route: PlaybackReport.Route?
    public internal(set) var engine: PlaybackEngine = .avPlayer
    public internal(set) var exceedsBitrate = false
    public internal(set) var blockedBy: PlaybackIssue?

    public var explanation: String? {
        if let blockedBy { return blockedBy.localizedDescription }
        switch route {
        case .audioOnly: return "The selected audio cannot play unchanged. The server converts audio and copies video."
        case .transcode: return exceedsBitrate
            ? "The original bitrate is above the selected limit or unknown. The server converts video to enforce that limit."
            : "This video format or profile cannot play unchanged on the active player. The server converts video."
        case .remux: return "The server changes the container. Audio and video stay unchanged."
        default: return nil
        }
    }

    // Jellyfin has no guaranteed cut identifier. Treat edition markers in
    // source names as a reason to ask, even for equal running times.
    private var edition: Set<String> {
        let words = (name ?? "").lowercased().split { !$0.isLetter }.map(String.init)
        return Set(words).intersection([
            "director", "directors", "extended", "theatrical", "uncut", "unrated", "special",
            "alternative", "alternate", "final", "kinofassung", "langfassung", "kurzfassung",
            "kinoversion", "ungekürzt", "gekürzt", "zensiert",
        ])
    }

    public func sameTimeline(as other: PlaybackVersion) -> Bool {
        if id == other.id { return true }
        guard let duration, let otherDuration = other.duration else { return false }
        return abs(duration - otherDuration) <= 1 && edition == other.edition
    }
}

public struct VersionChoiceRequired: Error, Sendable {
    public let versions: [PlaybackVersion]
    public let position: Double
}

extension Track {
    func matchesRole(of other: Track) -> Bool {
        guard let language = Self.languageCode(Language), language == Self.languageCode(other.Language) else {
            return false
        }
        return (IsHearingImpaired == true) == (other.IsHearingImpaired == true)
            && commentary == other.commentary && audioDescription == other.audioDescription
            && (Type != "Subtitle" || (IsForced == true) == (other.IsForced == true))
    }
}
