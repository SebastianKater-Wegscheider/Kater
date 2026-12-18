import MediaCore
import SwiftUI

/// Keep the launching list and the row to return to together for each tab.
@Observable @MainActor
final class GuideSelection {
    var lastChannel: String?
    func channels(in library: Library) -> [Channel] {
        library.stations.liveChannels(in: library.live.scope, favourites: library.favouriteIDs, recent: library.live.recentIDs)
    }

    func tune(_ channel: Channel, within choices: [Channel], library: Library, playback: Playback) {
        guard let account = library.account(for: channel) else { return }
        lastChannel = channel.id
        playback.channelOrder = ChannelOrder(choices)
        playback.play(.channel(channel, account))
    }
}

struct Browse: View {
    @Environment(\.locale) private var locale
    @Environment(Library.self) private var library
    @Environment(Playback.self) private var playback
    @AppStorage("browse.rows") private var rowOrder = ""
    @AppStorage("browse.search") private var preferredScope = SearchScope.all
    @State private var selectedScope: SearchScope?
    @State private var searchConnection: UUID?
    @State private var query = ""
    @State private var mediaResults = LibraryDiscovery.Results()
    @State private var stationResults = [StationIndex.Match]()
    @State private var looking = false
    @State private var limit = 30
    private var scope: SearchScope { selectedScope ?? preferredScope }
    private struct SearchRequest: Equatable {
        let term: String
        let scope: SearchScope
        let connection: UUID?
        let media: UUID
        let stations: UUID
        let minute: Int
    }
    var initialFolder = ""
    @State var selection = GuideSelection()
    @Environment(\.dynamicTypeSize) private var typeSize
    private var largeText: Bool { typeSize.isAccessibilitySize }
    #if os(iOS)
        @Environment(\.colorSchemeContrast) private var contrast
        @Environment(\.accessibilityReduceTransparency) private var solid
    #endif

    private var detailColor: Color {
        #if os(iOS)
            // Default secondary labels fall below the contrast threshold on a light guide.
            .primary.opacity(contrast == .increased ? 0.88 : 0.72)
        #else
            .secondary
        #endif
    }

    @State private var compact = false
    @FocusState private var focused: String?
    @State private var now = Date()
    let destination: Destination
    let manage: (Source?) -> Void
    #if os(macOS)
        var searchRequest: UUID?
        @FocusState private var searching: Bool
    #endif

    var body: some View {
        Group {
            if !library.restored {
                ProgressView()
            } else if library.accounts.isEmpty && library.issues.isEmpty {
                #if os(tvOS)
                    TVWelcome(manage: manage)
                #else
                    welcome
                #endif
            } else if destination == .search {
                #if os(iOS)
                    content.searchable(
                        text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Search")
                #else
                    content.searchable(text: $query, prompt: "Films, episodes and channels")
                        #if os(macOS)
                            .searchFocused($searching)
                            .task(id: searchRequest) {
                                await Task.yield()
                                if !Task.isCancelled { searching = true }
                            }
                        #endif
                #endif
            } else if destination == .live && (!library.stations.liveGroups.isEmpty || !library.channels.isEmpty) {
                VStack(spacing: 0) {
                    notices
                    LiveBrowser(selection: selection, now: now)
                }
                .id(library.profile.id)
                #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                #endif
            } else {
                content
            }
        }
        #if os(macOS)
            .onGeometryChange(for: Bool.self) {
                $0.size.height < 630
            } action: {
                compact = $0
            }
        #endif
        .navigationDestination(for: TitleRoute.self) { route in
            if let title = library.catalogue[route.id] {
                TitleDetail(title: title, play: play)
            } else {
                ContentUnavailableView("Title unavailable", systemImage: "film")
            }
        }
        .task(id: library.servers.map { library.libraries[$0.id]?.updated }) {
            if destination == .home, library.restored { await library.updateHome() }
        }
        .onChange(of: Set(library.connections.keys)) { _, ids in
            if let searchConnection, !ids.contains(searchConnection) { self.searchConnection = nil }
        }
        .onChange(of: destination) { _, _ in
            query = ""
            selectedScope = nil
            searchConnection = nil
        }
        .onChange(of: preferredScope) { _, _ in selectedScope = nil; searchConnection = nil }
        .task(
            id: SearchRequest(
                term: query, scope: scope, connection: searchConnection, media: library.filmGeneration, stations: library.stations.revision,
                minute: Int(now.timeIntervalSince1970 / 60))
        ) {
            guard destination == .search else { return }
            let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
            mediaResults = .init()
            stationResults = []
            limit = 30
            looking = !term.isEmpty
            guard looking else { return }
            do {
                try await Task.sleep(for: .milliseconds(160))
                let results = try await library.discovery.search(term, scope: scope, connection: searchConnection)
                try Task.checkCancellation()
                var grouped = results
                if searchConnection == nil { grouped.titles = library.matches.unique(results.titles) }
                mediaResults = grouped
                if scope.includes(.channels) || scope.includes(.programmes) {
                    let matches = try await library.stations.search(
                        term, in: searchConnection.map { id in
                            library.channels.filter { library.account(for: $0)?.id == id }
                        }, now: now, programmes: scope.includes(.programmes))
                    try Task.checkCancellation()
                    stationResults = matches
                }
                looking = false
            } catch {}
        }
        .task {
            while !Task.isCancelled {
                now = .now
                try? await Task.sleep(for: .seconds(30))
            }
        }
        #if !os(tvOS)
            .toolbar {
                if destination == .live, library.accounts[.playlist] != nil || library.accounts[.xtream] != nil {
                    if library.loading.contains(.playlist) || library.loading.contains(.xtream) {
                        ProgressView().accessibilityLabel("Refresh")
                    } else {
                        Button {
                            Task {
                                await library.refresh(.playlist)
                                await library.refresh(.xtream)
                            }
                        } label: {
                            Label("Refresh", systemImage: "arrow.clockwise")
                        }.accessibilityIdentifier("live.refresh")
                    }
                }
                Button {
                    manage(nil)
                } label: {
                    Label("Sources", systemImage: "externaldrive.connected.to.line.below")
                }
            }
        #endif
    }

    #if os(tvOS)
        private let setupWidth: CGFloat = 1120
        private let symbolWidth: CGFloat = 90
        private let posterWidth: CGFloat = 350
        // Leave the focused button room to grow without obscuring the star.
        private let stationGap: CGFloat = 74
    #else
        private let setupWidth: CGFloat = 680
        private let symbolWidth: CGFloat = 38
        private let posterWidth: CGFloat = 220
        private let stationGap: CGFloat = 16
    #endif

    private var welcome: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: compact ? 10 : 18) {
                if !largeText {
                    HStack(spacing: 0) {
                        Image("KaterMark").resizable().scaledToFit()
                            .frame(width: symbolWidth * 1.8)
                            .accessibilityHidden(true)
                        Text("Kater").font(.largeTitle.weight(.semibold))
                    }
                    .foregroundStyle(.primary.opacity(0.82))
                    .frame(maxWidth: .infinity)
                    .containerRelativeFrame(.vertical) { height, _ in
                        compact ? max(54, min(height - 360, 152)) : min(220, height * 0.3)
                    }
                    .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: compact ? 16 : 24))
                }
                Text("What do you want to watch?")
                    .font(largeText ? .title2.bold() : .largeTitle.bold()).accessibilityAddTraits(.isHeader)
                let introduction = Text("Connect a library or live TV. You can add another source later.")
                    .font(.title3).foregroundStyle(detailColor)
                if !largeText { introduction }
                ForEach(Source.allCases) { source in
                    Button {
                        manage(source)
                    } label: {
                        HStack(spacing: 16) {
                            if !largeText {
                                Image(
                                    systemName: source.isMediaServer
                                        ? "film" : source == .playlist ? "list.bullet.rectangle" : "tv"
                                )
                                .font(.title2).foregroundStyle(.tint).frame(width: symbolWidth)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text(LocalizedStringKey(source == .playlist ? "M3U playlist" : source.rawValue)).font(.headline)
                                Text(
                                    source.isMediaServer
                                        ? "Films and series from your server"
                                        : source == .playlist
                                            ? "Live TV from a playlist URL" : "Live TV with a provider sign-in"
                                )
                                .foregroundStyle(detailColor)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(detailColor)
                                .dynamicTypeSize(...DynamicTypeSize.xxxLarge).accessibilityHidden(true)
                        }.padding(.vertical, 8).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    Divider()
                }
                if largeText { introduction }
                #if os(iOS)
                    // This screen replaces the tab view after the last source is removed.
                    // With no navigation bar, keep both destinations in the scroll view.
                    VStack(alignment: .leading, spacing: 4) {
                        Button { library.showFiles = true } label: {
                            Label("Files & Folders", systemImage: "folder")
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        Button { manage(nil) } label: {
                            Label("Profiles & Settings", systemImage: "person.crop.circle")
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                    }
                #endif
            }.frame(maxWidth: setupWidth, alignment: .leading).padding(compact ? 16 : 24).frame(maxWidth: .infinity)
        }
    }

    private var content: some View {
        ScrollViewReader { reader in
            catalogue
                .onChange(of: playback.choice != nil) { _, playing in
                    guard !playing, selection.lastChannel != nil, let selected = playback.selectedChannelID else {
                        return
                    }
                    selection.lastChannel = selected
                    reader.scrollTo(selected, anchor: .center)
                    focused = selected
                }
        }
    }

    @ViewBuilder private var notices: some View {
        if library.issues.values.contains(.keychain) {
            Label(LocalizedStringKey(PlaybackIssue.keychain.localizedDescription), systemImage: "lock.trianglebadge.exclamationmark")
        }
        ForEach(library.ordered) { account in
            let source = account.source
            if source.isMediaServer, library.failures[account.id] == .rejected {
                VStack(alignment: .leading, spacing: 8) {
                    Label(
                        "Sign in again to \(account.label)",
                        systemImage: "person.crop.circle.badge.exclamationmark"
                    )
                    .font(.headline)
                    Button("Sign In Again") { manage(account.source) }
                }
            } else if let issue = library.failures[account.id] {
                VStack(alignment: .leading, spacing: 6) {
                    Label("\(account.label) unavailable", systemImage: "exclamationmark.triangle")
                        .font(.headline)
                    Text(LocalizedStringKey(issue.localizedDescription)).foregroundStyle(detailColor)
                    HStack {
                        Button("Retry \(account.label)") { Task { await library.refresh(connection: account.id) } }
                            .disabled(library.busy.contains(account.id))
                        Button("Manage") { manage(source) }
                    }
                }
            } else if let shelf = library.libraries[account.id], shelf.guideFailed, destination == .live {
                VStack(alignment: .leading, spacing: 6) {
                    if let saved = shelf.guideLastUpdated {
                        Label("Showing saved \(account.label) listings", systemImage: "clock")
                            .font(.headline)
                        Text(
                            "Guide update failed. Last updated \(saved.formatted(.dateTime.day().month().year().hour().minute().locale(locale)))."
                        )
                        .foregroundStyle(detailColor)
                    } else {
                        Text("\(account.label) guide unavailable. Channels are still playable.")
                            .foregroundStyle(detailColor)
                    }
                    Button("Retry guide") { Task { await library.refresh(connection: account.id) } }
                        .disabled(library.busy.contains(account.id))
                }
            }
        }
    }

    @ViewBuilder private var pendingPositions: some View {
        if destination == .home {
            ForEach(library.servers) { account in
                if let history = library.journals[account.id] {
                    ForEach(history.positions) { position in
                        SavedPosition(position: position, onDisk: history.keepsOnDisk)
                    }
                }
            }
        }
    }

    private var catalogueInset: CGFloat { compact ? 16 : 24 }

    private var catalogue: some View {
        ScrollView {
            #if os(tvOS)
                television
            #else
                VStack(alignment: .leading, spacing: compact ? 15 : 22) {
                    pendingPositions
                    if destination == .home {
                        if let film = library.featuredFilm {
                            Highlights(first: film, compact: compact, play: play).id(film.id)
                        } else if let channel = featured {
                            Hero(
                                title: channel.current(at: now)?.title ?? channel.name,
                                detail: channel.current(at: now).map {
                                    "\(channel.name)  ·  \($0.start.formatted(.dateTime.hour().minute().locale(locale))) – \($0.end.formatted(.dateTime.hour().minute().locale(locale)))"
                                } ?? locale.label("Live TV"),
                                actionTitle: locale.label("Watch live"),
                                action: { tune(channel, within: homeChannels) },
                                live: true, compact: compact
                            ) { ArtworkPlaceholder(seed: channel.id) }
                        }
                    }
                    notices
                    switch destination {
                    case .home:
                        QueueButton()
                        home
                    case .live: live
                    case .library:
                        if !library.offlineCopies.isEmpty {
                            NavigationLink {
                                DownloadsView()
                            } label: {
                                HStack {
                                    Label("Downloads", systemImage: "arrow.down.circle")
                                    Spacer()
                                    Text(library.offlineCopies.count, format: .number).foregroundStyle(.secondary)
                                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                                }.frame(minHeight: 44).contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityIdentifier("library.downloads")
                        }
                        if library.servers.isEmpty {
                            add(.jellyfin)
                        } else if library.films.isEmpty {
                            empty("No films or episodes yet")
                        } else {
                            LibraryGrid(initialFolder: initialFolder).id(library.servers.first?.id)
                        }
                    case .search: results
                    }
                }.padding(catalogueInset).frame(maxWidth: 1320, alignment: .leading).frame(maxWidth: .infinity)
            #endif
        }
        #if os(tvOS)
            .modifier(TVStageScroll())
            .scrollIndicators(.hidden)
            .background(Color.black.ignoresSafeArea())
            .ignoresSafeArea(.container, edges: destination == .home ? [.top, .horizontal] : [])
        #endif
        #if os(iOS)
            .scrollDismissesKeyboard(.immediately)
            .scrollEdgeEffectStyle(largeText || solid || contrast == .increased ? .hard : nil, for: .vertical)
            .navigationBarTitleDisplayMode(largeText ? .inline : .automatic)
        #endif
        .id(destination)
    }

    #if os(tvOS)
        @ViewBuilder private var television: some View {
            VStack(alignment: .leading, spacing: 48) {
                if destination == .home {
                    if let film = library.featuredFilm {
                        Highlights(first: film, compact: false, play: play).id(film.id)
                    } else if let channel = featured {
                        liveHeader(channel).padding(.top, 60)
                    }
                } else if destination != .search {
                    Text(LocalizedStringKey(destination.rawValue)).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                }
                pendingPositions
                if destination != .settings { notices }
                switch destination {
                case .home:
                    QueueButton()
                    TVHome(channels: homeChannels, now: now, tune: tune, play: play)
                case .library:
                    if library.servers.isEmpty {
                        add(.jellyfin)
                    } else if library.films.isEmpty {
                        empty("No films or episodes yet")
                    } else {
                        LibraryGrid(initialFolder: initialFolder).id(library.servers.first?.id)
                    }
                case .watchlist:
                    if library.servers.isEmpty {
                        add(.jellyfin)
                    } else if library.watchlist.isEmpty {
                        ContentUnavailableView("Your Watchlist is empty", systemImage: "bookmark",
                            description: Text("Use + on a movie or series to save it to your Jellyfin favourites."))
                            .frame(minHeight: 540)
                    } else {
                        PosterGrid(titles: library.watchlist)
                    }
                case .search: results
                case .live: live
                case .settings:
                    TVPreferences(manage: manage)
                }
            }
            .padding(.horizontal, destination == .home ? TVLayout.margin : 0)
            .padding(.bottom, 80)
            .frame(maxWidth: .infinity, alignment: .leading)
        }

        private func liveHeader(_ channel: Channel) -> some View {
            VStack(alignment: .leading, spacing: 25) {
                HStack(spacing: 18) {
                    StationMark(channel: channel)
                    Text(channel.name).font(.headline)
                    if let show = channel.current(at: now) {
                        Text((show.start..<show.end).formatted(.interval.hour().minute().locale(locale)))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
                if let show = channel.current(at: now) {
                    Text(show.title).font(.title.bold()).lineLimit(2)
                }
                Button {
                    tune(channel, within: homeChannels)
                } label: {
                    Label("Watch live", systemImage: "play.fill")
                }.buttonStyle(.glass).buttonBorderShape(.capsule).accessibilityIdentifier("featured.play")
            }.focusSection()
        }
    #endif

    private var homeChannels: [Channel] {
        let favourites = library.favourites
        return favourites.isEmpty ? Array(library.channels.prefix(3)) : favourites
    }

    private var featured: Channel? {
        if let id = selection.lastChannel, let selected = library.stations[id],
            homeChannels.contains(where: { $0.id == id }) { return selected }
        return homeChannels.first
    }

    private func rail(_ films: [Film]) -> some View {
        let detailLines = films.contains(where: \.isEpisode) ? 2 : 1
        return CatalogueRail(inset: catalogueInset, spacing: 16) {
            ForEach(films) { film in
                playable(film, shelfLines: detailLines).shelfTile(preferred: posterWidth, spacing: 16)
                    .contextMenu {
                        FilmActions(film: film)
                        if let title = library.catalogue.title(for: film) {
                            NavigationLink("Show Details", value: TitleRoute(id: title.id))
                        }
                    }
            }
        }
    }

    @ViewBuilder private func posterRow(_ row: ShelfRow, _ titles: [Catalogue.Title]) -> some View {
        if !titles.isEmpty {
            heading(row.rawValue)
            PosterRail(titles: library.matches.unique(titles), inset: catalogueInset)
        }
    }

    @ViewBuilder private var home: some View {
        let resume = library.continueWatching
        let upcoming = library.nextUp.filter { $0.id != library.featuredFilm?.id }
        ForEach(ShelfRow.ordered(rowOrder)) { row in
            switch row {
            case .resume:
                if resume.count > 1 {
                    heading(row.rawValue)
                    rail(Array(resume.dropFirst()))
                }
            case .next:
                if !upcoming.isEmpty {
                    heading(row.rawValue)
                    rail(upcoming)
                }
            case .live:
                let live = homeChannels
                if !live.isEmpty {
                    heading(library.favourites.isEmpty ? "Live Now" : "Favourite Channels")
                    channels(live)
                }
            case .saved: posterRow(row, library.watchlist)
            case .picks: posterRow(row, library.discovery.recommendations)
            case .movies: posterRow(row, library.discovery.movies)
            case .shows: posterRow(row, library.discovery.shows)
            case .history:
                if !library.recentlyWatched.isEmpty {
                    heading(row.rawValue)
                    rail(library.recentlyWatched)
                }
            case .episodes:
                if !library.discovery.episodes.isEmpty {
                    heading(row.rawValue)
                    rail(library.discovery.episodes)
                }
            }
        }
        heading("Your sources")
        #if !os(tvOS)
            Button { library.showFiles = true } label: { Label("Files & Folders", systemImage: "folder") }
        #endif
        ForEach(Source.allCases) { source in
            if library.accounts[source] != nil {
                Button {
                    manage(source)
                } label: {
                    StatusRow(source: source)
                }.buttonStyle(.plain)
            }
        }
        Button {
            manage(nil)
        } label: {
            Label("Manage Sources", systemImage: "plus.circle")
                .font(.body.weight(.medium))
                .foregroundStyle(.primary)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        #if os(iOS)
            .buttonStyle(.plain)
        #endif
    }

    @ViewBuilder private var live: some View {
        if library.accounts[.playlist] == nil && library.accounts[.xtream] == nil {
            #if os(tvOS)
                ContentUnavailableView {
                    Label("Connect Live TV", systemImage: "antenna.radiowaves.left.and.right")
                } description: {
                    Text("Add your provider to browse channels and see what’s on now.")
                } actions: {
                    HStack(spacing: 36) {
                        add(.playlist)
                        add(.xtream)
                    }.buttonStyle(.glass)
                }.frame(minHeight: 640)
            #else
                add(.playlist)
                add(.xtream)
            #endif
            #if !os(tvOS)
                NavigationLink {
                    TVGuide(selection: selection, preview: true)
                } label: {
                    Label("Preview TV Guide", systemImage: "calendar.day.timeline.left")
                        .frame(minHeight: 44)
                }.accessibilityIdentifier("guide.preview")
                Text("Explore a sample schedule without connecting a provider.")
                    .font(.subheadline).foregroundStyle(detailColor)
            #endif
        } else {
            ContentUnavailableView("No channels", systemImage: "tv")
            if !library.live.original {
                Button("Show original playlist") { library.updateLive { $0.original = true } }
            }
        }
    }

    private var filtered: Bool { scope != .all || searchConnection != nil }

    private func clearFilters() {
        selectedScope = .all
        searchConnection = nil
    }

    private var searchFilters: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { filterMenus }.fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .leading, spacing: 8) { filterMenus }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var filterMenus: some View {
        let sources = library.ordered
        let current = sources.first { $0.id == searchConnection }
        Menu {
            Picker("Search in", selection: Binding<SearchScope>(get: { scope }, set: { value in
                selectedScope = value
                if let current, !value.accepts(current.source) { searchConnection = nil }
            })) {
                ForEach(SearchScope.allCases) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
            }
        } label: {
            filterLabel(locale.label(scope.rawValue), active: scope != .all)
        }
        .accessibilityLabel("Search in").accessibilityValue(Text(LocalizedStringKey(scope.rawValue)))
        .accessibilityIdentifier("search.scope")
        if sources.count > 1 {
            Menu {
                Picker("Source", selection: Binding<UUID?>(get: { searchConnection }, set: { value in
                    searchConnection = value
                    if let value, let account = library.connections[value], !scope.accepts(account.source) {
                        selectedScope = .all
                    }
                })) {
                    Text("All Sources").tag(nil as UUID?)
                    ForEach(sources) { account in Text(account.label).tag(Optional(account.id)) }
                }
            } label: {
                filterLabel(current?.label ?? locale.label("All Sources"), active: current != nil)
            }
            .accessibilityLabel("Source").accessibilityValue(current?.label ?? locale.label("All Sources"))
            .accessibilityIdentifier("search.connection")
        }
        if filtered {
            Button(action: clearFilters) {
                Label("Reset Filters", systemImage: "xmark.circle.fill")
                    #if !os(tvOS)
                        .labelStyle(.iconOnly).font(.title3).foregroundStyle(.secondary)
                        .frame(minWidth: 44, minHeight: 44)
                    #endif
            }
            .accessibilityIdentifier("search.reset")
            #if !os(tvOS)
                .buttonStyle(.plain)
            #endif
        }
    }

    private func filterLabel(_ name: String, active: Bool) -> some View {
        HStack(spacing: 6) {
            if active { Image(systemName: "checkmark").font(.caption.bold()) }
            Text(verbatim: name).font(.subheadline.weight(.semibold))
            #if os(iOS)
                Image(systemName: "chevron.down").font(.caption.bold())
            #endif
        }
        #if os(iOS)
            .padding(.horizontal, 14).padding(.vertical, 9)
            .foregroundStyle(active ? Color.accentColor : Color.primary)
            .background(active ? Color.accentColor.opacity(0.13) : Color.secondary.opacity(0.12), in: Capsule())
            .frame(minHeight: 44)
        #endif
    }

    @ViewBuilder private var results: some View {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        searchFilters
        if term.isEmpty {
            #if os(tvOS)
                if !library.catalogue.recentlyAdded.isEmpty && !filtered {
                    TVShelf(title: "Recently Added") {
                        PosterRail(titles: library.catalogue.recentlyAdded)
                    }
                } else {
                    empty("Search your library and live channels")
                }
            #else
                empty("Search your library and live channels")
            #endif
        } else if looking {
            ProgressView().frame(maxWidth: .infinity).accessibilityLabel("Searching…")
        } else {
            let stations = scope.includes(.channels) ? stationResults.filter(\.nameMatch).map(\.channel) : []
            let shows = scope.includes(.programmes) ? stationResults.filter { !$0.shows.isEmpty } : []
            if stations.isEmpty && shows.isEmpty && mediaResults.titles.isEmpty && mediaResults.episodes.isEmpty
                && mediaResults.people.isEmpty
            {
                ContentUnavailableView {
                    Label("No results for “\(term)”", systemImage: "magnifyingglass")
                } actions: {
                    if filtered { Button("Reset Filters", action: clearFilters) }
                }
            }
            if !stations.isEmpty {
                heading("Live TV")
                channels(Array(stations.prefix(limit)))
            }
            if !mediaResults.titles.isEmpty {
                heading("Library")
                PosterGrid(titles: Array(mediaResults.titles.prefix(limit)))
            }
            if !shows.isEmpty {
                heading("Programmes")
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(shows.prefix(limit))) { row in
                        ForEach(row.shows, id: \.self) { show in
                            let live = show.start <= now && now < show.end
                            Button {
                                #if os(tvOS)
                                    tune(row.channel, within: shows.map(\.channel))
                                #else
                                    if !live, let account = library.account(for: row.channel), !library.isTemporary(account.id) {
                                        Task { await library.toggleReminder(row.channel, show) }
                                    } else { tune(row.channel, within: shows.map(\.channel)) }
                                #endif
                            } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    Label(show.title, systemImage: live ? "play.circle.fill" : "calendar")
                                        .font(.headline)
                                    Text(
                                        row.channel.name + " · " + (library.account(for: row.channel)?.label ?? "") + " · "
                                            + (show.start..<show.end).formatted(.interval.day().month().year().hour().minute().locale(locale))
                                    )
                                    .font(.subheadline)
                                    if !live {
                                        #if os(tvOS)
                                            Text("Watch channel live").font(.caption)
                                        #else
                                            if let account = library.account(for: row.channel), !library.isTemporary(account.id) {
                                                reminderLabel(row.channel, show)
                                            } else { Text("Watch channel live").font(.caption) }
                                        #endif
                                    } else if let text = show.summary { Text(text).font(.subheadline).lineLimit(3) }
                                }.multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }
            if !mediaResults.people.isEmpty {
                heading("People")
                ForEach(Array(mediaResults.people.prefix(limit))) { person in
                    NavigationLink {
                        ScrollView { PosterGrid(titles: person.titles).padding(24) }.navigationTitle(person.name)
                    } label: {
                        Label(person.name, systemImage: "person.crop.circle").frame(minHeight: 44)
                    }
                }
            }
            if !mediaResults.episodes.isEmpty {
                heading("Episodes")
                #if os(tvOS)
                    TVFilmRail(films: Array(mediaResults.episodes.prefix(limit)), play: play)
                #else
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: posterWidth), spacing: 24)], alignment: .leading, spacing: 24
                ) {
                    ForEach(Array(mediaResults.episodes.prefix(limit))) { film in
                        playable(film).contextMenu { FilmActions(film: film) }
                    }
                }
                #endif
            }
            if [
                stations.count, shows.count, mediaResults.people.count, mediaResults.titles.count,
                mediaResults.episodes.count,
            ].contains(where: { $0 > limit }) {
                Button("Show More") { limit += 60 }
            }
        }
    }

    private func heading(_ title: String) -> some View {
        Text(LocalizedStringKey(title)).font(.title2.bold()).accessibilityAddTraits(.isHeader)
    }

    private func empty(_ title: String) -> some View {
        Text(LocalizedStringKey(title)).font(.headline).foregroundStyle(detailColor).padding(.vertical)
    }

    private func add(_ source: Source) -> some View {
        Button {
            manage(source)
        } label: {
            Label("Connect \(source.rawValue)", systemImage: "plus.circle")
        }
    }

    private func playable(_ film: Film, shelfLines: Int? = nil) -> some View {
        Button {
            play(film)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Artwork(film: film, still: film.isEpisode)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay(alignment: .bottomLeading) {
                        if film.position > 0 {
                            ProgressView(value: min(1, film.position / max(1, film.duration)))
                                .progressViewStyle(.linear).tint(.orange)
                                .accessibilityHidden(true)
                        }
                    }.clipShape(RoundedRectangle(cornerRadius: 14))
                if library.servers.count > 1, let account = library.account(for: film) {
                    Text(account.label).font(.caption).foregroundStyle(detailColor)
                }
                if let shelfLines {
                    ShelfCaption(title: film.name, detail: film.subtitle, detailLines: shelfLines, detailColor: detailColor)
                } else {
                    Text(film.name).font(.headline).lineLimit(largeText ? nil : 2)
                    Text(film.subtitle).foregroundStyle(detailColor)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityLabel("\(film.name), \(film.subtitle)")
            .accessibilityValue(film.position > 0 ? "Resume at \(film.position.timestamp)" : "Play")
    }

    private func channelTitle(_ channel: Channel) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(channel.name).font(.headline)
            if library.ordered.count > 1, let account = library.account(for: channel) {
                Text(account.label).font(.caption).foregroundStyle(detailColor)
            }
            if !channel.group.isEmpty && destination == .search {
                Text(library.groupTitle(LiveGroup(channel), locale: locale)).font(.caption).foregroundStyle(detailColor).lineLimit(1)
            }
        }
    }

    #if !os(tvOS)
        private func reminderLabel(_ channel: Channel, _ show: Programme) -> some View {
            let saved = library.reminder(channel, show) != nil
            return Label(saved ? "Remove Event Reminder" : "Favourite & Remind Me", systemImage: saved ? "bell.fill" : "bell")
                .font(.subheadline)
        }
    #endif

    @ViewBuilder private func channels(_ items: [Channel]) -> some View {
        LazyVStack(alignment: .leading, spacing: 12) {
            ForEach(items) { channel in
                HStack(spacing: stationGap) {
                    Button {
                        tune(channel, within: items)
                    } label: {
                        HStack(spacing: 12) {
                            if channel.logo != nil && !largeText { StationMark(channel: channel) }
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 16) {
                                    channelTitle(channel).frame(
                                        minWidth: 135, maxWidth: .infinity, alignment: .leading)
                                    schedule(channel).frame(minWidth: 170, maxWidth: .infinity, alignment: .leading)
                                    ZStack(alignment: .leading) {
                                        Color.clear.frame(height: 1)
                                        upcoming(channel)
                                    }.frame(minWidth: 170, maxWidth: .infinity, alignment: .leading)
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    channelTitle(channel)
                                    schedule(channel)
                                    upcoming(channel)
                                }
                            }
                        }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                    }.buttonStyle(.plain).focused($focused, equals: channel.id)
                        .accessibilityIdentifier("channel." + channel.name)
                        .accessibilityHint("Watch live")
                        .accessibilityAddTraits(selection.lastChannel == channel.id ? .isSelected : [])
                    #if !os(tvOS)
                        if let account = library.account(for: channel), !library.isTemporary(account.id),
                           let show = channel.next(at: now) {
                            Button { Task { await library.toggleReminder(channel, show) } } label: {
                                reminderLabel(channel, show).labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44)
                            }.buttonStyle(.plain).accessibilityValue(show.title)
                        }
                    #endif
                    let saved = library.isFavourite(channel)
                    Button {
                        Task { await library.toggle(channel) }
                    } label: {
                        Image(systemName: saved ? "star.fill" : "star")
                            .foregroundStyle(saved ? Color.orange : detailColor).frame(
                                minWidth: max(symbolWidth, 44), minHeight: 44
                            )
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                        .accessibilityLabel(saved ? "Remove \(channel.name) from favourites" : "Add \(channel.name) to favourites")
                }
                .id(channel.id)
                .background {
                    if selection.lastChannel == channel.id {
                        RoundedRectangle(cornerRadius: 12).fill(.tint.opacity(0.10))
                            .padding(.horizontal, -8).padding(.vertical, -5)
                            .overlay(alignment: .leading) {
                                Capsule().fill(.tint).frame(width: 3).offset(x: -9)
                            }
                    }
                }
                Divider()
            }
        }
    }

    private func schedule(_ channel: Channel) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if let show = channel.current(at: now) {
                Text("Now · \(show.start.formatted(.dateTime.hour().minute().locale(locale)))").font(.caption).foregroundStyle(
                    detailColor)
                Text(show.title)
            } else {
                Text("Live · Guide unavailable").foregroundStyle(detailColor)
            }
        }
    }

    @ViewBuilder private func upcoming(_ channel: Channel) -> some View {
        if let show = channel.next(at: now) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Next · \(show.start.formatted(.dateTime.hour().minute().locale(locale)))").font(.caption).foregroundStyle(
                    detailColor)
                Text(show.title)
            }
        }
    }

    private func tune(_ channel: Channel, within items: [Channel]) {
        selection.tune(channel, within: items, library: library, playback: playback)
    }

    private func play(_ film: Film) {
        guard let account = library.account(for: film) else { return }
        if library.failures[account.id] == .rejected {
            manage(account.source)
            return
        }
        selection.lastChannel = nil
        playback.play(.film(film, account))
    }
}

private struct SavedPosition: View {
    @Environment(\.locale) private var locale
    @Environment(Library.self) private var library
    @State private var discard = false
    let position: PendingPosition
    let onDisk: Bool

    private var device: String {
        #if os(macOS)
            "This Mac"
        #elseif os(tvOS)
            "This Apple TV"
        #else
            "This Device"
        #endif
    }

    private var title: String {
        guard library.failures[position.accountID] != .rejected,
            let film = library.libraries[position.accountID]?.films.first(where: { $0.itemID == position.item }) else {
            return locale.label("Jellyfin title")
        }
        return film.episode.map { film.name + " · " + $0 } ?? film.name
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: "clock.arrow.circlepath").font(.headline)
            if let remote = position.remote {
                Text("Playback changed on Jellyfin. Which position should you keep?")
                ViewThatFits(in: .horizontal) {
                    HStack { choices(remote) }
                    VStack(alignment: .leading) { choices(remote) }
                }
            } else {
                Text("Waiting to sync \(position.local.timestamp) with Jellyfin.")
                HStack {
                    if library.failures[position.accountID] != .rejected {
                        Button("Sync Now") { Task { await library.refresh(connection: position.accountID, resumeOnly: true) } }
                    }
                    Button("Discard…", role: .destructive) { discard = true }
                }
            }
            if !onDisk { Text("This position will be lost if you quit before syncing.").foregroundStyle(.secondary) }
        }
        .disabled(library.busy.contains(position.accountID) || library.resolving)
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 16))
        .confirmationDialog("Discard the saved position for \(title)?", isPresented: $discard) {
            Button("Discard Position", role: .destructive) {
                Task { await library.resolve(position, preferLocal: false) }
            }
        }
    }

    @ViewBuilder private func choices(_ remote: WatchState) -> some View {
        Button("\(locale.label(device)) · \(position.local.timestamp)") {
            Task { await library.resolve(position, preferLocal: true) }
        }
        Button(remote.Played && remote.seconds == 0 ? "Jellyfin · Watched" : "Jellyfin · \(remote.seconds.timestamp)") {
            Task { await library.resolve(position, preferLocal: false) }
        }
    }
}
