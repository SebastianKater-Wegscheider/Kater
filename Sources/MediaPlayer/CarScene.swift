#if os(iOS)
    import CarPlay
    import CoreMedia
    import MediaCore
    import Observation

    /// CarPlay owns the presentation. A car that supports video can still
    /// withdraw the picture at any moment without requiring another tune.
    @MainActor
    final class CarScene: UIResponder, CPTemplateApplicationSceneDelegate, CPSessionConfigurationDelegate {
        private var configuration: CPSessionConfiguration?
        private var menu: CarMenu?
        private var revision = UUID()
        private let root = CPListTemplate(title: "Kater", sections: [])

        func templateApplicationScene(
            _ scene: CPTemplateApplicationScene, didConnect interfaceController: CPInterfaceController
        ) {
            let session = MobileSession.shared
            let config = CPSessionConfiguration(delegate: self)
            configuration = config
            let supportsVideo: Bool
            if #available(iOS 27, *) { supportsVideo = config.supportsVideoPlayback } else { supportsVideo = false }
            menu = CarMenu(library: session.library, playback: session.playback, video: supportsVideo)
            menu?.showNowPlaying = { [weak interfaceController] in
                guard let interfaceController, interfaceController.topTemplate !== CPNowPlayingTemplate.shared else { return }
                interfaceController.pushTemplate(CPNowPlayingTemplate.shared, animated: true, completion: nil)
            }
            refresh()
            interfaceController.setRootTemplate(root, animated: false, completion: nil)
            Task { await session.restore() }
        }

        func templateApplicationScene(
            _ scene: CPTemplateApplicationScene,
            didDisconnectInterfaceController interfaceController: CPInterfaceController
        ) {
            revision = UUID()
            menu?.disconnect()
            configuration = nil
            menu = nil
            root.updateSections([])
        }

        func sessionConfiguration(
            _ sessionConfiguration: CPSessionConfiguration,
            limitedUserInterfacesChanged interfaces: CPLimitableUserInterface
        ) {
            refresh()
        }

        private func refresh() {
            guard let menu, let configuration else { return }
            revision = UUID()
            let current = revision
            let limited = configuration.limitedUserInterfaces.contains(.lists)
            withObservationTracking {
                let locale = Languages.current
                let rows = menu.sections(limit: min(CPListTemplate.maximumItemCount, limited ? 4 : 10),
                                         sectionLimit: CPListTemplate.maximumSectionCount)
                let locked = menu.library.selectingProfile || menu.library.profile.protected
                root.showsSpinnerWhileEmpty = menu.loading && !locked
                root.emptyViewTitleVariants = [root.showsSpinnerWhileEmpty
                    ? locale.label("Loading…") : locale.label("No media available")]
                root.emptyViewSubtitleVariants = [locked
                    ? locale.label("Check your profile on iPhone while parked.")
                    : locale.label("Set up a source on your iPhone while parked.")]
                root.updateSections(rows)
            } onChange: { [weak self] in
                Task { @MainActor in
                    guard let self, self.revision == current else { return }
                    self.refresh()
                }
            }
        }
    }

    /// Keep a short list. Re-resolve the row by identifier when tapped so
    /// stale rows cannot reopen a removed source or retain account secrets.
    @Observable @MainActor
    final class CarMenu {
        let library: Library
        let playback: Playback
        let video: Bool

        init(library: Library, playback: Playback, video: Bool) {
            self.library = library
            self.playback = playback
            self.video = video
        }

        @ObservationIgnored var showNowPlaying: (() -> Void)?
        @ObservationIgnored private var connected = true
        @ObservationIgnored private var lookup: Task<Void, Never>?
        @ObservationIgnored private var selection: Task<Void, Never>?
        @ObservationIgnored private var requested: UUID?
        @ObservationIgnored private var artwork: [RowID: Task<UIImage?, Never>] = [:]
        private var musicShelf: Shelf?
        private var failed: RowID?

        private struct Shelf {
            let reader: UUID
            let playlists: [MusicPlaylist]
            let favourites: [MediaCore.MusicTrack]
            let retry: Bool
        }

        private enum RowID: Hashable {
            case book(UUID, Audiobook.Recording)
            case music(MusicID)
        }

        func disconnect() {
            connected = false
            lookup?.cancel()
            selection?.cancel()
            for task in artwork.values { task.cancel() }
            artwork.removeAll()
            musicShelf = nil
            showNowPlaying = nil
        }

        var loading: Bool {
            !library.selectingProfile && (!library.restored || (requested != nil && musicShelf == nil))
        }

        /// Only metadata is read when a car connects. Never open a stream
        /// until the driver chooses an item or sends a playback command.
        private func musicRows() -> Shelf? {
            guard let client = library.music.accounts.client, library.music.issue != .reauthenticate,
                library.music.issue != .forbidden else {
                lookup?.cancel()
                requested = nil
                return nil
            }
            if requested != client.readerID {
                lookup?.cancel()
                requested = client.readerID
                lookup = Task { [weak self] in
                    #if KATER_TEST || DEBUG
                        async let playlists = try? client.playlists()
                        async let favourites = try? client.favouriteSongs()
                        let (lists, songs) = await (playlists, favourites)
                    #else
                        let lists = try? await client.playlists()
                        let songs: [MediaCore.MusicTrack]? = nil
                    #endif
                    guard let self, !Task.isCancelled, self.connected,
                        MobileAudioAction.permitted(self.library),
                        self.library.music.accounts.client?.readerID == client.readerID else { return }
                    self.musicShelf = Shelf(reader: client.readerID,
                        playlists: (lists ?? []).filter { $0.reportedCount != 0 },
                        favourites: songs ?? [], retry: lists == nil)
                }
            }
            return musicShelf?.reader == client.readerID ? musicShelf : nil
        }

        private func retry() -> CPListItem {
            let locale = Languages.current
            let item = CPListItem(text: locale.label("Try Again"), detailText: locale.label("Music is unavailable."))
            item.handler = { [weak self] _, done in
                Task { @MainActor in
                    self?.requested = nil
                    self?.musicShelf = nil
                    done()
                }
            }
            return item
        }

        func sections(limit: Int, sectionLimit: Int) -> [CPListSection] {
            guard connected, MobileAudioAction.permitted(library), limit > 0, sectionLimit > 0 else { return [] }
            let locale = Languages.current
            let music = library.music
            let listener = library.listening
            let shelf = musicRows()
            var groups: [(String, [CPListItem])] = []
            var resume: [CPListItem] = []
            var downloads: [CPListItem] = []
            if let source = listener.connection?.connection {
                let books = MobileAudioAction.books(listener)
                let latest = listener.current ?? Audiobook.lastInProgress(in: books)
                if let latest, books.contains(where: { $0.recording.matches(latest.recording) }) {
                    resume.append(bookRow(latest, source: source))
                }
                downloads = listener.availableBooks.lazy.filter { latest?.recording.matches($0.recording) != true }
                    .prefix(limit).map { self.bookRow($0, source: source) }
            }
            if let track = music.current, music.accounts.client(for: track.id.scope.id)?.scope == track.id.scope,
                music.issue != .reauthenticate, music.issue != .forbidden {
                let current = songRow(track, resume: true)
                resume.insert(current, at: music.visible ? 0 : resume.count)
            }
            groups.append((locale.label("Continue Listening"), resume))

            let favourites = available(library.favourites)
            let live = favourites.isEmpty ? Array(available(library.channels).prefix(1)) : favourites
            let channels = Array(live.prefix(min(6, limit)))
            let ids = channels.map(\.id)
            let stations = channels.compactMap { channel -> CPListItem? in
                guard let account = library.account(for: channel) else { return nil }
                return row(.channel(channel, account), id: channel.id, order: ids)
            }
            groups.append((favourites.isEmpty ? locale.label("Live TV") : locale.label("Favourites"), stations))

            let copies = MobileMusicCopy.available(in: music)
            let stored = Set(copies.map(\.id))
            if let shelf {
                if shelf.retry {
                    groups.append((locale.label("Music"), [retry()]))
                } else {
                    let lists = shelf.playlists.filter { !stored.contains($0.id) }
                    groups.append((locale.label("Playlists"), lists.prefix(limit).map(playlistRow)))
                }
            }
            let offline = copies.prefix(limit).map { copy in
                audioRow(.downloaded(copy), id: .music(copy.id), title: copy.name,
                         detail: locale.label(copy.id.kind == .album ? "Album" : "Playlist"),
                         symbol: copy.id.kind == .album ? "square.stack" : "music.note.list")
            }
            downloads = offline + downloads
            groups.append((locale.label("Downloads"), downloads))
            if let shelf {
                var seen = Set<MusicID>()
                if let id = music.current?.id { seen.insert(id) }
                let tracks = (shelf.favourites + music.saved).filter {
                    $0.id.scope == music.accounts.selected?.scope && seen.insert($0.id).inserted
                }.prefix(limit)
                groups.append((locale.label("Saved Songs"), tracks.map { songRow($0, resume: false) }))
            }
            if video {
                let films = library.resumed.lazy.compactMap { film -> CPListItem? in
                    guard let account = self.library.account(for: film), self.library.failures[account.id] != .rejected
                    else { return nil }
                    return self.row(.film(film, account), id: film.id, order: [])
                }
                groups.append((locale.label("Continue Watching"), Array(films.prefix(min(4, limit)))))
            }

            // Give each available activity one place before adding a second
            // row from any group. A short playlist must not displace live audio.
            let active = groups.filter { !$0.1.isEmpty }
            guard !active.isEmpty else { return [] }
            var counts = Array(repeating: 0, count: active.count)
            var remaining = limit
            while remaining > 0 {
                let before = remaining
                for index in active.indices where remaining > 0 && counts[index] < active[index].1.count {
                    counts[index] += 1
                    remaining -= 1
                }
                if remaining == before { break }
            }
            var sections: [CPListSection] = []
            for index in active.indices where counts[index] > 0 {
                if sections.count == sectionLimit - 1 && counts.dropFirst(index + 1).contains(where: { $0 > 0 }) {
                    let rows = active.indices.dropFirst(index).flatMap { active[$0].1.prefix(counts[$0]) }
                    sections.append(CPListSection(items: rows))
                    break
                }
                sections.append(CPListSection(items: Array(active[index].1.prefix(counts[index])),
                                              header: active[index].0, sectionIndexTitle: nil))
            }
            return sections
        }

        private func bookRow(_ book: Audiobook, source: UUID) -> CPListItem {
            let audio = library.listening
            let current = audio.current?.recording.matches(book.recording) == true
            let problem = current && audio.conflict != nil
            let locale = Languages.current
            var detail = book.author
            if problem { detail = locale.label("Choose a position on iPhone while parked.") }
            else if let seconds = book.progress?.resume, seconds > 0, seconds < book.duration, book.duration.isFinite {
                let time = Duration.seconds(book.duration - seconds).formatted(
                    .units(allowed: [.hours, .minutes], width: .abbreviated, fractionalPart: .hide(rounded: .up)).locale(locale))
                detail = String(format: locale.label("%@ left"), time)
            }
            let row = audioRow(.book(book, source: source), id: .book(source, book.recording),
                title: book.title, detail: detail, symbol: "book.closed.fill",
                playing: current && audio.playing, busy: current && audio.loading,
                issue: current && audio.issue != nil, seconds: book.progress?.resume ?? 0, duration: book.duration)
            if problem { row.isEnabled = false }
            return row
        }

        private func songRow(_ track: MediaCore.MusicTrack, resume: Bool) -> CPListItem {
            let music = library.music
            let active = resume && music.visible
            return audioRow(resume ? .queue(track.id) : .song(track), id: .music(track.id),
                title: track.title, detail: track.artist, symbol: "music.note", art: track.artwork,
                playing: active && music.playing, busy: active && music.loading,
                issue: active && music.issue != nil, seconds: resume ? music.queue.elapsed : 0,
                duration: Double(track.seconds ?? 0))
        }

        private func playlistRow(_ playlist: MusicPlaylist) -> CPListItem {
            audioRow(.playlist(playlist), id: .music(playlist.id), title: playlist.name,
                     detail: nil, symbol: "music.note.list", art: playlist.artwork)
        }

        private func audioRow(_ selection: MobileAudioItem, id: RowID, title: String, detail: String?,
            symbol: String, art: MusicID? = nil, playing: Bool = false, busy: Bool = false, issue: Bool = false,
            seconds: Double = 0, duration: Double = 0) -> CPListItem {
            let locale = Languages.current
            let subtitle = issue || failed == id ? locale.label("This item is unavailable.")
                : busy ? locale.label("Connecting…") : DisplayLabels.label(detail, fallback: "")
            let item = CPListItem(text: DisplayLabels.label(title, fallback: locale.label("Music")),
                                  detailText: subtitle, image: UIImage(systemName: symbol))
            item.isPlaying = playing
            item.isEnabled = !busy
            if #available(iOS 26.4, *) {
                let length = duration.isFinite ? max(0, duration) : 0
                let time = seconds.isFinite ? min(length, max(0, seconds)) : 0
                item.playbackConfiguration = CPPlaybackConfiguration(preferredPresentation: .audio,
                    playbackAction: playing ? .pause : .play, elapsedTime: CMTime(seconds: time, preferredTimescale: 600),
                    duration: CMTime(seconds: length, preferredTimescale: 600))
            }
            let listener = ObjectIdentifier(library.listening)
            let profile = library.profile.id
            if artwork[id] == nil {
                artwork[id] = Task { [weak self] in
                    guard let self, self.connected, !Task.isCancelled, MobileAudioAction.permitted(self.library),
                        ObjectIdentifier(self.library.listening) == listener else { return nil }
                    let image: UIImage?
                    if case .book(let book, _) = selection { image = await self.library.listening.cover(book) }
                    else if let art, let client = self.library.music.accounts.client(for: art.scope.id),
                        let data = try? await client.artwork(art) { image = UIImage(data: data) }
                    else { image = nil }
                    return await image?.byPreparingThumbnail(ofSize: CPListItem.maximumImageSize)
                }
            }
            Task { [weak self, weak item, image = artwork[id]] in
                guard let image = await image?.value, let self, self.connected,
                    MobileAudioAction.permitted(self.library), ObjectIdentifier(self.library.listening) == listener
                else { return }
                item?.setImage(image)
            }
            item.handler = { [weak self] _, done in
                Task { @MainActor in
                    guard let self, self.connected, self.library.profile.id == profile,
                        ObjectIdentifier(self.library.listening) == listener,
                        MobileAudioAction.permitted(self.library) else { done(); return }
                    self.selection?.cancel()
                    self.selection = Task { @MainActor in
                        defer { done() }
                        self.failed = nil
                        if playing {
                            switch selection {
                            case .book(let book, _) where self.library.listening.current?.recording.matches(book.recording) == true:
                                self.library.listening.pause()
                            case .queue(let song) where self.library.music.current?.id == song:
                                self.library.music.pause()
                            default: break
                            }
                            return
                        }
                        do {
                            let action = try MobileAudioAction(library: self.library, playback: self.playback)
                            try await action.play(selection)
                            if self.connected { self.showNowPlaying?() }
                        } catch {
                            if !Task.isCancelled { self.failed = id }
                        }
                    }
                }
            }
            return item
        }

        private func available(_ channels: [Channel]) -> [Channel] {
            channels.filter { channel in
                guard let account = library.account(for: channel) else { return false }
                return library.failures[account.id] != .rejected && library.failures[account.id] != .keychain
            }
        }

        private func selected(_ id: String) -> Bool {
            switch playback.choice {
            case .channel(let channel, _): channel.id == id
            case .film(let film, _): film.id == id
            case .file, nil: false
            }
        }

        private func row(_ choice: Playback.Choice, id: String, order: [String]) -> CPListItem {
            let display = DisplayLabels(choice)
            let active = selected(id)
            let playing = active && playback.ready && !playback.paused
            let problem = active ? playback.issue : nil
            let busy = active && problem == nil && !playback.ready
            let locale = Languages.current
            let detail = problem?.errorDescription.map { locale.label($0) } ?? (busy ? locale.label("Connecting…") : display.detail)
            let item = CPListItem(text: display.title, detailText: detail)
            item.isPlaying = playing
            item.isEnabled = !busy
            if #available(iOS 26.4, *) {
                var duration = CMTime.zero
                var elapsed = CMTime.zero
                if case .film(let film, _) = choice, film.duration.isFinite, film.duration > 0 {
                    duration = CMTime(seconds: film.duration, preferredTimescale: 600)
                    elapsed = CMTime(seconds: min(film.duration, max(0, film.position)), preferredTimescale: 600)
                }
                item.playbackConfiguration = CPPlaybackConfiguration(
                    preferredPresentation: video ? .video : .audio, playbackAction: playing ? .pause : .play,
                    elapsedTime: elapsed, duration: duration)
            }
            item.handler = { [weak self] _, done in
                Task { @MainActor in
                    self?.select(id, order: order, pause: playing)
                    done()
                }
            }
            return item
        }

        private func select(_ id: String, order: [String], pause: Bool) {
            guard connected, MobileAudioAction.permitted(library) else { return }
            if selected(id), playback.issue == nil {
                if playback.ready { playback.controls.perform(pause ? .pause : .play, on: playback) }
                return
            }
            guard !pause else { return }
            if order.isEmpty {
                guard video, let film = library.films.first(where: { $0.id == id }),
                    let account = library.account(for: film), library.failures[account.id] != .rejected
                else { return }
                playback.play(.film(film, account))
            } else {
                let channels = available(library.channels.filter { order.contains($0.id) })
                guard let channel = channels.first(where: { $0.id == id }) else { return }
                GuideSelection().tune(channel, within: channels, library: library, playback: playback)
                if !video { showNowPlaying?() }
            }
        }
    }
#endif
