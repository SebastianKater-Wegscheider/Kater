// SPDX-License-Identifier: MPL-2.0
#if os(iOS) && !KATER_IOS15
    import Foundation
    import MediaCore

    /// A dashboard row represents a particular saved edition. Old rows must
    /// never stream a replacement when a download is removed or changed.
    struct MobileMusicCopy: Sendable {
        let id: MusicID
        let name: String
        let tracks: [MediaCore.MusicTrack]

        @MainActor
        static func available(in music: MusicPlayback) -> [Self] {
            #if KATER_TEST || (DEBUG && targetEnvironment(simulator))
                guard music.issue != .reauthenticate, music.issue != .forbidden,
                    let scope = music.accounts.client?.scope else { return [] }
                return music.accounts.downloads.collections.compactMap { group in
                    guard group.complete, !group.available.isEmpty, group.id.scope == scope else { return nil }
                    return Self(id: group.id, name: group.selection.name, tracks: group.available)
                }
            #else
                return []
            #endif
        }

        @MainActor
        func current(in music: MusicPlayback) -> Bool {
            #if KATER_TEST || (DEBUG && targetEnvironment(simulator))
                guard let stored = Self.available(in: music).first(where: { $0.id == id }),
                    stored.tracks.count == tracks.count else { return false }
                return zip(stored.tracks, tracks).allSatisfy { saved, selected in
                    saved.id == selected.id && saved.localCopy != nil && saved.localCopy == selected.localCopy
                }
            #else
                return false
            #endif
        }
    }

    /// A selection lives for one interaction. Neither the system nor an old
    /// dashboard row receives a provider client, stream address or credential.
    enum MobileAudioItem: Sendable {
        case queue(MusicID)
        case song(MediaCore.MusicTrack)
        case playlist(MusicPlaylist)
        case album(MusicAlbum)
        case downloaded(MobileMusicCopy)
        case book(Audiobook, source: UUID)

        var title: String {
            switch self {
            case .album(let album): album.name
            case .playlist(let playlist): playlist.name
            case .downloaded(let copy): copy.name
            case .song(let song): song.title
            case .book(let book, _): book.title
            case .queue: ""
            }
        }

        var description: String {
            var labels = [title]
            switch self {
            case .album(let album):
                if let artist = album.artist { labels.append(artist) }
                if let year = album.year { labels.append(String(year)) }
            case .book(let book, _):
                labels += [book.author, book.narrator].compactMap { $0 }
            case .downloaded(let copy):
                if copy.id.kind == .album, let artist = copy.tracks.first?.artist { labels.append(artist) }
            default: break
            }
            return labels.joined(separator: " · ")
        }
    }

    /// The phone owns playback even if a command arrives before its first window.
    @MainActor
    struct MobileAudioAction {
        enum Kind { case album, playlist, book }
        enum Failure: Error { case unavailable, ambiguous }

        private let library: Library
        private let playback: Playback
        private let listener: Listening
        private let profile: UUID
        private let musicSource: LibraryScope?
        private let reader: UUID?
        private let priorMusic: UUID
        private let priorBook: UUID
        private let priorVideo: String?
        private let token = UUID()
        private static var latest: UUID?

        static func permitted(_ library: Library) -> Bool {
            library.restored && !library.selectingProfile && !library.switching && !library.profile.protected
        }

        init(library: Library, playback: Playback) throws {
            guard Self.permitted(library) else { throw Failure.unavailable }
            self.library = library
            self.playback = playback
            listener = library.listening
            profile = library.profile.id
            musicSource = library.music.accounts.selected?.scope
            reader = library.music.accounts.client?.readerID
            priorMusic = library.music.generation
            priorBook = listener.generation
            priorVideo = playback.selectedChannelID ?? playback.choice?.filmID
            Self.latest = token
        }

        private func validate() throws {
            try Task.checkCancellation()
            guard Self.latest == token, Self.permitted(library), library.profile.id == profile,
                library.listening === listener, library.music.generation == priorMusic,
                listener.generation == priorBook, library.music.accounts.selected?.scope == musicSource,
                reader == library.music.accounts.client?.readerID,
                playback.selectedChannelID ?? playback.choice?.filmID == priorVideo
            else { throw Failure.unavailable }
        }

        static func normalized(_ name: String) -> String {
            name.folding(options: [.caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
                .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }

        static func books(_ listener: Listening) -> [Audiobook] {
            guard listener.enabled, listener.connection != nil, listener.catalogueIssue != .rejected else { return [] }
            let downloads = listener.availableBooks
            if listener.catalogueIssue != nil { return downloads }
            let local = Set(downloads.map(\.recording))
            return downloads + listener.books.filter { !local.contains($0.recording) }
        }

        func resolve(_ kind: Kind, name: String?) async throws -> [MobileAudioItem] {
            try validate()
            let query = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let key = Self.normalized(query)
            let items: [MobileAudioItem]
            switch kind {
            case .book:
                guard let source = listener.connection?.connection else { throw Failure.unavailable }
                let available = Self.books(listener)
                if key.isEmpty {
                    guard let book = listener.current ?? Audiobook.lastInProgress(in: available),
                        available.contains(where: { $0.recording.matches(book.recording) }) else { throw Failure.unavailable }
                    return [.book(book, source: source)]
                }
                items = available.map { .book($0, source: source) }
            case .album, .playlist:
                guard !key.isEmpty, query.count <= 256, let client = library.music.accounts.client,
                    client.scope == musicSource else { throw Failure.unavailable }
                // Only the selected, authenticated personal library. Never
                // consult discovery, remote catalogues or request services.
                do {
                    if kind == .album {
                        let result = try await client.search(query, offset: 0, limit: 100)
                        items = result.albums.map(MobileAudioItem.album)
                    } else {
                        items = try await client.playlists().filter { $0.reportedCount != 0 }.map(MobileAudioItem.playlist)
                    }
                } catch let error as MusicLibraryError where [.offline, .timeout, .server].contains(error) {
                    try validate()
                    let target: MusicID.Kind = kind == .album ? .album : .playlist
                    items = MobileMusicCopy.available(in: library.music)
                        .filter { $0.id.kind == target }.map(MobileAudioItem.downloaded)
                }
            }
            try validate()
            let matches = items.filter { Self.normalized($0.title) == key }
            guard !matches.isEmpty else { throw Failure.unavailable }
            // Never invent an ordering to distinguish identical recordings.
            guard Set(matches.map { Self.normalized($0.description) }).count == matches.count
            else { throw Failure.ambiguous }
            return matches
        }

        func play(_ item: MobileAudioItem) async throws {
            try validate()
            let music = library.music
            switch item {
            case .book(let selected, let source):
                guard source == listener.connection?.connection, listener.conflict == nil,
                    let book = Self.books(listener).first(where: { $0.recording.matches(selected.recording) })
                else { throw Failure.unavailable }
                if playback.choice != nil { playback.stop() }
                listener.start(book)
                guard listener.current?.recording.matches(book.recording) == true else { throw Failure.unavailable }
            case .queue(let id):
                guard let client = music.accounts.client(for: id.scope.id), client.scope == id.scope,
                    music.current?.id == id, music.issue != .reauthenticate, music.issue != .forbidden
                else { throw Failure.unavailable }
                if !music.playing && !music.loading { music.play() }
            case .song(let song):
                try await start([song], collection: nil)
            case .downloaded(let copy):
                try await start(copy.tracks, collection: nil, copy: copy)
            case .album(let album):
                guard album.id.scope == musicSource, let client = music.accounts.client else { throw Failure.unavailable }
                let tracks = try await client.tracks(in: album.id)
                try await start(tracks, collection: .album(album))
            case .playlist(let playlist):
                guard playlist.id.scope == musicSource, let client = music.accounts.client else { throw Failure.unavailable }
                let rows = try await client.entries(in: playlist.id)
                guard playlist.reportedCount.map({ $0 == rows.count }) ?? true else { throw Failure.unavailable }
                try await start(rows.map(\.track), collection: .playlist(playlist))
            }
        }

        private func start(_ tracks: [MediaCore.MusicTrack], collection: MusicCollection?,
                           copy: MobileMusicCopy? = nil) async throws {
            try validate()
            guard let first = tracks.first, let client = library.music.accounts.client,
                tracks.allSatisfy({ $0.id.kind == .track && $0.id.scope == client.scope })
            else { throw Failure.unavailable }
            // Probe the chosen file before replacing the current queue. Reuse
            // this stream for playback so a successful lookup opens it once.
            if let copy, !copy.current(in: library.music) { throw Failure.unavailable }
            let prepared = try await library.music.accounts.stream(first, using: client)
            try validate()
            if let copy, !copy.current(in: library.music) { throw Failure.unavailable }
            library.music.start(tracks, at: 0, collection: collection, prepared: prepared)
            guard library.music.current?.id == first.id else { throw Failure.unavailable }
        }
    }
#endif
