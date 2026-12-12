import Foundation

/// A new episode can reorder streams. Never carry a numerical stream index between titles.
public struct TrackPreference: Codable, Equatable, Sendable {
    private struct Role: Codable, Equatable, Sendable {
        let language: String
        let forced: Bool
        let descriptive: Bool
        let original: Bool

        init?(_ track: Track?) {
            guard let track, let language = track.Language, !language.isEmpty, language != "und" else { return nil }
            self.language =
                Locale.Language(identifier: language).languageCode?.identifier(.alpha3) ?? language.lowercased()
            forced = track.IsForced == true
            descriptive = track.IsHearingImpaired == true
            original = track.IsOriginal == true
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
        let selected = audio.flatMap { role in tracks.first { Role($0) == role }?.id }
        let text = subtitle.flatMap { role in captions.first { Role($0) == role }?.id }
        let missing = (audio != nil && selected == nil) || (!subtitlesOff && text == nil)
        return (selected, subtitlesOff ? -1 : text, missing)
    }
}
