// SPDX-License-Identifier: MPL-2.0
#if os(iOS) && !KATER_IOS15
    import AppIntents
    import Foundation

    private enum ListeningShortcutError: LocalizedError {
        case choose, unavailable

        var errorDescription: String? {
            let locale = Languages.current
            switch self {
            case .choose: return locale.label("Several recordings match. Choose one in Kater.")
            case .unavailable: return locale.label("This selection is unavailable. Your queue is unchanged.")
            }
        }
    }

    /// The system stores the generic action and any words the user supplies.
    /// No entity index, library suggestions or listening history are donated.
    @MainActor
    private func listen(
        _ kind: MobileAudioAction.Kind, name: String?,
        choose: ([String]) async throws -> String
    ) async throws {
        let session = MobileSession.shared
        await session.restore()
        let action: MobileAudioAction
        let matches: [MobileAudioItem]
        do {
            action = try MobileAudioAction(library: session.library, playback: session.playback)
            matches = try await action.resolve(kind, name: name)
        } catch MobileAudioAction.Failure.ambiguous {
            throw ListeningShortcutError.choose
        } catch {
            throw ListeningShortcutError.unavailable
        }
        let selected: MobileAudioItem
        if matches.count == 1 {
            selected = matches[0]
        } else {
            let choice = try await choose(matches.map(\.description))
            guard let item = matches.first(where: { $0.description == choice }) else {
                throw ListeningShortcutError.choose
            }
            selected = item
        }
        do { try await action.play(selected) }
        catch { throw ListeningShortcutError.unavailable }
    }

    struct PlayKaterAlbum: AudioPlaybackIntent {
        static let title: LocalizedStringResource = "Play Album"
        @Parameter(title: "Album", requestValueDialog: "Which album?") var album: String

        @MainActor func perform() async throws -> some IntentResult {
            try await listen(.album, name: album) { choices in
                try await $album.requestDisambiguation(among: choices, dialog: "Which recording?")
            }
            return .result()
        }
    }

    struct PlayKaterPlaylist: AudioPlaybackIntent {
        static let title: LocalizedStringResource = "Play Playlist"
        @Parameter(title: "Playlist", requestValueDialog: "Which playlist?") var playlist: String

        @MainActor func perform() async throws -> some IntentResult {
            try await listen(.playlist, name: playlist) { choices in
                try await $playlist.requestDisambiguation(among: choices, dialog: "Which playlist?")
            }
            return .result()
        }
    }

    struct ResumeKaterBook: AudioPlaybackIntent {
        static let title: LocalizedStringResource = "Resume Audiobook"
        @Parameter(title: "Audiobook") var book: String?

        @MainActor func perform() async throws -> some IntentResult {
            try await listen(.book, name: book) { choices in
                try await $book.requestDisambiguation(among: choices, dialog: "Which audiobook?")
            }
            return .result()
        }
    }

    struct ListeningShortcuts: AppShortcutsProvider {
        static var appShortcuts: [AppShortcut] {
            AppShortcut(intent: PlayKaterAlbum(), phrases: ["Play an album in \(.applicationName)"],
                        shortTitle: "Play Album", systemImageName: "square.stack")
            AppShortcut(intent: PlayKaterPlaylist(), phrases: ["Play a playlist in \(.applicationName)"],
                        shortTitle: "Play Playlist", systemImageName: "music.note.list")
            AppShortcut(intent: ResumeKaterBook(), phrases: ["Resume my audiobook in \(.applicationName)"],
                        shortTitle: "Resume Audiobook", systemImageName: "book.closed")
        }
    }
#endif
