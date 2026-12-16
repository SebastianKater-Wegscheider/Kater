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
            refresh()
            interfaceController.setRootTemplate(root, animated: false, completion: nil)
            Task { await session.restore() }
        }

        func templateApplicationScene(
            _ scene: CPTemplateApplicationScene,
            didDisconnectInterfaceController interfaceController: CPInterfaceController
        ) {
            revision = UUID()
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
                root.showsSpinnerWhileEmpty = !menu.library.restored
                root.emptyViewTitleVariants = [menu.library.restored ? "No media available" : "Loading…"]
                root.emptyViewSubtitleVariants = ["Set up a source on your iPhone while parked."]
                root.updateSections(
                    menu.sections(
                        limit: min(CPListTemplate.maximumItemCount, limited ? 4 : 10),
                        sectionLimit: CPListTemplate.maximumSectionCount))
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
    @MainActor
    final class CarMenu {
        let library: Library
        let playback: Playback
        let video: Bool

        init(library: Library, playback: Playback, video: Bool) {
            self.library = library
            self.playback = playback
            self.video = video
        }

        func sections(limit: Int, sectionLimit: Int) -> [CPListSection] {
            guard library.restored, limit > 0, sectionLimit > 0 else { return [] }
            let favourites = available(library.favourites)
            let live = favourites.isEmpty ? available(library.channels) : favourites
            let films = library.resumed.filter { film in
                guard let account = library.account(for: film) else { return false }
                return library.failures[account.id] != .rejected
            }
            let slots = !films.isEmpty && sectionLimit > 1 ? max(1, limit / 2) : limit
            let channels = Array(live.prefix(min(6, slots)))
            let ids = channels.map(\.id)
            var sections: [CPListSection] = []
            if !channels.isEmpty {
                let rows = channels.compactMap { channel -> CPListItem? in
                    guard let account = library.account(for: channel) else { return nil }
                    return row(.channel(channel, account), id: channel.id, order: ids)
                }
                sections.append(
                    CPListSection(
                        items: rows, header: favourites.isEmpty ? "Live TV" : "Favourites",
                        sectionIndexTitle: nil))
            }
            if sections.count < sectionLimit {
                let rows = films.prefix(min(4, limit - channels.count)).compactMap { film -> CPListItem? in
                    guard let account = library.account(for: film) else { return nil }
                    return row(.film(film, account), id: film.id, order: [])
                }
                if !rows.isEmpty {
                    sections.append(CPListSection(items: rows, header: "Continue Watching", sectionIndexTitle: nil))
                }
            }
            return sections
        }

        private func available(_ channels: [Channel]) -> [Channel] {
            channels.filter { channel in
                guard let account = library.account(for: channel) else { return false }
                return library.failures[account.id] != .rejected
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
            let detail = problem?.errorDescription ?? (busy ? "Connecting…" : display.detail)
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
            if selected(id), playback.issue == nil {
                if playback.ready { playback.controls.perform(pause ? .pause : .play, on: playback) }
                return
            }
            guard !pause else { return }
            if order.isEmpty {
                guard let film = library.films.first(where: { $0.id == id }),
                    let account = library.account(for: film), library.failures[account.id] != .rejected
                else { return }
                playback.play(.film(film, account))
            } else {
                let channels = available(library.channels.filter { order.contains($0.id) })
                guard let channel = channels.first(where: { $0.id == id }) else { return }
                GuideSelection().tune(channel, within: channels, library: library, playback: playback)
            }
        }
    }
#endif
