#if os(tvOS)
    import MediaCore
    import SwiftUI

    struct TVShelf<Content: View>: View {
        let title: String
        @ViewBuilder let content: () -> Content

        var body: some View {
            VStack(alignment: .leading, spacing: 26) {
                Text(LocalizedStringKey(title)).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                content()
            }.focusSection()
        }
    }

    struct TVRail<Content: View>: View {
        @ViewBuilder let content: () -> Content
        var body: some View {
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: TVLayout.gap) {
                    content()
                }.scrollTargetLayout()
            }
            .scrollIndicators(.hidden).scrollTargetBehavior(.viewAligned).scrollClipDisabled()
            .focusSection()
        }
    }

    private struct TVProgress: View {
        let film: Film
        let watched: Bool
        var body: some View {
            if watched && film.position <= 0 {
                Image(systemName: "checkmark.circle.fill")
                    .symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.7))
                    .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            } else if film.position > 0 && film.duration > 0 {
                VStack(spacing: 0) {
                    Spacer()
                    ProgressView(value: min(1, film.position / film.duration)).progressViewStyle(.linear)
                        .tint(.white).padding(16)
                        .background(
                            LinearGradient(colors: [.clear, .black.opacity(0.78)], startPoint: .top, endPoint: .bottom))
                }
            }
        }
    }

    private struct TVCaption: View {
        let title: String
        let detail: String

        var body: some View {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.callout.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.white.opacity(0.82))
            }
            .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityHidden(true)
        }
    }

    struct TVPoster: View {
        @Environment(Library.self) private var library
        @Environment(\.locale) private var locale
        let title: Catalogue.Title

        var body: some View {
            VStack(alignment: .leading, spacing: 20) {
                NavigationLink(value: TitleRoute(id: title.id)) {
                    Artwork(film: title.artwork).aspectRatio(2.0 / 3, contentMode: .fit)
                        .overlay { TVProgress(film: title.suggested, watched: title.finished) }
                }
                .buttonStyle(.card)
                .buttonBorderShape(.roundedRectangle(radius: TVLayout.corner))
                .contextMenu { FilmActions(film: title.suggested) }
                .accessibilityLabel(title.name)
                .accessibilityValue(locale.detail(title) + (title.finished ? ", " + locale.label("Watched") : ""))
                TVCaption(title: title.name, detail: locale.detail(title))
                if library.servers.count > 1, let account = library.account(for: title.artwork) {
                    Text(account.label).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    struct TVFilmRail: View {
        @Environment(\.locale) private var locale
        @Environment(Library.self) private var library
        let films: [Film]
        var season = false
        let play: (Film) -> Void

        var body: some View {
            TVRail {
                ForEach(films) { film in
                    VStack(alignment: .leading, spacing: 20) {
                        Button {
                            play(film)
                        } label: {
                            Artwork(film: film, still: film.isEpisode, cinematic: !film.isEpisode)
                                .aspectRatio(16.0 / 9, contentMode: .fit)
                                .overlay { TVProgress(film: film, watched: film.played == true) }
                        }
                        .buttonStyle(.card)
                        .buttonBorderShape(.roundedRectangle(radius: TVLayout.corner))
                        .contextMenu {
                            FilmActions(film: film)
                            if !season, let title = library.catalogue.title(for: film) {
                                NavigationLink("Show Details", value: TitleRoute(id: title.id))
                            }
                        }
                        .accessibilityLabel("\(film.name), \(film.subtitle)")
                        .accessibilityValue(film.position > 0 ? "Resume at \(film.position.timestamp)" : "Play")
                        .accessibilityIdentifier(
                            season ? "episode." + (film.episode ?? film.itemID) : "film." + film.itemID)

                        if season {
                            TVCaption(
                                title: film.title,
                                detail: [film.episode, locale.runningTime(film)].compactMap { $0 }.joined(separator: " · "))
                            Text(film.overview).spoiler(for: film).font(.caption).foregroundStyle(.secondary).lineLimit(
                                3, reservesSpace: true)
                        } else {
                            TVCaption(title: film.name, detail: film.subtitle)
                            if library.servers.count > 1, let account = library.account(for: film) {
                                Text(account.label).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }.shelfTile(preferred: TVLayout.tile, spacing: TVLayout.gap)
                }
            }
        }
    }

    struct TVHome: View {
        @Environment(\.locale) private var locale
        @Environment(Library.self) private var library
        @Environment(Playback.self) private var playback
        @AppStorage("browse.rows") private var order = ""
        let now: Date
        let tune: (Channel, [Channel]) -> Void
        let play: (Film) -> Void

        var watchOnly = false

        var body: some View {
            ForEach(ShelfRow.ordered(order, listening: library.hasListening && !watchOnly)) { row in
                switch row {
                case .resume: landscape(row, library.continueWatching)
                case .listening: HomeListening(audio: library.listening).focusSection()
                case .next: landscape(row, library.nextUp)
                case .history: landscape(row, library.recentlyWatched)
                case .episodes: landscape(row, library.discovery.episodes)
                case .saved: posters(row, library.watchlist)
                case .picks: posters(row, library.discovery.recommendations)
                case .movies: posters(row, library.discovery.movies)
                case .shows: posters(row, library.discovery.shows)
                case .live:
                    let channels = library.favourites
                    if !channels.isEmpty {
                        TVShelf(title: row.title) {
                            TVRail {
                                ForEach(channels) { station in
                                    Button {
                                        tune(station, channels)
                                    } label: {
                                        VStack(alignment: .leading, spacing: 14) {
                                            HStack {
                                                StationMark(channel: station)
                                                Text(station.name).font(.callout.bold()).lineLimit(1)
                                            }
                                            Text(station.current(at: now)?.title ?? locale.label("Watch live"))
                                                .font(.callout).lineLimit(2, reservesSpace: true)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading).padding(28)
                                        .shelfTile(preferred: TVLayout.tile, spacing: TVLayout.gap)
                                    }.buttonStyle(TVRowStyle()).id(station.id)
                                }
                            }
                        }
                    } else if !library.hasListening, library.films.isEmpty, playback.queue.items.isEmpty, !library.channels.isEmpty,
                        library.failures.isEmpty {
                        ContentUnavailableView {
                            Label("No favourites yet", systemImage: "star")
                        } description: {
                            Text("Use the star next to a channel to add it here.")
                        }
                        .frame(maxWidth: .infinity)
                        .containerRelativeFrame(.vertical)
                    }
                }
            }
        }

        @ViewBuilder private func posters(_ row: ShelfRow, _ titles: [Catalogue.Title]) -> some View {
            if !titles.isEmpty {
                TVShelf(title: row.rawValue) { PosterRail(titles: library.matches.unique(titles)) }
            }
        }

        @ViewBuilder private func landscape(_ row: ShelfRow, _ films: [Film]) -> some View {
            if !films.isEmpty {
                TVShelf(title: row.rawValue) { TVFilmRail(films: films, play: play) }
            }
        }
    }

    struct TVPreferences: View {
        @Environment(Playback.self) private var playback
        @Environment(Library.self) private var library
        let manage: (Source?) -> Void

        var body: some View {
            VStack(alignment: .leading, spacing: 40) {
                TVShelf(title: "Playback & Display") {
                    NavigationLink {
                        PlaybackSettings()
                    } label: {
                        row("Playback", "play.rectangle")
                    }
                    NavigationLink {
                        BrowseSettings()
                    } label: {
                        row("Home & Search", "slider.horizontal.3")
                    }.accessibilityIdentifier("tv.homeSettings")
                    NavigationLink {
                        LanguageSettings()
                    } label: {
                        row("Language", "globe")
                    }
                }
                TVShelf(title: "Profiles & Sources") {
                    NavigationLink {
                        TVSources(manage: manage)
                    } label: {
                        row("Sources", "server.rack")
                    }.accessibilityIdentifier("tv.sources")
                    NavigationLink {
                        HouseholdView()
                    } label: {
                        row("Profiles", "person.2")
                    }.disabled(playback.choice != nil)
                    if library.cloud.enabled { CloudSettingsLink() }
                }
                TVShelf(title: "Privacy & Support") {
                    NavigationLink {
                        ServicesSettings()
                    } label: {
                        row("Services & Privacy", "hand.raised")
                    }
                    ReportButton(fullWidth: true)
                }
            }
            .frame(maxWidth: 1250)
            .frame(maxWidth: .infinity)
            .buttonStyle(TVRowStyle(inset: 22))
            .font(.body)
        }

        private func row(_ title: LocalizedStringKey, _ symbol: String) -> some View {
            Label(title, systemImage: symbol).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private struct TVSources: View {
        @Environment(Library.self) private var library
        let manage: (Source?) -> Void

        var body: some View {
            List {
                Section("Movies & Series") { connections(media: true) }
                Section("Live TV") { connections(media: false) }
                Section("Audiobooks & Files") {
                    ListeningSourceButton()
                    Button { library.showFiles = true } label: {
                        Label("Network Folders", systemImage: "server.rack")
                    }
                }
            }
            .navigationTitle("Sources")
        }

        private func connections(media: Bool) -> some View {
            ForEach(Source.allCases.filter { $0.isMediaServer == media }) { source in
                Button { manage(source) } label: {
                    if library.accounts[source] != nil {
                        StatusRow(source: source)
                    } else {
                        Label("Connect \(source.rawValue)", systemImage: "plus.circle")
                    }
                }
            }
        }
    }
#endif
