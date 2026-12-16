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
        return aliases[prefix] ?? Locale.Language(identifier: tag).languageCode?.identifier(.alpha3)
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
            return
                (pool.first { ($0.IsOriginal == true) == role.original }
                ?? pool.first { $0.IsDefault == true } ?? pool.first)?.id
        }
        let text = subtitle.flatMap { role in captions.first { Role($0) == role }?.id }
        let missing = (audio != nil && selected == nil) || (!subtitlesOff && text == nil)
        return (selected, subtitlesOff ? -1 : text, missing)
    }
}
