import Foundation

extension Track {
    // Jellyfin versions without dedicated role flags expose these in the
    // track title. Only use explicit markers, never infer from channel count.
    private var roleTitle: String {
        [Title, DisplayTitle].compactMap { $0 }.joined(separator: " ").lowercased()
    }

    public var commentary: Bool {
        IsCommentary == true || roleTitle.contains("commentary") || roleTitle.contains("kommentar")
    }

    public var audioDescription: Bool {
        guard Type == "Audio" else { return false }
        let title = roleTitle
        return IsVisualImpaired == true || title.contains("audio description") || title.contains("audiodeskription")
            || title.contains("descriptive audio") || title.contains("hörfilm")
    }

    public var bitmapFormat: String? {
        guard Type == "Subtitle" else { return nil }
        switch Codec?.lowercased() {
        case "pgssub", "hdmv_pgs_subtitle", "pgs", "sup": return "pgssub"
        case "dvdsub", "dvd_subtitle", "vobsub": return "dvdsub"
        default: return nil
        }
    }

    public static func forcedSubtitle(for audio: Track?, in captions: [Track]) -> Int? {
        guard let language = languageCode(audio?.Language) else { return nil }
        return captions.first {
            $0.Type == "Subtitle" && $0.IsForced == true && !$0.commentary && languageCode($0.Language) == language
        }?.id
    }

    /// Matroska files often use ISO 639-2/B while AVFoundation returns BCP 47.
    public static func languageCode(_ value: String?) -> String? {
        guard let value else { return nil }
        let tag = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !tag.isEmpty, tag != "und" else { return nil }
        let prefix = String(tag.prefix { $0 != "-" && $0 != "_" })
        let aliases = [
            "ger": "deu", "fre": "fra", "dut": "nld", "cze": "ces", "chi": "zho", "gre": "ell",
            "rum": "ron", "slo": "slk", "wel": "cym", "alb": "sqi", "arm": "hye", "baq": "eus",
            "bur": "mya", "geo": "kat", "ice": "isl", "mac": "mkd", "mao": "mri", "may": "msa",
            "per": "fas", "tib": "bod",
        ]
        if let code = aliases[prefix] { return code }
        #if !KATER_IOS15
        return Locale.Language(identifier: tag).languageCode?.identifier(.alpha3)
        #else
        return prefix.count == 3 ? prefix : legacyLanguageCodes[prefix]
        #endif
    }

    #if KATER_IOS15
    // ISO 639-1 to 639-2/T, using the same identifiers as Locale.Language.
    private static let legacyLanguageCodes: [String: String] = {
        let pairs = """
        aaaar ababk aeave afafr akaka amamh anarg arara asasm avava ayaym azaze babak bebel bgbul
        bibis bmbam bnben bobod brbre bsbos cacat ceche chcha cocos crcre csces cuchu cvchv cycym
        dadan dedeu dvdiv dzdzo eeewe elell eneng eoepo esspa etest eueus fafas ffful fifin fjfij
        fofao frfra fyfry gagle gdgla glglg gngrn guguj gvglv hahau heheb hihin hohmo hrhrv hthat
        huhun hyhye hzher iaina idind ieile igibo iiiii ikipk ioido isisl itita iuiku jajpn jvjav
        kakat kgkon kikik kjkua kkkaz klkal kmkhm knkan kokor krkau kskas kukur kvkom kwcor kykir
        lalat lbltz lglug lilim lnlin lolao ltlit lulub lvlav mgmlg mhmah mimri mkmkd mlmal mnmon
        mrmar msmsa mtmlt mymya nanau nbnob ndnde nenep ngndo nlnld nnnno nonor nrnbl nvnav nynya
        ococi ojoji omorm orori ososs papan pipli plpol pspus ptpor quque rmroh rnrun roron rurus
        rwkin sasan scsrd sdsnd sesme sgsag sisin skslk slslv smsmo snsna sosom sqsqi srsrp ssssw
        stsot susun svswe swswa tatam tetel tgtgk ththa titir tktuk tntsn toton trtur tstso tttat
        twtwi tytah uguig ukukr ururd uzuzb veven vivie vovol wawln wowol xhxho yiyid yoyor zazha
        zhzho zuzul
        """
        return Dictionary(uniqueKeysWithValues: pairs.split(whereSeparator: { $0.isWhitespace }).map {
            (String($0.prefix(2)), String($0.suffix(3)))
        })
    }()
    #endif
}

/// A language preference alone cannot distinguish two unlabeled tracks, or
/// stereo and surround mixes of the same role. This choice stays in the
/// account's local shelf and is never applied to a different stream list.
public struct SavedAudioTrack: Codable, Equatable, Sendable {
    private let item: String
    private let source: String
    private let tracks: [Track]
    private let index: Int
    private let duration: Double

    public init?(_ ticket: Ticket) {
        guard let index = ticket.audioIndex,
              let selected = ticket.audio.first(where: { $0.id == index }),
              ticket.audio.count > 1, ticket.item.duration > 0,
              Track.languageCode(selected.Language) == nil ||
                ticket.audio.contains(where: { $0.id != index && $0.matchesRole(of: selected) })
        else { return nil }
        item = ticket.item.id
        source = ticket.mediaSource
        tracks = ticket.audio
        self.index = index
        duration = ticket.item.duration
    }

    func resolve(item: Film, source: String, duration: Double?, tracks: [Track]) -> Int? {
        guard self.item == item.id, self.source == source, self.tracks == tracks,
              self.duration == (duration ?? item.duration) else { return nil }
        return index
    }
}

/// A new episode can reorder streams. Never carry a numerical stream index between titles.
public struct TrackPreference: Codable, Equatable, Sendable {
    private struct Role: Codable, Equatable, Sendable {
        let language: String
        let forced: Bool
        let descriptive: Bool
        let original: Bool
        let commentary: Bool?
        let audioDescription: Bool?

        init?(_ track: Track?) {
            guard let track, let code = Track.languageCode(track.Language) else { return nil }
            language = code
            forced = track.IsForced == true
            descriptive = track.IsHearingImpaired == true
            original = track.IsOriginal == true
            commentary = track.commentary ? true : nil
            audioDescription = track.audioDescription ? true : nil
        }
    }

    private let audio: Role?
    private let subtitle: Role?
    private let subtitlesOff: Bool

    public init(audio: Track?, subtitle: Track?) {
        self.audio = Role(audio)
        self.subtitle = Role(subtitle)
        self.subtitlesOff = subtitle == nil
    }

    public func resolve(audio tracks: [Track], captions: [Track]) -> (audio: Int?, captions: Int?, missing: Bool) {
        let selected = audio.flatMap { role -> Int? in
            // Some releases omit the original flag or use a different stream order.
            guard let code = Track.languageCode(role.language) else { return nil }
            let candidates = tracks.filter { track in
                guard let other = Role(track) else { return false }
                return other.language == code && other.descriptive == role.descriptive
                    && other.commentary == role.commentary && other.audioDescription == role.audioDescription
            }
            // Some releases toggle the forced flag on an ordinary audio track.
            // Prefer a matching flag, but never let that alone change the language.
            let matching = candidates.filter { ($0.IsForced == true) == role.forced }
            let pool = matching.isEmpty ? candidates : matching
            let original = pool.filter { ($0.IsOriginal == true) == role.original }
            let ranked = original.isEmpty ? pool : original
            return (ranked.first { $0.IsDefault == true } ?? ranked.first)?.id
        }
        let text = subtitle.flatMap { role in captions.first { Role($0) == role }?.id }
        let missing = (audio != nil && selected == nil) || (!subtitlesOff && text == nil)
        return (selected, subtitlesOff ? -1 : text, missing)
    }
}
