import MediaCore
import SwiftUI

/// Keep the launching list and the row to return to together for each tab.
@Observable @MainActor
final class GuideSelection {
    var lastChannel: String?
    // Keep guide navigation in this window only. The profile owns channel
    // groups and saved lineup positions, never the text of a guide search.
    var guideDate: Date?
    var guideRow: String?
    #if !os(tvOS)
        var guideVisible = false
        var guideList = false
        var guideSearch = ""
    #endif

    // The full-screen guide and its launching browser share this tab's clock.
    var now = Date()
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

#if os(iOS)
    /// Keep the first content edge aligned with the native navigation title.
    struct BrowseLayout: DynamicProperty {
        @Environment(\.horizontalSizeClass) private var width
        @Environment(\.verticalSizeClass) private var height
        var inset: CGFloat { width == .regular ? 20 : 16 }
        var noticeBottom: CGFloat { width == .regular ? 12 : 0 }
        var titleMode: ToolbarTitleDisplayMode {
            width == .compact && height != .compact ? .large : .inlineLarge
        }
        var top: CGFloat {
            if height == .compact { return 12 }
            return width == .regular ? 24 : 18
        }
    }
#endif

/// Give short results the visible height below the navigation bars. Longer pages
/// still grow past the viewport, including when a filter or a notice wraps.
struct CatalogueScrollView<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        GeometryReader { viewport in
            ScrollView {
                content().frame(minHeight: viewport.size.height, alignment: .top)
            }
        }
    }
}

extension View {
    func centeredResult() -> some View {
        multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            #if os(tvOS)
                // Allow Down from either edge of the filter row to reach a centred action.
                .focusSection()
            #endif
    }
}

#if !os(tvOS)
    enum HomeCollection: Hashable {
        case favourites
        case audiobooks
        case downloads
        case book(UUID)
        #if os(iOS)
            case movies, shows
        #endif

        @MainActor func link(_ title: LocalizedStringKey) -> some View {
            NavigationLink(value: self) {
                HStack(spacing: 5) {
                    Text(title)
                    Image(systemName: "chevron.right").font(.caption.bold())
                }
                .foregroundStyle(Color.accentColor)
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    struct HomeSectionHeading<Link: View>: View {
        let title: LocalizedStringKey
        @ViewBuilder let link: () -> Link

        var body: some View {
            let heading = Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            ViewThatFits(in: .horizontal) {
                HStack {
                    heading.fixedSize()
                    Spacer(minLength: 12)
                    link().fixedSize()
                }
                VStack(alignment: .leading, spacing: 4) {
                    heading
                    link()
                }
            }
        }
    }
#endif

/// A new minute refreshes programme matches without invalidating the visible search.
struct SearchRefresh<Request: Equatable>: Equatable {
    let request: Request
    let minute: Int?

    init(_ request: Request, at date: Date?) {
        self.request = request
        minute = date.map { Int($0.timeIntervalSince1970 / 60) }
    }
}

@Observable @MainActor
final class BrowseFilters {
    var musicSearchOnly = false
    var bookSearchOnly = false
    var musicSearchSource: UUID?
    var selectedScope: SearchScope?
    var searchConnection: UUID?
    var query = ""
}

struct Browse: View {
    @Environment(\.locale) private var locale
    @Environment(Library.self) private var library
    @Environment(Playback.self) private var playback
    @AppStorage("browse.rows") private var rowOrder = ""
    @AppStorage("browse.search") private var preferredScope = SearchScope.all
    @State var filters = BrowseFilters()
    #if os(iOS)
        @AppStorage("browse.hideSpoilers") private var hideSearchSpoilers = false
        var phoneSearch: PhoneSearch? = nil
    #endif
    @State private var catalogueOpen = false
    @State private var mediaResults = LibraryDiscovery.Results()
    @State private var stationResults = [StationIndex.Match]()
    @State private var completedSearch: SearchRequest?
    @State private var limit = 30
    private func offers(_ type: SearchScope) -> Bool {
        !library.usesMusicTabs || type == .all || library.connections.values.contains { type.accepts($0.source) }
    }
    private var scope: SearchScope {
        let type = filters.selectedScope ?? preferredScope
        return offers(type) ? type : .all
    }
    private struct SearchRequest: Equatable {
        let term: String
        let scope: SearchScope
        let connection: UUID?
        let media: UUID
        let stations: UUID
    }
    private var lookup: SearchRequest {
        #if os(iOS)
            let term = phoneSearch?.external == true ? "" : phoneSearch?.local ?? filters.query
        #else
            let term = filters.query
        #endif
        return SearchRequest(
            term: term.trimmingCharacters(in: .whitespacesAndNewlines), scope: scope, connection: filters.searchConnection,
            media: library.filmGeneration, stations: library.stations.revision)
    }
    #if os(macOS)
        @Environment(MacNavigation.self) private var mac
    #endif
    @State var selection = GuideSelection()
    @Environment(\.dynamicTypeSize) private var typeSize
    private var largeText: Bool { typeSize.isAccessibilitySize }
    #if os(iOS)
        @Environment(\.colorSchemeContrast) private var contrast
        @Environment(\.accessibilityReduceTransparency) private var solid
        private var layout = BrowseLayout()
        private var titleMode: ToolbarTitleDisplayMode {
            if library.usesMusicTabs && !largeText {
                return .inlineLarge
            }
            if destination == .search { return largeText ? .inline : .automatic }
            return layout.titleMode
        }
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
    private var now: Date { selection.now }
    let destination: Destination
    let manage: (Source?) -> Void
    let renew: (UUID) -> Void
    #if os(macOS)
        var searchRequest: UUID?
        @FocusState private var searching: Bool
    #endif

    private var destinationView: some View {
        Group {
            if library.accounts.isEmpty && library.issues.isEmpty && !library.hasListening && !library.hasMusic {
                #if os(tvOS)
                    TVWelcome(manage: manage)
                #elseif os(iOS)
                    EmptyLibrary(manage: manage)
                #else
                    welcome
                #endif
            } else if destination == .search {
                #if os(iOS)
                    if phoneSearch != nil {
                        content
                    } else {
                        content.searchable(
                            text: $filters.query, placement: .navigationBarDrawer(displayMode: .always),
                            prompt: "Search")
                    }
                #else
                    content.searchable(text: $filters.query, prompt: library.hasListening || library.hasMusic ? "Search" : "Films, episodes and channels")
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
                    liveNotices
                    LiveBrowser(selection: selection, now: now)
                }
                .id(library.profile.id)
            } else {
                content
            }
        }
        .musicInset()
        #if KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS)))
        .task(id: library.requestTargets) { try? await library.readRequestPairs() }
        #endif
        #if os(iOS)
            .toolbarTitleDisplayMode(titleMode)
        #elseif os(macOS)
            .onGeometryChange(for: Bool.self) {
                $0.size.height < 630
            } action: {
                compact = $0
            }
        #endif
        .musicDestinations()
        .navigationDestination(for: TitleRoute.self) { route in
            if let title = library.catalogue[route.id] {
                TitleDetail(title: title, play: play)
            } else {
                ContentUnavailableView("Title unavailable", systemImage: "film")
            }
        }
        #if !os(tvOS)
            .navigationDestination(for: HomeCollection.self) { collection in
                switch collection {
                #if os(iOS)
                    case .movies, .shows:
                        let shows = collection == .shows
                        CatalogueScrollView {
                            LibraryGrid(shows: shows, fixedCategory: true).padding(catalogueInset)
                        }
                        .navigationTitle(shows ? Text("TV Shows") : Text("Movies"))
                        .musicInset()
                #endif
                case .downloads:
                    DownloadsView()
                case .book(let id):
                    SavedBookDetail(audio: library.listening, id: id)
                case .favourites:
                    allFavourites
                case .audiobooks:
                    ScrollView {
                        ListeningShelf(audio: library.listening).padding(catalogueInset)
                    }
                    .navigationTitle("Audiobooks")
                    #if os(iOS)
                        .navigationBarTitleDisplayMode(.inline)
                    #endif
                }
            }
        #endif
    }

    var body: some View {
        let request = lookup
        let timed = destination == .search && !request.term.isEmpty && request.scope.includes(.programmes)
        destinationView
        .task(id: library.servers.map { library.libraries[$0.id]?.updated }) {
            if destination == .home, library.restored { await library.updateHome() }
        }
        .onChange(of: Set(library.connections.keys), initial: true) { _, ids in
            if let searchConnection = filters.searchConnection, !ids.contains(searchConnection) { filters.searchConnection = nil }
        }
        .onChange(of: library.music.accounts.connections.map(\.id), initial: true) { _, ids in
            if let musicSearchSource = filters.musicSearchSource, !ids.contains(musicSearchSource) { filters.musicSearchSource = nil }
            if ids.isEmpty { filters.musicSearchOnly = false }
            #if os(iOS)
                if !hasMusicCatalogue {
                    phoneSearch?.external = false
                }
            #endif
        }
        .onChange(of: library.hasListening, initial: true) { _, enabled in
            if !enabled { filters.bookSearchOnly = false }
        }
        .onChange(of: destination) { _, _ in
            filters.query = ""
            filters.musicSearchSource = nil
            filters.musicSearchOnly = false
            filters.bookSearchOnly = false
            filters.selectedScope = nil
            filters.searchConnection = nil
        }
        .onChange(of: preferredScope) { _, _ in filters.selectedScope = nil; filters.searchConnection = nil }
        .task(id: SearchRefresh(request, at: timed ? now : nil)) {
            guard destination == .search else { return }
            do {
                if completedSearch != request {
                    completedSearch = nil
                    mediaResults = .init()
                    stationResults = []
                    limit = 30
                    guard !request.term.isEmpty else { return }
                    try await Task.sleep(for: .milliseconds(160))
                    var results = try await library.discovery.search(
                        request.term, scope: request.scope, connection: request.connection, groupSeries: library.usesMusicTabs)
                    try Task.checkCancellation()
                    if request.connection == nil { results.titles = library.matches.unique(results.titles) }
                    mediaResults = results
                }
                if request.scope.includes(.channels) || request.scope.includes(.programmes) {
                    let matches = try await library.stations.search(
                        request.term, in: request.connection.map { id in
                            library.channels.filter { library.account(for: $0)?.id == id }
                        }, now: now, programmes: request.scope.includes(.programmes))
                    try Task.checkCancellation()
                    stationResults = matches
                }
                completedSearch = request
            } catch {}
        }
        .task { await updateTime() }
        #if !os(tvOS)
            .task(id: library.listening.connection?.connection) {
                if destination == .home || (library.usesMusicTabs && destination == .library) {
                    await library.listening.refresh()
                }
            }
            .toolbar {
                #if os(macOS)
                    if destination == .watch { watchTools }
                #endif
                if destination == .home {
                    NavigationLink(value: HomeCollection.downloads) {
                        Label("Downloads", systemImage: "arrow.down.circle")
                    }.accessibilityIdentifier("home.downloads")
                }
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
                #if os(macOS)
                    sourcesButton
                #endif
            }
            #if os(iOS)
                .toolbar {
                    // Keep Sources on the outside of the tab-specific tools.
                    if destination == .watch {
                        ToolbarItemGroup(placement: .primaryAction) { watchTools }
                    } else {
                        ToolbarItem(placement: .primaryAction) { sourcesButton }
                    }
                }
            #endif
        #endif
    }

    #if !os(tvOS)
        @ViewBuilder private var watchTools: some View {
            #if os(macOS)
                if !library.servers.isEmpty {
                    NavigationLink(value: Destination.library) { Label("Library", systemImage: "books.vertical") }
                }
                NavigationLink(value: Destination.live) { Label("Live TV", systemImage: "tv") }
            #else
                if !library.servers.isEmpty {
                    NavigationLink {
                        Browse(destination: .library, manage: manage, renew: renew).navigationTitle("Library")
                    } label: { Label("Library", systemImage: "books.vertical") }
                }
                NavigationLink {
                    Browse(selection: selection, destination: .live, manage: manage, renew: renew).navigationTitle("Live TV")
                } label: { Label("Live TV", systemImage: "tv") }
            #endif
            Menu {
                NavigationLink(value: HomeCollection.downloads) {
                    Label("Downloads", systemImage: "arrow.down.circle")
                }
                Button { library.showFiles = true } label: { Label("Files & Folders", systemImage: "folder") }
                #if os(iOS)
                    sourcesButton
                #endif
            } label: { Label("More", systemImage: "ellipsis") }
        }

        private var sourcesButton: some View {
            Button {
                manage(nil)
            } label: {
                Label("Sources", systemImage: "externaldrive.connected.to.line.below")
            }
            .accessibilityIdentifier("browse.sources")
        }
    #endif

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

    #if os(macOS)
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
                ListeningSourceButton()
                if largeText { introduction }
            }.frame(maxWidth: setupWidth, alignment: .leading).padding(compact ? 16 : 24).frame(maxWidth: .infinity)
        }
    }
    #endif

    private func updateTime() async {
        while !Task.isCancelled {
            selection.now = .now
            try? await Task.sleep(for: .seconds(30))
        }
    }

    private var content: some View { restoringChannel(in: catalogue) }

    private func restoringChannel(in list: some View) -> some View {
        ScrollViewReader { reader in
            list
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

    @ViewBuilder private var liveNotices: some View {
        let count = library.connections.keys.filter {
            library.failures[$0] != nil || library.libraries[$0]?.guideFailed == true
        }.count
        let keychainIssue = library.issues.values.contains(.keychain)
        if count > 0 || keychainIssue {
            let rows = VStack(alignment: .leading, spacing: 10) { notices }
                .frame(maxWidth: .infinity, alignment: .leading)
            Group {
                if largeText || count > 1 || (keychainIssue && count > 0) {
                    // Bound stacked notices so the group picker stays reachable.
                    ScrollView { rows }
                        .scrollBounceBehavior(.basedOnSize)
                        #if os(tvOS)
                            .frame(maxHeight: 320)
                        #else
                            .frame(maxHeight: 160)
                        #endif
                } else {
                    rows
                }
            }
            #if os(iOS)
                .padding(.horizontal, layout.inset)
                .padding(.top, layout.top)
                .padding(.bottom, layout.noticeBottom)
            #elseif os(macOS)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            #else
                .padding(.bottom, 16)
            #endif
        }
    }

    @ViewBuilder private var notices: some View {
        let showProvider = library.connections.values.filter { !$0.source.isMediaServer }.count > 1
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
                    Button("Sign In Again") { renew(account.id) }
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
                GuideNotice(provider: showProvider ? account.label : nil, saved: shelf.guideLastUpdated,
                    updating: library.busy.contains(account.id)) {
                    Task { await library.refresh(connection: account.id, guideOnly: true) }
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

    private var catalogueInset: CGFloat {
        #if os(iOS)
            library.usesMusicTabs ? 20 : (destination == .search ? 24 : layout.inset)
        #else
            compact ? 16 : 24
        #endif
    }

    #if os(iOS)
        private var hasMusicCatalogue: Bool {
            library.music.accounts.connections.contains { source in
                source.service == .droppedNeedle && source.username != nil
            }
        }

        private func resultShelf<Content: View>(_ title: LocalizedStringKey,
                                                @ViewBuilder content: () -> Content) -> some View {
            VStack(alignment: .leading, spacing: MusicLayout.headingGap) {
                Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                content()
            }
        }

        private func titleMatches(_ titles: [Catalogue.Title]) -> some View {
            CatalogueRail(inset: catalogueInset, spacing: 16) {
                ForEach(titles.prefix(limit)) { title in
                    NavigationLink(value: TitleRoute(id: title.id)) {
                        VStack(alignment: .leading, spacing: 6) {
                            LibraryImage(film: title.artwork,
                                         keys: ArtworkKey.images(for: title.artwork, cinematic: true, hideSpoilers: hideSearchSpoilers),
                                         seed: title.artwork.titleItemID, symbol: title.series ? "tv" : "film")
                                .aspectRatio(16 / 9, contentMode: .fit)
                                .overlay(alignment: .bottom) {
                                    if !title.series { WatchProgress(film: title.suggested) }
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                            Text(title.name).font(.headline).lineLimit(1)
                            Text(locale.detail(title)).font(.subheadline).foregroundStyle(detailColor).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(title.name)
                    .accessibilityValue(locale.detail(title))
                    .contextMenu { FilmActions(film: title.suggested) }
                    .shelfTile(preferred: posterWidth, spacing: 16)
                }
            }
        }

        @ViewBuilder private var phoneResults: some View {
            let request = lookup
            let onlyMusic = library.accounts.isEmpty && !library.hasListening
            let includeLibrary = !(onlyMusic || filters.musicSearchOnly || filters.bookSearchOnly)
            let includeMusic = onlyMusic || filters.musicSearchOnly || !filtered
            if !onlyMusic { searchFilters }
            if (onlyMusic || filters.musicSearchOnly) && library.music.accounts.connections.count > 1 { musicSourceMenu }
            if includeLibrary && completedSearch != request {
                ProgressView().accessibilityLabel("Searching…")
            } else {
                phoneMatches(request, includeLibrary: includeLibrary, includeMusic: includeMusic)
            }
        }

        private func phoneMatches(_ request: SearchRequest, includeLibrary: Bool, includeMusic: Bool) -> some View {
            let sources: [MusicConnection] = includeMusic ? library.music.accounts.connections.filter {
                filters.musicSearchSource == nil || filters.musicSearchSource == $0.id
            } : []
            let matches = includeLibrary ? mediaResults : LibraryDiscovery.Results()
            let includeBooks = (filters.bookSearchOnly || (includeLibrary && !filtered)) && library.listening.catalogueIssue != .rejected
            let (series, books): ([AudiobookSeries], [Audiobook]) = includeBooks
                ? library.matchingBooks(request.term) : ([], [])
            let stations = includeLibrary && scope.includes(.channels)
                ? stationResults.filter(\.nameMatch).map(\.channel) : []
            let shows = includeLibrary && scope.includes(.programmes) ? stationResults.filter { !$0.shows.isEmpty } : []
            let movies = matches.titles.filter { !$0.series }
            let television = matches.titles.filter(\.series)
            let counts = [movies.count, television.count, matches.episodes.count, series.count,
                          books.count, matches.people.count, stations.count, shows.count]
            let readers = sources.map { library.music.accounts.client(for: $0.id)?.readerID ?? $0.id }
            return Group {
                if !movies.isEmpty { resultShelf("Movies") { titleMatches(movies) } }
                if !television.isEmpty { resultShelf("TV Shows") { titleMatches(television) } }
                if !matches.episodes.isEmpty {
                    resultShelf("Episodes") { rail(Array(matches.episodes.prefix(limit))) }
                }
                if !series.isEmpty || !books.isEmpty {
                    resultShelf("Audiobooks") {
                        BookGrid(audio: library.listening, series: Array(series.prefix(limit)),
                                 singles: Array(books.prefix(limit)), shelfInset: catalogueInset)
                    }
                }
                if !matches.people.isEmpty {
                    resultShelf("People") {
                        CatalogueRail(inset: catalogueInset, spacing: 16) {
                            ForEach(matches.people.prefix(limit)) { person in
                                NavigationLink {
                                    ScrollView { PosterGrid(titles: person.titles).padding(24) }.navigationTitle(person.name)
                                } label: {
                                    Label(person.name, systemImage: "person.crop.circle").frame(minHeight: 44)
                                }
                            }
                        }
                    }
                }
                if !stations.isEmpty {
                    resultShelf("Live TV") { channels(stations, visibleLimit: limit) }
                }
                if !shows.isEmpty {
                    resultShelf("Programmes") { programmes(shows) }
                }
                if counts.contains(where: { $0 > limit }) {
                    Button("Show More") { limit += 60 }
                }
                MusicResultShelves(term: request.term, sources: sources, hasOtherResults: counts.contains { $0 > 0 },
                                  inset: catalogueInset, filtered: filtered, reset: clearFilters)
                    .id(MusicResultShelves.Query(term: request.term, readers: readers))
            }
        }

        @ViewBuilder private var discoverySearch: some View {
            let searching = !lookup.term.isEmpty
            if let phoneSearch {
                @Bindable var search = phoneSearch
                MusicLanding(page: .discover, scopeSelection: $search.external, showingResults: searching)
            }
            if phoneSearch?.external != true {
                if searching {
                    phoneResults
                    requestLinks(lookup.term)
                } else {
                    discoveryRows
                }
            }
        }

        private func directoryLabel(_ title: LocalizedStringKey, _ symbol: String) -> some View {
            HStack(spacing: 12) {
                Image(systemName: symbol).frame(width: 26).foregroundStyle(.tint)
                Text(title)
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 16).frame(minHeight: 50).contentShape(Rectangle())
        }

        @ViewBuilder private func libraryDirectory(movies: Bool, shows: Bool, books: Bool) -> some View {
            if movies || shows || books {
                VStack(spacing: 0) {
                    if movies {
                        NavigationLink(value: HomeCollection.movies) { directoryLabel("Movies", "film") }
                            .accessibilityIdentifier("library.movies")
                    }
                    if shows {
                        if movies { Divider().padding(.leading, 54) }
                        NavigationLink(value: HomeCollection.shows) { directoryLabel("TV Shows", "tv") }
                            .accessibilityIdentifier("library.shows")
                    }
                    if books {
                        if movies || shows { Divider().padding(.leading, 54) }
                        NavigationLink(value: HomeCollection.audiobooks) { directoryLabel("Audiobooks", "headphones") }
                            .accessibilityIdentifier("library.books")
                    }
                }
                .buttonStyle(.plain)
                .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 16))
            }
        }

        private func librarySection<Preview: View>(
            _ section: HomeCollection, heading: LocalizedStringKey, all: LocalizedStringKey, key: String,
            @ViewBuilder preview: () -> Preview
        ) -> some View {
            VStack(alignment: .leading, spacing: 6) {
                HomeSectionHeading(title: heading) {
                    section.link(all).accessibilityIdentifier(key)
                }
                preview()
            }
        }

        @ViewBuilder private var combinedLibrary: some View {
            let video = !library.servers.isEmpty
            let films = video ? library.matches.unique(library.discovery.movies) : []
            let shows = video ? library.matches.unique(library.discovery.shows) : []
            let audio = library.listening
            let listening = library.hasListening && audio.catalogueIssue != .rejected
            let books = listening ? audio.shelf.recentlyAdded : []
            if !films.isEmpty {
                librarySection(.movies, heading: "New Movies", all: "All Movies", key: "library.movies") {
                    PosterRail(titles: films, inset: catalogueInset, compact: true)
                }
            }
            if !shows.isEmpty {
                librarySection(.shows, heading: "New TV Shows", all: "All TV Shows", key: "library.shows") {
                    PosterRail(titles: shows, inset: catalogueInset, compact: true)
                }
            }
            if !books.isEmpty {
                librarySection(.audiobooks, heading: "New Audiobooks", all: "All Audiobooks", key: "library.books") {
                    BookGrid(audio: audio, series: [], singles: books, shelfInset: catalogueInset)
                }
            }
            if library.hasListening && !listening { ListeningSourceButton() }
            libraryDirectory(movies: video && films.isEmpty, shows: video && shows.isEmpty, books: listening && books.isEmpty)
            VStack(spacing: 0) {
                NavigationLink(value: HomeCollection.downloads) {
                    directoryLabel("Downloads", "arrow.down.circle")
                }.accessibilityIdentifier("library.downloads")
                Divider().padding(.leading, 54)
                Button { library.showFiles = true } label: {
                    directoryLabel("Files & Folders", "folder")
                }
            }
            .buttonStyle(.plain)
            .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 16))
            notices
            QueueButton()
            if !library.servers.isEmpty {
                if !library.nextUp.isEmpty {
                    VStack(alignment: .leading, spacing: MusicLayout.headingGap) {
                        heading(ShelfRow.next.rawValue)
                        rail(library.nextUp)
                    }
                }
                posterRow(.saved, library.watchlist)
                if !library.recentlyWatched.isEmpty {
                    VStack(alignment: .leading, spacing: MusicLayout.headingGap) {
                        heading(ShelfRow.history.rawValue)
                        rail(library.recentlyWatched)
                    }
                }
            }
        }
    #endif

    private var catalogue: some View {
        #if os(tvOS)
            // Only film artwork extends behind the system sidebar button.
            let featuredFilm = destination == .home && !library.hasMusic ? library.featuredFilm : nil
        #endif
        return CatalogueScrollView {
            #if os(tvOS)
                television(featuredFilm: featuredFilm)
            #else
                VStack(alignment: .leading, spacing: library.hasMusic ? MusicLayout.gap : compact ? 15 : 22) {
                    let mode = library.downloadHome
                    if destination == .home, mode != .normal {
                        DeviceShelf(mode: mode, play: play)
                    }
                    if mode == .normal { pendingPositions }
                    if destination == .home, mode == .normal, !library.hasMusic {
                        if let film = library.featuredFilm {
                            Highlights(first: film, compact: compact, play: play).id(film.id)
                        } else if let channel = featuredFavourite {
                            Hero(
                                title: channel.current(at: now)?.title ?? channel.name,
                                detail: channel.current(at: now).map {
                                    "\(channel.name)  ·  \($0.start.formatted(.dateTime.hour().minute().locale(locale))) – \($0.end.formatted(.dateTime.hour().minute().locale(locale)))"
                                } ?? locale.label("Live TV"),
                                actionTitle: locale.label("Watch live"),
                                action: { tune(channel, within: library.favourites) },
                                live: true, compact: compact
                            ) { ArtworkPlaceholder(seed: channel.id) }
                        }
                    }
                    if destination != .home && destination != .library { notices }
                    switch destination {
                    case .watch:
                        QueueButton()
                        if mode != .normal { DeviceShelf(mode: mode, play: play) }
                        home
                    case .listen:
                        MusicLanding(page: .listen)
                    case .discover:
                        MusicLanding(page: .discover, scopeSelection: $catalogueOpen)
                        if !catalogueOpen { discoveryRows }
                    case .home:
                        if library.hasMusic {
                            musicHome
                        } else if mode == .normal {
                            notices
                            QueueButton()
                            home
                        } else {
                            if mode == .mixed { reachableRows }
                            if library.hasListening && library.listening.catalogueIssue == .rejected {
                                ListeningSourceButton()
                            }
                            if library.journals.values.contains(where: { !$0.positions.isEmpty }) {
                                if library.journals.values.contains(where: { journal in
                                    !journal.keepsOnDisk || journal.positions.contains { $0.remote != nil }
                                }) {
                                    pendingPositions
                                } else {
                                    DisclosureGroup("Saved playback positions") { pendingPositions }
                                }
                            }
                            if library.failures.values.contains(where: { $0 != .offline }) { notices }
                        }
                    case .live: live
                    #if os(iOS)
                        case .library where library.usesMusicTabs && (!library.accounts.isEmpty || library.hasListening):
                            combinedLibrary
                    #endif
                    case .library where library.hasMusic && library.accounts.isEmpty:
                        MusicLanding(page: .library)
                    case .library:
                        let booksOnly = library.hasListening && library.servers.isEmpty
                        if booksOnly && mode == .local {
                            DeviceShelf(mode: mode, play: play)
                            if library.listening.catalogueIssue == .rejected { ListeningSourceButton() }
                        } else {
                            DownloadLink()
                        }
                        notices
                        if library.hasListening && library.films.isEmpty {
                            if !booksOnly || mode != .local { ListeningShelf(audio: library.listening) }
                        } else if library.servers.isEmpty {
                            add(.jellyfin)
                        } else if library.films.isEmpty {
                            empty("No films or episodes yet")
                        } else {
                            #if os(macOS)
                                @Bindable var mac = mac
                                LibraryGrid(folder: $mac.folder).id(library.servers.first?.id)
                            #else
                                LibraryGrid().id(library.servers.first?.id)
                            #endif
                        }
                    case .search:
                        #if os(iOS)
                            if library.usesMusicTabs { discoverySearch } else { results }
                        #else
                            results
                        #endif
                    }
                }
                // Let the viewport supply any trailing space. A horizontal
                // scroll view must not stretch to fill a short Home page.
                .fixedSize(horizontal: false, vertical: library.hasMusic && destination != .live)
                .padding([.horizontal, .bottom], catalogueInset)
                #if os(iOS)
                    .padding(.top, library.usesMusicTabs ? 18 : (destination == .search ? catalogueInset : layout.top))
                #else
                    .padding(.top, catalogueInset)
                #endif
                .frame(maxWidth: 1320, alignment: .leading).frame(maxWidth: .infinity)
            #endif
        }
        #if os(tvOS)
            .modifier(TVStageScroll())
            .scrollIndicators(.hidden)
            .background(Color.black.ignoresSafeArea())
            .ignoresSafeArea(.container, edges: featuredFilm == nil ? [] : [.top, .horizontal])
        #endif
        #if os(iOS)
            .scrollDismissesKeyboard(.immediately)
            .scrollEdgeEffectStyle(largeText || solid || contrast == .increased ? .hard : nil, for: .vertical)
        #endif
        .id(destination)
    }

    #if os(tvOS)
        @ViewBuilder private func television(featuredFilm: Film?) -> some View {
            VStack(alignment: .leading, spacing: 40) {
                if destination == .home {
                    if let film = featuredFilm {
                        Highlights(first: film, compact: false, play: play).id(film.id)
                    } else if !library.hasMusic, let channel = featuredFavourite {
                        liveHeader(channel).padding(.top, 60)
                    }
                } else if destination != .search && !(destination == .library && library.hasListening && library.films.isEmpty) {
                    Text(LocalizedStringKey(destination.rawValue)).font(.title.bold()).accessibilityAddTraits(.isHeader)
                        .padding(.top, library.hasMusic && [.watch, .listen, .discover, .library].contains(destination) ? 76 : 0)
                }
                pendingPositions
                if destination != .settings { notices }
                switch destination {
                case .home where library.hasMusic:
                    VStack(alignment: .leading, spacing: musicHomeSpacing) { musicHome }.padding(.top, 58)
                case .watch:
                    watchLinks
                    QueueButton()
                    TVHome(now: now, tune: tune, play: play, watchOnly: true)
                case .listen:
                    MusicLanding(page: .listen)
                case .discover:
                    MusicLanding(page: .discover, scopeSelection: $catalogueOpen)
                    if !catalogueOpen { discoveryRows }
                case .library where library.hasMusic && library.accounts.isEmpty:
                    MusicLanding(page: .library)
                case .home:
                    QueueButton()
                    TVHome(now: now, tune: tune, play: play)
                case .library:
                    if library.hasListening && library.films.isEmpty {
                        ListeningShelf(audio: library.listening)
                    } else if library.servers.isEmpty {
                        add(.jellyfin)
                    } else if library.films.isEmpty {
                        empty("No films or episodes yet")
                    } else {
                        LibraryGrid().id(library.servers.first?.id)
                    }
                case .watchlist:
                    if library.servers.isEmpty {
                        add(.jellyfin)
                    } else if library.watchlist.isEmpty {
                        ContentUnavailableView("Your Watchlist is empty", systemImage: "bookmark",
                            description: Text("Use + on a movie or series to save it to your Jellyfin favourites."))
                            .centeredResult()
                    } else {
                        PosterGrid(titles: library.watchlist)
                    }
                case .search: results
                case .live: live
                case .settings:
                    TVPreferences(manage: manage)
                }
            }
            .padding(.horizontal, featuredFilm == nil ? 0 : TVLayout.margin)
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
                    Text(show.title).font(.title.bold()).lineLimit(2).frame(maxWidth: 1250, alignment: .leading)
                }
                Button {
                    tune(channel, within: library.favourites)
                } label: {
                    Label("Watch live", systemImage: "play.fill")
                }.playbackButtonStyle().buttonBorderShape(.capsule).accessibilityIdentifier("featured.play")
            }.focusSection()
        }
    #endif

    private var featuredFavourite: Channel? {
        let favourites = library.favourites
        if let id = selection.lastChannel, let selected = favourites.first(where: { $0.id == id }) { return selected }
        return favourites.first
    }

    #if os(tvOS)
        @ViewBuilder private var watchLinks: some View {
            ScrollView(.horizontal) {
                HStack(spacing: 24) {
                    if !library.servers.isEmpty {
                        NavigationLink {
                            Browse(destination: .library, manage: manage, renew: renew).navigationTitle("Library")
                        } label: { Label("Library", systemImage: "books.vertical") }
                    }
                    NavigationLink {
                        Browse(selection: selection, destination: .live, manage: manage, renew: renew).navigationTitle("Live TV")
                    } label: { Label("Live TV", systemImage: "tv") }
                    NavigationLink {
                        Browse(destination: .watchlist, manage: manage, renew: renew)
                    } label: { Label("Watchlist", systemImage: "bookmark") }
                    Button { library.showFiles = true } label: { Label("Files & Folders", systemImage: "folder") }
                }
            }.scrollIndicators(.hidden).scrollClipDisabled()
        }
    #endif

    private var musicHomeSpacing: CGFloat {
        #if os(tvOS)
            72
        #else
            MusicLayout.gap
        #endif
    }

    @State private var newAlbums: [MusicAlbum] = []

    /// Empty horizontal previews must not contribute a second section gap.
    private var previewClient: OpenSubsonic? {
        guard library.usesMusicTabs, library.music.recent.isEmpty else { return nil }
        return library.music.accounts.client
    }

    #if os(iOS)
        @ViewBuilder private func homeTitles(_ title: String, _ items: [Catalogue.Title], featured: Bool) -> some View {
            if !items.isEmpty {
                VStack(alignment: .leading, spacing: MusicLayout.headingGap) {
                    heading(title)
                    if featured {
                        CatalogueRail(inset: catalogueInset, spacing: 14, fitCaptions: true) {
                            ForEach(items) { item in
                                HomeBackdrop(title: item)
                                    .containerRelativeFrame(.horizontal) { width, _ in
                                        min(440, width - (items.count == 1 || largeText ? 0 : 32))
                                    }
                            }
                        }
                    } else {
                        PosterRail(titles: items, inset: catalogueInset, compact: true)
                    }
                }
            }
        }

        @ViewBuilder private func homeVideos(_ row: ShelfRow, _ films: [Film]) -> some View {
            if !films.isEmpty {
                VStack(alignment: .leading, spacing: MusicLayout.headingGap) {
                    heading(row.rawValue)
                    rail(films)
                }
            }
        }

        private var personalHome: some View {
            let resume = library.continueWatching.filter(canReach)
            let selection = HomeSuggestions(
                catalogue: library.catalogue, discovery: library.discovery, matches: library.matches,
                continuing: resume, next: library.nextUp, saved: library.watchlist, history: library.recentlyWatched,
                available: { canReach($0) && !library.isDismissed($0) })
            let order = ShelfRow.ordered(rowOrder, listening: true, mixedPhone: true)
            return ForEach(order) { row in
                switch row {
                case .resume: homeVideos(row, resume)
                case .listening:
                    if library.hasListening && library.listening.catalogueIssue != .rejected {
                        if library.listening.resumeBook != nil {
                            HomeListening(audio: library.listening, keepCover: true)
                        } else if !library.listening.shelf.recentlyAdded.isEmpty {
                            librarySection(.audiobooks, heading: "New Audiobooks", all: "All Audiobooks", key: "home.books") {
                                BookGrid(audio: library.listening, series: [], singles: library.listening.shelf.recentlyAdded,
                                         shelfInset: catalogueInset)
                            }
                        } else if !library.listening.books.isEmpty {
                            HomeListening(audio: library.listening)
                        }
                    }
                    if let previewClient {
                        let albums = newAlbums.filter { $0.id.scope == previewClient.scope }
                        MusicShelf(title: "Recently Added", items: albums.map(MusicCollection.album))
                    } else {
                        MusicShelf(title: "Recently Played in Music", items: library.music.recent)
                    }
                case .picks:
                    homeTitles(row.rawValue, selection.picks, featured: true)
                    homeTitles("Library", selection.undated, featured: true)
                case .movies:
                    homeTitles(row.rawValue, selection.movies, featured: selection.picks.isEmpty)
                case .shows:
                    homeTitles(row.rawValue, selection.shows, featured: selection.picks.isEmpty && selection.movies.isEmpty)
                case .next: homeVideos(row, selection.next)
                case .saved: homeTitles(row.rawValue, selection.saved, featured: false)
                case .live: favouritePreview
                case .episodes: homeVideos(row, selection.episodes)
                case .history: homeVideos(row, selection.history)
                }
            }
        }
    #endif

    @ViewBuilder private var musicHome: some View {
        if library.accounts.isEmpty && !(library.usesMusicTabs && library.hasListening) {
            MusicLanding(page: .home)
        } else {
            VStack(alignment: .leading, spacing: musicHomeSpacing) {
                if library.usesMusicTabs {
                    #if os(iOS)
                        personalHome
                    #endif
                } else {
                    ForEach(ShelfRow.ordered(rowOrder, listening: true)) { row in
                        switch row {
                        case .resume:
                            let films = library.continueWatching
                            if !films.isEmpty {
                                #if os(tvOS)
                                    TVShelf(title: row.rawValue) { TVFilmRail(films: films, play: play) }
                                #else
                                    VStack(alignment: .leading, spacing: MusicLayout.headingGap) {
                                        heading(row.rawValue)
                                        rail(films)
                                    }
                                #endif
                            }
                        case .listening:
                            if library.hasListening { HomeListening(audio: library.listening) }
                            MusicShelf(title: "Recently Played in Music", items: library.music.recent)
                        case .live:
                            #if os(tvOS)
                                if !library.favourites.isEmpty {
                                    TVShelf(title: row.title) {
                                        TVRail {
                                            ForEach(library.favourites) { channel in
                                                Button { tune(channel, within: library.favourites) } label: {
                                                    HStack {
                                                        StationMark(channel: channel)
                                                        Text(verbatim: channel.name)
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            #else
                                favouritePreview
                            #endif
                        default: EmptyView()
                        }
                    }
                    if library.music.recent.isEmpty && library.continueWatching.isEmpty && !library.hasListening {
                        MusicLanding(page: .home)
                    }
                    if library.favourites.isEmpty, !library.channels.isEmpty {
                        NavigationLink {
                            Browse(selection: selection, destination: .live, manage: manage, renew: renew).navigationTitle("Live TV")
                        } label: { Label("Live TV", systemImage: "tv") }
                    }
                }
            }
            .task(id: previewClient?.readerID) {
                newAlbums = []
                guard let client = previewClient else { return }
                if let saved = await client.savedPreview(collections: false),
                   !Task.isCancelled, previewClient?.readerID == client.readerID {
                    newAlbums = Array(saved.albums.prefix(12))
                }
                do {
                    let items = try await client.previewAlbums()
                    guard !Task.isCancelled, previewClient?.readerID == client.readerID else { return }
                    newAlbums = Array(items.prefix(12))
                } catch {
                    if !Task.isCancelled, previewClient?.readerID == client.readerID,
                       (error as? MusicLibraryError)?.invalidatesPreview == true { newAlbums = [] }
                }
            }
        }
        #if os(tvOS)
            HStack {
                NavigationLink {
                    TVPreferences(manage: manage)
                } label: { Label("Settings", systemImage: "gearshape") }
                Button { manage(nil) } label: { Label("Manage Sources", systemImage: "plus.circle") }
            }
        #endif
    }

    private func rail(_ films: [Film]) -> some View {
        let detailLines = films.contains(where: \.isEpisode) ? 2 : 1
        let fitCaptions = library.hasMusic && films.count <= 24
        return CatalogueRail(inset: catalogueInset, spacing: 16, fitCaptions: fitCaptions) {
            ForEach(films) { film in
                playable(film, shelfLines: fitCaptions ? nil : detailLines, compactCaption: library.usesMusicTabs)
                    .shelfTile(preferred: posterWidth, spacing: 16)
                    .contextMenu {
                        FilmActions(film: film)
                        if let title = library.catalogue.title(for: film) {
                            NavigationLink("Show Details", value: TitleRoute(id: title.id))
                        }
                    }
            }
        }
    }

    @ViewBuilder private var discoveryRows: some View {
        let audio = library.listening
        let books = library.hasListening && audio.catalogueIssue != .rejected ? audio.shelf.recentlyAdded : []
        let next = library.nextUp.filter { film in
            guard let source = library.account(for: film) else { return false }
            return library.failures[source.id] != .rejected
        }
        #if os(tvOS)
            if !books.isEmpty {
                TVShelf(title: "New Audiobooks") {
                    BookGrid(audio: audio, series: [], singles: Array(books.prefix(5)))
                }
            }
            if !next.isEmpty {
                TVShelf(title: ShelfRow.next.rawValue) { TVFilmRail(films: next, play: play) }
            }
            if !library.discovery.recommendations.isEmpty {
                TVShelf(title: "For You") { PosterRail(titles: library.discovery.recommendations) }
            }
        #else
            if !books.isEmpty {
                VStack(alignment: .leading, spacing: MusicLayout.headingGap) {
                    heading("New Audiobooks")
                    #if os(macOS)
                        BookGrid(audio: audio, series: [], singles: Array(books.prefix(5)))
                    #else
                        BookGrid(audio: audio, series: [], singles: books, shelfInset: catalogueInset)
                    #endif
                }
            }
            if !next.isEmpty {
                VStack(alignment: .leading, spacing: MusicLayout.headingGap) {
                    heading(ShelfRow.next.rawValue)
                    rail(next)
                }
            }
            posterRow(.picks, library.discovery.recommendations)
            posterRow(.movies, library.discovery.movies)
            posterRow(.shows, library.discovery.shows)
        #endif
        requestLinks("", usingFilters: false)
    }

    @ViewBuilder private func posterRow(_ row: ShelfRow, _ titles: [Catalogue.Title]) -> some View {
        if !titles.isEmpty {
            VStack(alignment: .leading, spacing: library.hasMusic ? MusicLayout.headingGap : (compact ? 15 : 22)) {
                heading(row.rawValue)
                PosterRail(titles: library.matches.unique(titles), inset: catalogueInset)
            }
        }
    }

    #if !os(tvOS)
        private var allFavourites: some View {
            restoringChannel(in: CatalogueScrollView {
                let favourites = library.favourites
                if favourites.isEmpty {
                    ContentUnavailableView("No favourites yet", systemImage: "star",
                        description: Text("Use the star next to a channel to add it here."))
                } else {
                    channels(favourites)
                        .padding(catalogueInset)
                        .frame(maxWidth: 1320)
                        .frame(maxWidth: .infinity)
                }
            })
            .navigationTitle("Favourite Channels")
            .task { await updateTime() }
        }

        @ViewBuilder private var favouritePreview: some View {
            let favourites = library.favourites
            let visible = 3
            if !favourites.isEmpty {
                VStack(alignment: .leading, spacing: library.hasMusic ? MusicLayout.headingGap : (compact ? 15 : 22)) {
                    if favourites.count > visible {
                        HomeSectionHeading(title: "Favourite Channels") {
                            HomeCollection.favourites.link("All (\(favourites.count))")
                                .accessibilityLabel("All Favourite Channels")
                                .accessibilityValue(Text(favourites.count, format: .number))
                                .accessibilityIdentifier("home.allFavourites")
                        }
                    } else {
                        heading(ShelfRow.live.title)
                    }
                    channels(favourites, visibleLimit: visible)
                }
            }
        }

        private func canReach(_ film: Film) -> Bool {
            guard let account = library.account(for: film) else { return false }
            return library.failures[account.id] == nil
        }

        @ViewBuilder private var reachableRows: some View {
            let resume = library.continueWatching.filter { canReach($0) && library.matchingDownload($0, preferredSource: nil) == nil }
            if !resume.isEmpty {
                heading("Continue Watching")
                rail(resume)
            }
            if library.hasListening, library.listening.catalogueIssue == nil {
                HomeListening(audio: library.listening)
            }
            let favourites = library.favourites.filter { channel in
                guard let account = library.account(for: channel) else { return false }
                return library.failures[account.id] == nil
            }
            if !favourites.isEmpty {
                heading("Favourites")
                channels(favourites, visibleLimit: 5)
            }
            posterRow(.movies, library.catalogue.movies.filter { canReach($0.suggested) })
            posterRow(.shows, library.catalogue.shows.filter { canReach($0.suggested) })
        }

        @ViewBuilder private var home: some View {
            let resume = library.continueWatching
            let upcoming = library.nextUp.filter { destination == .watch || $0.id != library.featuredFilm?.id }
            ForEach(ShelfRow.ordered(rowOrder, listening: library.hasListening && destination != .watch)) { row in
                switch row {
                case .resume:
                    if resume.count > (destination == .watch ? 0 : 1) {
                        VStack(alignment: .leading, spacing: library.hasMusic ? MusicLayout.headingGap : (compact ? 15 : 22)) {
                            heading(row.rawValue)
                            rail(Array(resume.dropFirst(destination == .watch ? 0 : 1)))
                        }
                    }
                case .listening:
                    HomeListening(audio: library.listening)
                case .next:
                    if !upcoming.isEmpty {
                        VStack(alignment: .leading, spacing: library.hasMusic ? MusicLayout.headingGap : (compact ? 15 : 22)) {
                            heading(row.rawValue)
                            rail(upcoming)
                        }
                    }
                case .live: favouritePreview
                case .saved: posterRow(row, library.watchlist)
                case .picks: posterRow(row, library.discovery.recommendations)
                case .movies: posterRow(row, library.discovery.movies)
                case .shows: posterRow(row, library.discovery.shows)
                case .history:
                    if !library.recentlyWatched.isEmpty {
                        VStack(alignment: .leading, spacing: library.hasMusic ? MusicLayout.headingGap : (compact ? 15 : 22)) {
                            heading(row.rawValue)
                            rail(library.recentlyWatched)
                        }
                    }
                case .episodes:
                    if !library.discovery.episodes.isEmpty {
                        VStack(alignment: .leading, spacing: library.hasMusic ? MusicLayout.headingGap : (compact ? 15 : 22)) {
                            heading(row.rawValue)
                            rail(library.discovery.episodes)
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: library.hasMusic ? MusicLayout.headingGap : (compact ? 15 : 22)) {
                heading("Your sources")
                Button { library.showFiles = true } label: { Label("Files & Folders", systemImage: "folder") }
                ForEach(Source.allCases) { source in
                    if library.accounts[source] != nil {
                        Button {
                            manage(source)
                        } label: {
                            StatusRow(source: source)
                        }.buttonStyle(.plain)
                    }
                }
                if library.hasListening {
                    ListeningSourceButton(identifier: "home.listeningSource").buttonStyle(.plain)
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
        }
    #endif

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
                    }.playbackButtonStyle()
                }.centeredResult()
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
        } else if let progress = library.initialXtreamLoad {
            XtreamLoadView(load: progress).centeredResult()
        } else {
            ContentUnavailableView {
                Label("No channels", systemImage: "tv")
            } actions: {
                if !library.live.original {
                    Button("Show original playlist") { library.updateLive { $0.original = true } }
                }
            }.centeredResult()
        }
    }

    private var filtered: Bool { scope != .all || filters.searchConnection != nil || filters.musicSearchOnly || filters.bookSearchOnly }

    private enum SearchKind: Hashable {
        case media(SearchScope), music, books
        var label: String {
            switch self {
            case .media(let scope): scope.rawValue
            case .music: "Music"
            case .books: "Audiobooks"
            }
        }
    }

    private enum SearchSource: Hashable {
        case media(UUID?), music(UUID), books
    }

    private var searchKind: SearchKind {
        if library.usesMusicTabs && filters.musicSearchOnly { return .music }
        if library.usesMusicTabs && filters.bookSearchOnly { return .books }
        return .media(scope)
    }

    private func selectKind(_ kind: SearchKind) {
        switch kind {
        case .music:
            clearFilters()
            filters.musicSearchOnly = true
        case .books:
            clearFilters()
            filters.bookSearchOnly = true
        case .media(let value):
            filters.bookSearchOnly = false
            filters.musicSearchOnly = false
            filters.musicSearchSource = nil
            filters.selectedScope = value
            if let searchConnection = filters.searchConnection, let account = library.connections[searchConnection],
               !value.accepts(account.source) { filters.searchConnection = nil }
        }
    }

    private func selectSource(_ source: SearchSource) {
        switch source {
        case .books: selectKind(.books)
        case .music(let id):
            selectKind(.music)
            filters.musicSearchSource = id
        case .media(let id):
            filters.searchConnection = id
            if let id, let account = library.connections[id], !scope.accepts(account.source) { filters.selectedScope = .all }
        }
    }

    private func clearFilters() {
        filters.bookSearchOnly = false
        filters.musicSearchOnly = false
        filters.musicSearchSource = nil
        filters.selectedScope = .all
        filters.searchConnection = nil
    }

    private var searchFilters: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { filterMenus }.fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .leading, spacing: 8) { filterMenus }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        #if os(tvOS)
            .focusSection()
        #endif
    }

    @ViewBuilder private var filterMenus: some View {
        let sources = library.ordered
        let current = sources.first { $0.id == filters.searchConnection }
        Menu {
            Picker("Search in", selection: Binding(get: { searchKind }, set: selectKind)) {
                ForEach(SearchScope.allCases.filter { offers($0) }) { type in
                    Text(LocalizedStringKey(type.rawValue)).tag(SearchKind.media(type))
                }
                if library.usesMusicTabs {
                    if library.hasListening { Text("Audiobooks").tag(SearchKind.books) }
                    Text("Music").tag(SearchKind.music)
                }
            }
        } label: {
            filterLabel(locale.label(searchKind.label), active: searchKind != .media(.all))
        }
        .accessibilityLabel("Search in")
        .accessibilityValue(Text(LocalizedStringKey(searchKind.label)))
        .accessibilityIdentifier("search.scope")
        if (sources.count > 1 || library.usesMusicTabs) && !filters.musicSearchOnly && !filters.bookSearchOnly {
            Menu {
                Picker("Source", selection: Binding(get: { SearchSource.media(filters.searchConnection) }, set: selectSource)) {
                    Text("All Sources").tag(SearchSource.media(nil))
                    ForEach(sources) { account in Text(account.label).tag(SearchSource.media(account.id)) }
                    if library.usesMusicTabs {
                        if library.hasListening { Text("Audiobookshelf").tag(SearchSource.books) }
                        ForEach(library.music.accounts.connections) { account in
                            Text(verbatim: account.name).tag(SearchSource.music(account.id))
                        }
                    }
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

    private var musicSourceMenu: some View {
        Menu {
            Picker("Music", selection: $filters.musicSearchSource) {
                Text("All Sources").tag(nil as UUID?)
                ForEach(library.music.accounts.connections) { account in
                    Text(verbatim: account.name).tag(Optional(account.id))
                }
            }
        } label: { Label("Music Sources", systemImage: "music.note.list") }
    }

    @ViewBuilder private func requestLinks(_ term: String, usingFilters: Bool = true) -> some View {
        #if KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS)))
        if !library.requestPairs.isEmpty {
            if !usingFilters {
                RequestLinks(search: term)
            } else if filters.bookSearchOnly {
                RequestLinks(search: term, booksOnly: true)
            } else if !filters.musicSearchOnly, [.all, .movies, .series, .episodes].contains(scope) {
                RequestLinks(search: term, videoOnly: scope != .all, connection: filters.searchConnection)
            }
        }
        #endif
    }

    @ViewBuilder private var results: some View {
        let request = lookup
        let term = request.term
        let musicOnly = library.hasMusic && library.accounts.isEmpty && !library.hasListening
        let showMusic = library.hasMusic && (filters.musicSearchOnly || musicOnly || !filtered)
        if library.usesMusicTabs && !musicOnly { searchFilters }
        if library.hasMusic {
            HStack {
                if !musicOnly && !library.usesMusicTabs {
                    Toggle("Music", isOn: $filters.musicSearchOnly)
                        #if !os(tvOS)
                            .toggleStyle(.button)
                        #endif
                }
                if showMusic && library.music.accounts.connections.count > 1 {
                    musicSourceMenu
                }
            }
            if showMusic && !term.isEmpty {
                let sources = library.music.accounts.connections.filter { filters.musicSearchSource == nil || filters.musicSearchSource == $0.id }
                if sources.count > 1 {
                    let readers = sources.map { library.music.accounts.client(for: $0.id)?.readerID ?? $0.id }
                    MusicResultShelves(term: term, sources: sources, hasOtherResults: !musicOnly && !filters.musicSearchOnly,
                                       inset: nil, filtered: false, reset: {})
                        .id(MusicResultShelves.Query(term: term, readers: readers))
                } else if let source = sources.first {
                    MusicSearchResults(source: source, query: term).id(term)
                }
            }
        }
        if !(library.hasMusic && (musicOnly || filters.musicSearchOnly)) {
            if !library.usesMusicTabs { searchFilters }
            catalogueResults(term: term, request: request, showMusic: showMusic)
            requestLinks(term)
        } else if term.isEmpty {
            empty("Search your music library")
        }
    }

    @ViewBuilder private func catalogueResults(term: String, request: SearchRequest, showMusic: Bool) -> some View {
        if term.isEmpty {
            #if os(tvOS)
                if !library.catalogue.recentlyAdded.isEmpty && !filtered {
                    TVShelf(title: "Recently Added") {
                        PosterRail(titles: library.catalogue.recentlyAdded)
                    }
                } else {
                    empty(showMusic ? "Search music, video, books and live channels" : "Search your library and live channels")
                }
            #else
                empty(showMusic ? "Search music, video, books and live channels" : "Search your library and live channels")
            #endif
        } else if completedSearch != request {
            ProgressView().centeredResult().accessibilityLabel("Searching…")
        } else {
            let (bookSeries, books) = filtered ? ([], []) : library.matchingBooks(term)
            let stations = scope.includes(.channels) ? stationResults.filter(\.nameMatch).map(\.channel) : []
            let shows = scope.includes(.programmes) ? stationResults.filter { !$0.shows.isEmpty } : []
            if stations.isEmpty && shows.isEmpty && mediaResults.titles.isEmpty && mediaResults.episodes.isEmpty
                && mediaResults.people.isEmpty && books.isEmpty && bookSeries.isEmpty && !showMusic
            {
                ContentUnavailableView {
                    Label("No results for “\(term)”", systemImage: "magnifyingglass")
                } actions: {
                    if filtered { Button("Reset Filters", action: clearFilters) }
                }.centeredResult()
            }
            if !mediaResults.titles.isEmpty {
                heading("Library")
                PosterGrid(titles: Array(mediaResults.titles.prefix(limit)))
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
            if !books.isEmpty || !bookSeries.isEmpty {
                heading("Audiobooks")
                if !bookSeries.isEmpty {
                    BookGrid(audio: library.listening, series: Array(bookSeries.prefix(limit)), singles: [])
                }
                BookRows(audio: library.listening, books: Array(books.prefix(limit)), directEpisodes: true)
            }
            if !stations.isEmpty {
                heading("Live TV")
                channels(Array(stations.prefix(limit)))
            }
            if !shows.isEmpty {
                heading("Programmes")
                programmes(shows)
            }
            if [
                stations.count, shows.count, mediaResults.people.count, mediaResults.titles.count,
                mediaResults.episodes.count, books.count, bookSeries.count,
            ].contains(where: { $0 > limit }) {
                Button("Show More") { limit += 60 }
            }
        }
    }

    private func programmes(_ shows: [StationIndex.Match]) -> some View {
        stationRows(spacing: 14) {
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

    private func heading(_ title: String) -> some View {
        Text(LocalizedStringKey(title)).font(.title2.bold()).accessibilityAddTraits(.isHeader)
    }

    private func empty(_ title: String) -> some View {
        Text(LocalizedStringKey(title)).font(.headline).foregroundStyle(detailColor).padding(.vertical)
            .centeredResult()
    }

    private func add(_ source: Source) -> some View {
        Button {
            manage(source)
        } label: {
            Label("Connect \(source.rawValue)", systemImage: "plus.circle")
        }
    }

    private func playable(_ film: Film, shelfLines: Int? = nil, compactCaption: Bool = false) -> some View {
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
                if compactCaption {
                    // A long title outside the visible part of a rail must not push
                    // the following section down. VoiceOver gets the full label.
                    Text(film.name).font(.headline).lineLimit(1)
                    Text(film.subtitle).foregroundStyle(detailColor).lineLimit(1)
                } else if let shelfLines {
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

    @ViewBuilder private func stationRows<Content: View>(spacing: CGFloat, @ViewBuilder content: @escaping () -> Content) -> some View {
        #if os(tvOS)
            // The focus engine needs a destination even when the first row is below the movie grid.
            VStack(alignment: .leading, spacing: spacing, content: content)
        #elseif os(iOS)
            if destination == .search && library.usesMusicTabs {
                CatalogueRail(inset: catalogueInset, spacing: spacing, fitCaptions: true) {
                    content().shelfTile(preferred: 340, spacing: spacing)
                }
            } else {
                LazyVStack(alignment: .leading, spacing: spacing, content: content)
            }
        #else
            LazyVStack(alignment: .leading, spacing: spacing, content: content)
        #endif
    }

    @ViewBuilder private func channels(_ items: [Channel], visibleLimit: Int? = nil) -> some View {
        stationRows(spacing: 12) {
            // Only limit the rows. Stepping during playback still uses the entire launching list.
            ForEach(items.prefix(visibleLimit ?? items.count)) { channel in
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
                if destination != .search || !library.usesMusicTabs { Divider() }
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

private struct GuideNotice: View {
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var type
    let provider: String?
    let saved: Date?
    let updating: Bool
    let reload: () -> Void

    var body: some View {
        let layout = type.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Image(systemName: saved == nil ? "calendar" : "clock")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    if let provider {
                        Text(verbatim: provider).font(.footnote.weight(.medium))
                    }
                    Text(saved == nil ? "Guide unavailable" : "Guide out of date")
                        .font(.subheadline.weight(.semibold))
                    Group {
                        if let saved {
                            Text("As of \(saved.formatted(.dateTime.day().month().year().hour().minute().locale(locale)))")
                        } else {
                            Text("You can still watch live TV.")
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(.primary.opacity(0.72))
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("guide.status")

            Button(action: reload) {
                Text("Reload").font(.subheadline.weight(.semibold))
                    #if os(iOS)
                        .frame(minHeight: 44)
                    #endif
                    .contentShape(Rectangle())
                    .opacity(updating ? 0 : 1)
                    .overlay { if updating { ProgressView() } }
            }
            #if os(iOS)
                .buttonStyle(.borderless)
            #endif
            .fixedSize(horizontal: !type.isAccessibilitySize, vertical: true)
            .disabled(updating)
            .accessibilityLabel(updating ? "Updating guide…" : "Retry guide")
            .accessibilityIdentifier("guide.retry")
        }
        #if os(tvOS)
            .padding(.horizontal, 34).padding(.vertical, 22)
            .background(.quaternary, in: .rect(cornerRadius: 28))
        #else
            .padding(.horizontal, 14).padding(.vertical, 10)
            #if os(iOS)
                .background(Color(uiColor: .secondarySystemBackground), in: .rect(cornerRadius: 16))
            #else
                .background(.quaternary, in: .rect(cornerRadius: 16))
            #endif
        #endif
    }
}

#if !os(tvOS)
    private struct DownloadLink: View {
        @Environment(Library.self) private var library
        @Environment(\.locale) private var locale

        var body: some View {
            let count = library.readyVideos.count + library.listening.availableBooks.count
            NavigationLink(value: HomeCollection.downloads) {
                HStack {
                    Label("Downloads", systemImage: "arrow.down.circle")
                    Spacer()
                    Text(count, format: .number).monospacedDigit().foregroundStyle(.secondary)
                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                }.frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Downloads")
            .accessibilityValue(Text(verbatim: locale.label("Available Offline") + " · " + count.formatted(.number.locale(locale))))
            .accessibilityIdentifier("library.downloads")
        }
    }

    /// The same saved title can be opened from Library, Home and Downloads.
    /// Use the current catalogue entry for its position, never the download-time snapshot.
    private struct DeviceShelf: View {
        @Environment(Library.self) private var library
        @Environment(Playback.self) private var playback
        @Environment(\.locale) private var locale
        @Environment(\.dynamicTypeSize) private var type
        let mode: DownloadHome
        let play: (Film) -> Void

        private enum Item: Identifiable {
            case video(Film)
            case book(Audiobook)

            var id: String {
                switch self {
                case .video(let film): "film." + film.id
                case .book(let book): "book." + book.id
                }
            }

            var position: Double {
                switch self {
                case .video(let film): film.hasProgress ? film.position : 0
                case .book(let book): book.progress?.resume ?? 0
                }
            }
        }

        private var items: [Item] {
            let ready = Set(library.readyVideos.map { $0.film.id })
            let videos = ready.isEmpty ? [] : library.films.filter { ready.contains($0.id) }
            return library.listening.availableBooks.map(Item.book) + videos.map(Item.video)
        }

        var body: some View {
            let saved = items
            let resumable = saved.filter { $0.position > 0 }
            let remaining = saved.filter { $0.position == 0 }
            let audio = library.listening
            let paused = library.offlineCopies.contains { $0.digest == nil }
                || (audio.enabled && audio.catalogueIssue != .rejected && audio.downloads.values.contains { !$0.finished })
            VStack(alignment: .leading, spacing: 14) {
                status
                if saved.isEmpty && mode == .local {
                    ContentUnavailableView {
                        Label("No offline titles", systemImage: "arrow.down.circle")
                    } description: {
                        if paused {
                            Text("Open Downloads to check your transfers. Resume them when the source is available.")
                        } else {
                            Text("When a source is available, open a film, episode or audiobook and choose Download.")
                        }
                    }
                }
                if !resumable.isEmpty { section("Resume", items: resumable) }
                if !remaining.isEmpty { section("On This Device", items: remaining) }
                DownloadLink()
            }
            .accessibilityIdentifier("home.device")
        }

        private var status: some View {
            let unavailable = library.ordered.filter { library.failures[$0.id] != nil }
            let audioFailed = library.hasListening && library.listening.catalogueIssue != nil
            let names = unavailable.map(\.label) + (audioFailed ? ["Audiobookshelf"] : [])
            let retryable = (unavailable.compactMap { library.failures[$0.id] }
                + [library.listening.catalogueIssue].compactMap { $0 })
                .contains { $0 != .rejected && $0 != .keychain }
            let checking = unavailable.contains { library.busy.contains($0.id) } || library.listening.refreshing
            let layout = type.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 12))
            return layout {
                Group {
                    if mode == .local {
                        Label("Sources unavailable", systemImage: "externaldrive.badge.exclamationmark")
                    } else {
                        Label("\(names.formatted(.list(type: .and).locale(locale))) unavailable",
                              systemImage: "exclamationmark.triangle")
                    }
                }
                .font(.subheadline.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                if retryable {
                    Button {
                        Task { await library.retryUnavailableSources() }
                    } label: {
                        Label(checking ? "Checking…" : "Try Again", systemImage: "arrow.clockwise")
                            .fixedSize(horizontal: !type.isAccessibilitySize, vertical: true)
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.borderless)
                    .disabled(checking)
                    .accessibilityIdentifier("home.retry")
                }
            }
            .padding(.horizontal, 12)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
        }

        private func section(_ title: LocalizedStringKey, items: [Item]) -> some View {
            VStack(alignment: .leading, spacing: 12) {
                Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                ForEach(items.prefix(6)) { item in
                    switch item {
                    case .book(let book):
                        if let copy = library.listening.copy(for: book) {
                            row(item, name: book.title, detail: book.author ?? locale.label("Audiobook"),
                                route: HomeCollection.book(copy.id), action: { library.listening.start(book) }) {
                                BookCover(audio: library.listening, book: book, size: 60)
                            }
                        }
                    case .video(let film):
                        row(item, name: film.name, detail: film.subtitle, route: TitleRoute(id: library.catalogue.title(for: film)?.id ?? film.id),
                            action: { play(film) }) {
                            Artwork(film: film, still: film.isEpisode)
                                .frame(width: 60, height: 60)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                    }
                }
            }
        }

        private func row<Route: Hashable, Art: View>(_ item: Item, name: String, detail: String,
            route: Route, action: @escaping () -> Void, @ViewBuilder art: () -> Art
        ) -> some View {
            HStack(spacing: 12) {
                NavigationLink(value: route) {
                    HStack(spacing: 12) {
                        if !type.isAccessibilitySize { art().accessibilityHidden(true) }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: name).font(.headline)
                            if !detail.isEmpty {
                                Text(verbatim: detail).font(.subheadline).foregroundStyle(.secondary)
                            }
                            Label {
                                Text(verbatim: locale.label("Available Offline")
                                    + (item.position > 0 ? " · " + item.position.timestamp : ""))
                            } icon: { Image(systemName: "checkmark.circle.fill") }
                            .font(.caption).foregroundStyle(.secondary)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Button(action: action) {
                    Image(systemName: "play.circle.fill").font(.largeTitle).foregroundStyle(.tint)
                        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(playback.choice != nil)
                .accessibilityLabel(Text(verbatim: name))
                .accessibilityValue(item.position > 0 ? "Resume at \(item.position.timestamp)" : "Play")
                .accessibilityIdentifier("home.local.play")
            }
        }
    }
#endif
