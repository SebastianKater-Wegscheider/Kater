// SPDX-License-Identifier: MPL-2.0
import MediaCore
import SwiftUI

enum MusicLayout {
    #if os(tvOS)
        static let headingGap: CGFloat = 33
        static let gap: CGFloat = 66
        static let tile: CGFloat = 282
        static let inset: CGFloat = 0
    #else
        static let headingGap: CGFloat = 12
        static let gap: CGFloat = 30
        static let tile: CGFloat = 152
        static let inset: CGFloat = 18
    #endif
}

struct MusicCover: View {
    let artwork: MusicID?
    var artist = false
    var playlist = false
    @Environment(Library.self) private var library
    @State private var bitmap: BookImage?
    private struct Request: Equatable {
        let artwork: MusicID
        let reader: UUID
    }
    private var request: Request? {
        guard let artwork, let client = library.music.accounts.client(for: artwork.scope.id),
              client.scope == artwork.scope else { return nil }
        return Request(artwork: artwork, reader: client.readerID)
    }
    @State private var loaded: Request?

    var body: some View {
        Color.secondary.opacity(0.13)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let bitmap, let loaded, loaded == request {
                    #if os(macOS)
                        Image(nsImage: bitmap).resizable().scaledToFill()
                    #else
                        Image(uiImage: bitmap).resizable().scaledToFill()
                    #endif
                } else {
                    Image(systemName: artist ? "person.fill" : playlist ? "music.note.list" : "music.note")
                        .resizable().scaledToFit().foregroundStyle(.secondary)
                        .padding(8).scaleEffect(0.55)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: artist ? 1000 : 9))
            .accessibilityHidden(true)
            .task(id: request) { [request] in
                bitmap = nil
                guard let request, let client = library.music.accounts.client(for: request.artwork.scope.id),
                      client.readerID == request.reader,
                      let data = try? await client.artwork(request.artwork), !Task.isCancelled,
                      self.request == request else { return }
                bitmap = BookImage(data: data)
                loaded = request
            }
    }
}

private struct MusicRatingMark: View {
    let rating: MusicContentRating

    var body: some View {
        Image(systemName: rating == .explicit ? "e.square.fill" : "c.square.fill")
            .font(.callout)
            .foregroundStyle(.secondary)
            .accessibilityLabel(rating == .explicit ? Text("Explicit content") : Text("Clean version"))
    }
}

/// Keep the provider and artist context with the selected album. A second
/// library may use the same local ID for a different recording.
private struct MusicTarget: Hashable {
    let item: MusicCollection
    let artist: MusicCollection?

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.item.id == rhs.item.id && lhs.artist?.id == rhs.artist?.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(item.id)
        hasher.combine(artist?.id)
    }
}

private enum MusicRoute: Hashable {
    case library, section(MusicSection), detail(MusicTarget)
}

extension View {
    func musicDestinations() -> some View {
        navigationDestination(for: MusicRoute.self) { MusicDestination(route: $0) }
            .navigationDestination(for: SavedListRoute.self) { _ in SavedForLater() }
    }
}

private struct MusicDestination: View {
    let route: MusicRoute
    var body: some View {
        switch route {
        case .detail(let target):
            MusicDetail(item: target.item, artist: target.artist)
        case .section(let section):
            MusicIndex(section: section)
        case .library:
            ScrollView {
                MusicLanding(page: .library)
                    .padding(.horizontal, MusicLayout.inset).padding(.vertical, MusicLayout.gap)
            }.navigationTitle("Library").musicInset()
        }
    }
}

private struct MusicTile: View {
    let item: MusicCollection
    var artist: MusicCollection?
    var edge: CGFloat?
    @Environment(\.dynamicTypeSize) private var type
    @Environment(Library.self) private var library
    var body: some View {
        NavigationLink(value: MusicRoute.detail(.init(item: item, artist: artist))) {
            VStack(alignment: .leading, spacing: 8) {
                MusicCover(artwork: item.artwork, artist: item.id.kind == .artist, playlist: item.id.kind == .playlist)
                    .frame(width: edge, height: edge)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: item.name).font(.body.weight(.medium))
                    Group {
                        switch item {
                        case .artist: Text("Artist")
                        case .playlist: Text("Playlist")
                        case .album(let album):
                            if let name = album.artist { Text(verbatim: name) }
                            else { Text("Album") }
                        }
                    }.font(.callout).foregroundStyle(.secondary)
                }.lineLimit(type.isAccessibilitySize && !library.usesMusicTabs ? 4 : 2)
            }.contentShape(Rectangle())
        }
        #if os(tvOS)
            .buttonStyle(.card)
        #else
            .buttonStyle(.plain)
        #endif
    }
}

struct MusicShelf: View {
    let title: LocalizedStringKey
    let items: [MusicCollection]

    @Environment(\.dynamicTypeSize) private var type
    private var width: CGFloat {
        #if os(tvOS)
            MusicLayout.tile
        #else
            type.isAccessibilitySize ? 220 : MusicLayout.tile
        #endif
    }

    private var tiles: some View {
        ForEach(items) { item in
            MusicTile(item: item, edge: width)
                .frame(width: width).fixedSize(horizontal: false, vertical: true)
        }
    }

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: MusicLayout.headingGap) {
                Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                ScrollView(.horizontal) {
                    // A lazy stack takes the height of its first caption. Measure
                    // every caption in short previews so a wrapped name fits.
                    if items.count <= 30 {
                        HStack(alignment: .top, spacing: MusicLayout.gap / 2) { tiles }.scrollTargetLayout()
                    } else {
                        LazyHStack(alignment: .top, spacing: MusicLayout.gap / 2) { tiles }.scrollTargetLayout()
                    }
                }
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(.viewAligned)
                #if os(tvOS)
                    .scrollClipDisabled()
                #endif
            }
            #if os(tvOS)
                .focusSection()
            #endif
        }
    }
}

struct MusicRecovery: View {
    let issue: MusicLibraryError
    let scope: LibraryScope?
    var player = false
    let retry: () -> Void
    @Environment(Library.self) private var library
    @State private var renewing: MusicConnection?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(issue.explanation)
                .foregroundStyle(player ? Color.white : Color.secondary)
                .fontWeight(player ? .medium : nil)
            if issue == .reauthenticate,
               let source = library.music.accounts.connections.first(where: { $0.scope == scope }) {
                Button { renewing = source } label: {
                    // Now Playing tints its prominent buttons white, even at increased contrast.
                    if player { Text("Sign In Again").foregroundStyle(.black) }
                    else { Text("Sign In Again") }
                }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("music.renew")
                    #if os(tvOS)
                    .fullScreenCover(item: $renewing) { form($0) }
                    #else
                    .sheet(item: $renewing) { form($0) }
                    #endif
            } else if issue == .reauthenticate || issue == .forbidden {
                MusicSourceButton()
            } else {
                Button("Retry", action: retry)
            }
        }
    }

    private func form(_ account: MusicConnection) -> some View {
        MusicRenewal(account: account) {
            renewing = nil
            if !player && !account.usesAPIKey { retry() }
        }
    }
}

struct MusicLanding: View {
    enum Page { case home, listen, library, discover }
    let page: Page
    var scopeSelection: Binding<Bool>? = nil
    var showingResults = false
    #if os(iOS)
        @Environment(PhoneSearch.self) private var phoneSearch: PhoneSearch?
    #endif
    private var showCollections: Bool { page == .discover || (page == .listen && library.usesMusicTabs) }
    @Environment(Library.self) private var library
    @State private var albums: [MusicAlbum] = []
    @State private var playlists: [MusicPlaylist] = []
    @State private var artists: [MusicArtist] = []
    @State private var issue: MusicLibraryError?
    @State private var loading = false
    @State private var retry = UUID()
    @State private var previousRequest: UUID?
    @State private var reader: UUID?
    private var music: MusicPlayback { library.music }
    private var accounts: MusicAccounts { music.accounts }

    #if KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS)))
        @State private var localCatalogue = false
        private var selection: Binding<Bool> { scopeSelection ?? $localCatalogue }
        private var canExplore: Bool {
            guard !services.isEmpty else { return false }
            #if os(iOS)
                if page == .home || page == .listen { return phoneSearch != nil }
            #endif
            return page == .discover
        }
        private func explore() {
            #if os(iOS)
                if page != .discover { phoneSearch?.showCatalogue(); return }
            #endif
            catalogue = true
        }
        private var catalogue: Bool {
            get { selection.wrappedValue }
            nonmutating set { selection.wrappedValue = newValue }
        }
        private var services: [MusicConnection] {
            accounts.connections.filter { $0.service == .droppedNeedle && $0.username != nil }
        }
    #endif

    @ViewBuilder private var shelves: some View {
        if page == .library {
            VStack(alignment: .leading, spacing: 12) {
                #if !os(tvOS) && !KATER_IOS15 && (KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS))))
                if let scope = accounts.selected?.scope,
                   accounts.downloads.collections.contains(where: { $0.id.scope == scope }) {
                    NavigationLink {
                        DownloadedMusic(scope: scope)
                    } label: {
                        HStack {
                            Label("Downloaded", systemImage: "arrow.down.circle")
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                        }.frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("music.downloaded")
                    Divider()
                }
                #endif
                ForEach(MusicSection.allCases, id: \.self) { section in
                    NavigationLink(value: MusicRoute.section(section)) {
                        HStack {
                            Label(LocalizedStringKey(section.rawValue), systemImage: section.icon)
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                        }.frame(minHeight: 44).contentShape(Rectangle())
                    }
                    #if !os(tvOS)
                        .buttonStyle(.plain)
                    #endif
                    Divider()
                }
            }
        } else {
            if page != .discover {
                MusicShelf(title: "Recently Played in Music", items: music.recent.filter { $0.id.scope == accounts.selected?.scope })
                if library.hasListening && !(library.usesMusicTabs && page == .listen) {
                    HomeListening(audio: library.listening)
                }
            }
            SavedForLaterLink()
        }
        if let issue, reader == accounts.client?.readerID {
            MusicRecovery(issue: issue, scope: accounts.selected?.scope) { retry = UUID() }
        }
        if loading || reader != accounts.client?.readerID {
            ProgressView("Checking library…")
        } else if issue != nil && albums.isEmpty {
            EmptyView()
        } else if albums.isEmpty && library.usesMusicTabs && scopeSelection != nil && (!library.accounts.isEmpty || library.hasListening) {
            EmptyView()
        } else if albums.isEmpty {
            VStack(alignment: .leading, spacing: MusicLayout.headingGap) {
                Text("No albums yet").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                if library.usesMusicTabs {
                    Text("Albums in your library will appear here.").foregroundStyle(.secondary)
                } else {
                    Text("Check the library and your access on the server.").foregroundStyle(.secondary)
                }
                #if KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS)))
                    if canExplore {
                        Button("Explore Catalogue", action: explore)
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("catalogue.explore")
                    }
                #endif
                Button("Refresh") { retry = UUID() }
            }
        } else if page == .library {
            Text("Recently Added").font(.title2.bold())
            AlbumGrid(albums: albums)
        } else {
            MusicShelf(title: "Recently Added", items: albums.map(MusicCollection.album))
            if showCollections {
                MusicShelf(title: "Playlists", items: playlists.map(MusicCollection.playlist))
                MusicShelf(title: "Artists", items: artists.map(MusicCollection.artist))
            }
        }
    }

    @ViewBuilder private var tools: some View {
        if accounts.connections.count > 1 {
            Menu {
                ForEach(accounts.connections) { source in
                    Button {
                        accounts.select(source.id)
                        music.checkpoint()
                    } label: {
                        if source.id == accounts.selectedID { Label(source.name, systemImage: "checkmark") }
                        else { Text(verbatim: source.name) }
                    }
                }
            } label: {
                Label(accounts.selected?.name ?? "", systemImage: "music.note.list")
            }
        }
        if page == .listen || (page == .home && !library.usesMusicTabs) {
            NavigationLink(value: MusicRoute.library) { Label("Library", systemImage: "books.vertical") }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: MusicLayout.gap) {
            #if os(tvOS)
                HStack { tools; Spacer(); MusicSourceButton() }
            #endif
            #if KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS)))
                if page == .discover, let source = accounts.selected, !services.isEmpty {
                    Picker("Search scope", selection: selection) {
                        Text("Library").tag(false)
                        Text("Catalogue").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("catalogue.scope")
                    .onChange(of: source.id) { catalogue = false }
                    .onChange(of: catalogue, initial: true) {
                        if !catalogue { accounts.endCatalogue() }
                        else if services.contains(source) { accounts.openCatalogue(source) }
                    }
                    if catalogue {
                        if let discovery = accounts.discovery {
                            MusicCataloguePanel(model: discovery, systemSearch: library.usesMusicTabs) { catalogue = false }
                                .id(discovery.source.id)
                        } else {
                            Text("Choose a DroppedNeedle catalogue").font(.title2.bold())
                            Text("Keep this library for playback. The catalogue has its own sign-in.")
                                .foregroundStyle(.secondary)
                            ForEach(services) { service in
                                Button { accounts.openCatalogue(service) } label: {
                                    Label(service.name, systemImage: "music.note.list")
                                }
                            }
                            Button("Cancel") { catalogue = false }
                        }
                    } else if !showingResults { shelves }
                } else if !showingResults { shelves }
            #else
                if !showingResults { shelves }
            #endif
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        #if !os(tvOS)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) { tools }
        }
        #endif
        #if KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS)))
        .onChange(of: services.isEmpty) {
            if page == .discover && services.isEmpty { catalogue = false }
        }
        .onChange(of: accounts.selected.flatMap { accounts.listRevisions[$0.scope] }) {
            if showCollections { retry = UUID() }
        }
        #endif
        .task(id: [accounts.client?.readerID, retry]) {
            issue = nil
            albums = []
            artists = []
            playlists = []
            loading = false
            reader = accounts.client?.readerID
            guard let client = accounts.client else { return }
            let force = previousRequest != nil && previousRequest != retry
            previousRequest = retry
            loading = true
            defer { if !Task.isCancelled { loading = false } }
            if let saved = await client.savedPreview(collections: showCollections),
               !Task.isCancelled, client.readerID == accounts.client?.readerID, !saved.albums.isEmpty {
                albums = saved.albums
                artists = saved.artists
                playlists = saved.playlists
                loading = false
            }
            do {
                let items = try await client.previewAlbums(force: force)
                guard !Task.isCancelled, client.readerID == accounts.client?.readerID else { return }
                albums = items
                loading = false
                #if !os(tvOS) && !KATER_IOS15 && (KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS))))
                if page == .library, let source = accounts.selected {
                    await accounts.downloads.checkAccess(source, client: client, music: music)
                }
                #endif
                if showCollections {
                    // Both shelves are optional. Never fetch the complete artist index for discovery.
                    async let picks = try? client.previewArtists(force: force)
                    async let lists = try? client.previewPlaylists(force: force)
                    let (people, collections) = await (picks, lists)
                    guard !Task.isCancelled, client.readerID == accounts.client?.readerID else { return }
                    if let people { artists = people }
                    if let collections { playlists = collections }
                }
            } catch {
                guard !Task.isCancelled, client.readerID == accounts.client?.readerID else { return }
                issue = error as? MusicLibraryError ?? .offline
                if issue?.invalidatesPreview == true {
                    albums = []
                    artists = []
                    playlists = []
                }
            }
        }
    }
}

private struct AlbumGrid: View {
    let albums: [MusicAlbum]
    var artist: MusicCollection?
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: MusicLayout.tile), spacing: MusicLayout.gap / 2)],
                  alignment: .leading, spacing: MusicLayout.gap) {
            ForEach(albums) { MusicTile(item: .album($0), artist: artist) }
        }
    }
}

private enum MusicSection: String, CaseIterable {
    case artists = "Artists", albums = "Albums", songs = "Songs", playlists = "Playlists"
    #if KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS)))
    case favourites = "Favourite Songs"
    #endif
    var icon: String {
        switch self {
        #if KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS)))
        case .favourites: "star"
        #endif
        case .artists: "music.mic"
        case .albums: "square.stack"
        case .songs: "music.note"
        case .playlists: "music.note.list"
        }
    }
}

private struct MusicIndex: View {
    let section: MusicSection
    @Environment(Library.self) private var library
    @State private var collections: [MusicCollection] = []
    @State private var tracks: [MediaCore.MusicTrack] = []
    @State private var more = false
    @State private var loading = true
    @State private var issue: MusicLibraryError?
    @State private var request = UUID()
    @State private var completed: UUID?
    @State private var scope: LibraryScope?
    private var source: LibraryScope? { library.music.accounts.selected?.scope }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if section == .albums {
                    AlbumGrid(albums: collections.compactMap { if case .album(let value) = $0 { value } else { nil } })
                } else {
                    ForEach(collections) { item in
                        NavigationLink(value: MusicRoute.detail(.init(item: item, artist: nil))) {
                            HStack(spacing: 16) {
                                MusicCover(artwork: item.artwork, artist: section == .artists, playlist: section == .playlists)
                                    .frame(width: 60)
                                Text(verbatim: item.name)
                                Spacer()
                            }.contentShape(Rectangle())
                        }
                        #if !os(tvOS)
                            .buttonStyle(.plain)
                        #endif
                    }
                }
                if !tracks.isEmpty { MusicTracks(tracks: tracks, collection: nil) }
                if let issue {
                    MusicRecovery(issue: issue, scope: source) { request = UUID() }
                } else if loading { ProgressView() }
                else if more { Button("Show More") { request = UUID() } }
                else if tracks.isEmpty && collections.isEmpty {
                    ContentUnavailableView("No results", systemImage: section.icon)
                }
            }.padding()
        }
        .musicInset()
        .navigationTitle(LocalizedStringKey(section.rawValue))
        #if KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS)))
        .onChange(of: source.flatMap { library.music.accounts.listRevisions[$0] }) {
            if section == .playlists { request = UUID() }
        }
        .onChange(of: source.flatMap { library.music.accounts.favourites[$0] }) {
            if section == .favourites { request = UUID() }
        }
        #endif
        .task(id: [source?.id, request]) {
            if source != scope { tracks = []; collections = []; scope = source; completed = nil }
            guard request != completed else { return }
            guard let client = library.music.accounts.client else { return }
            issue = nil
            loading = true
            more = false
            defer { if !Task.isCancelled { loading = false } }
            do {
                let limit = 60
                switch section {
                #if KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS)))
                case .favourites:
                    let result = try await client.favouriteSongs()
                    try Task.checkCancellation()
                    tracks = result
                    library.music.accounts.recordFavourites(result, for: client.scope)
                #endif
                case .artists:
                    let result = try await client.artists()
                    try Task.checkCancellation()
                    collections = result.map(MusicCollection.artist)
                case .playlists:
                    let result = try await client.playlists()
                    try Task.checkCancellation()
                    collections = result.map(MusicCollection.playlist)
                case .albums:
                    let result = try await client.albums(offset: collections.count, limit: limit)
                    try Task.checkCancellation()
                    var seen = Set(collections.map(\.id))
                    let fresh = result.filter { seen.insert($0.id).inserted }
                    collections += fresh.map(MusicCollection.album)
                    more = result.count == limit && !fresh.isEmpty
                case .songs:
                    let result = try await client.search("", offset: tracks.count, limit: limit)
                    try Task.checkCancellation()
                    var seen = Set(tracks.map(\.id))
                    let fresh = result.tracks.filter { seen.insert($0.id).inserted }
                    tracks += fresh
                    more = result.tracks.count == limit && !fresh.isEmpty
                }
                completed = request
            } catch {
                if !Task.isCancelled { issue = error as? MusicLibraryError ?? .offline }
            }
        }
    }
}

struct MusicDetail: View {
    @Environment(\.dismiss) private var dismiss
    let item: MusicCollection
    var artist: MusicCollection?
    @Environment(Library.self) private var library
    @State private var removing = false
    @State private var artistsAlbums: [MusicAlbum] = []
    @State private var tracks: [MediaCore.MusicTrack] = []
    @State private var incomplete = false
    @State private var albumRating: MusicContentRating?
    @State private var loading = true
    @State private var issue: MusicLibraryError?
    @State private var retry = UUID()
    private var music: MusicPlayback { library.music }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                MusicCover(artwork: item.artwork, artist: item.id.kind == .artist, playlist: item.id.kind == .playlist)
                    .frame(maxWidth: MusicLayout.tile * 1.35).shadow(color: .black.opacity(0.14), radius: 12, y: 6)
                VStack(spacing: 5) {
                    HStack(spacing: 6) {
                        Text(verbatim: item.name).font(.title2.bold()).multilineTextAlignment(.center)
                        if case .album(let album) = item, let rating = albumRating ?? album.rating {
                            MusicRatingMark(rating: rating)
                        }
                    }
                    if case .album(let album) = item {
                        Text(verbatim: [album.artist, album.year.map(String.init)].compactMap { $0 }.joined(separator: " · "))
                            .foregroundStyle(.secondary)
                    }
                }
                let saved = music.isSaved(item)
                Button {
                    if saved { removing = true } else { music.toggleSaved(item) }
                } label: {
                    if saved { Label("Remove from Saved", systemImage: "bookmark.fill") }
                    else { Label("Save for Later", systemImage: "bookmark") }
                }
                .accessibilityIdentifier(item.id.kind == .album ? "music.saveAlbum" : "music.saveCollection")
                .confirmationDialog("Remove from Saved", isPresented: $removing, titleVisibility: .visible) {
                    Button("Remove", role: .destructive) { if music.isSaved(item) { music.toggleSaved(item) } }
                    Button("Cancel", role: .cancel) {}
                }
                if let issue {
                    MusicRecovery(issue: issue, scope: item.id.scope) { retry = UUID() }
                } else if loading {
                    ProgressView()
                } else if item.id.kind == .artist {
                    if artistsAlbums.isEmpty { ContentUnavailableView("No albums yet", systemImage: "square.stack") }
                    AlbumGrid(albums: artistsAlbums, artist: item)
                } else if tracks.isEmpty {
                    ContentUnavailableView("No songs available", systemImage: "music.note")
                } else {
                    if incomplete {
                        Text("Only the available songs are shown.").foregroundStyle(.secondary)
                    }
                    MusicTracks(tracks: tracks, collection: item, artist: artist, complete: !incomplete)
                }
            }.padding(.horizontal, MusicLayout.inset).padding(.vertical, MusicLayout.gap)
        }
        .musicInset()
        .onChange(of: music.accounts.connections) {
            if music.accounts.client(for: item.id.scope.id) == nil { dismiss() }
        }
        #if KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS)))
        .onChange(of: music.accounts.listRevisions[item.id.scope]) {
            if item.id.kind == .playlist { retry = UUID() }
        }
        #endif
        .task(id: retry) {
            guard let client = music.accounts.client(for: item.id.scope.id) else { issue = .missing; return }
            loading = tracks.isEmpty
            issue = nil
            defer { if !Task.isCancelled { loading = false } }
            do {
                switch item {
                case .artist:
                    let albums = try await client.albums(by: item.id)
                    try Task.checkCancellation()
                    artistsAlbums = albums
                case .album:
                    let contents = try await client.albumContents(item.id)
                    try Task.checkCancellation()
                    tracks = contents.tracks
                    incomplete = contents.incomplete
                    albumRating = contents.rating
                case .playlist:
                    #if KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS)))
                        guard let editor = music.accounts.writer(for: item.id.scope) else { throw MusicLibraryError.missing }
                        let snapshot = try await editor.list(item.id)
                        try Task.checkCancellation()
                        incomplete = (snapshot.count ?? 0) > snapshot.tracks.count
                        tracks = snapshot.tracks
                    #else
                        let entries = try await client.entries(in: item.id)
                        try Task.checkCancellation()
                        tracks = entries.map(\.track)
                        if case .playlist(let playlist) = item {
                            incomplete = (playlist.reportedCount ?? 0) > tracks.count
                        }
                    #endif
                }
            } catch {
                if !Task.isCancelled { issue = error as? MusicLibraryError ?? .offline }
            }
        }
    }
}

func musicTime(_ seconds: Double) -> String {
    let value = Int(min(86_400_000, max(0, seconds.isFinite ? seconds : 0)))
    return String(format: "%d:%02d", value / 60, value % 60)
}

struct MusicTracks: View {
    let tracks: [MediaCore.MusicTrack]
    let collection: MusicCollection?
    var artist: MusicCollection?
    var shelfInset: CGFloat? = nil
    var complete = false
    var copies: [MusicMatches.Row] = []
    var selectCopy: ((MusicMatches.Row.ID, MusicID) -> Void)? = nil
    @Environment(Library.self) private var library
    @State private var replace: Int?
    #if KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS)))
    @Environment(\.scenePhase) private var scene
    @State private var warm: ListeningStream?
    @State private var attempt: UUID?
    private struct Opportunity: Hashable {
        let collection: MusicID
        let first: MusicID
        let reader: UUID
    }

    private var opportunity: Opportunity? {
        guard scene == .active, !music.playing, !music.loading, !library.selectingProfile,
              let collection, [.album, .playlist].contains(collection.id.kind),
              let first = tracks.first, first.id.scope == collection.id.scope, music.current?.id != first.id,
              let client = music.accounts.client(for: first.id.scope.id) else { return nil }
        return Opportunity(collection: collection.id, first: first.id, reader: client.readerID)
    }

    private func prepareFirst(_ target: Opportunity?) async {
        let token = UUID()
        attempt = token
        warm = nil
        guard let target, let first = tracks.first, let client = music.accounts.client(for: target.first.scope.id),
              target.reader == client.readerID else { return }
        defer { if attempt == token { warm = nil } }
        do {
            // Do nothing while a viewer is moving between collections.
            try await Task.sleep(for: .milliseconds(350))
            guard target == opportunity, attempt == token else { return }
            let expiry = ContinuousClock.now + .seconds(8)
            let stream = try await withThrowingTaskGroup(of: ListeningStream?.self) { group in
                group.addTask { try await client.prepareFirst(first) }
                group.addTask { try await Task.sleep(for: .seconds(2)); return nil }
                defer { group.cancelAll() }
                return try await group.next() ?? nil
            }
            try Task.checkCancellation()
            guard target == opportunity, attempt == token, stream != nil else { return }
            warm = stream
            try await Task.sleep(until: expiry, clock: .continuous)
        } catch { /* Optional preparation must never prevent ordinary playback. */ }
    }

    @State private var tool: MusicToolSelection?
    @FocusState private var menuFocus: Int?
    @AccessibilityFocusState private var spokenMenu: Int?
    @State private var restore: Int?
    #endif
    #if os(tvOS)
        @FocusState private var playFocused: Bool
    #endif
    private var music: MusicPlayback { library.music }

    private func begin(_ index: Int, confirmed: Bool = false) {
        if !confirmed && music.queue.upcoming.contains(where: \.added) {
            replace = index
            return
        }
        if shelfInset != nil || selectCopy != nil, tracks.indices.contains(index) {
            // Search can show multiple accounts. Build a queue only from
            // the selected account and retain the tapped occurrence.
            let scope = tracks[index].id.scope
            let offset = tracks.prefix(index).filter { $0.id.scope == scope }.count
            music.start(tracks.filter { $0.id.scope == scope }, at: offset, collection: nil)
            return
        }
        var prepared: ListeningStream?
        #if KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS)))
        if index == 0, let first = tracks.first, let reader = opportunity?.reader,
           warm?.canReuse == true, warm?.matches(first, readerID: reader) == true { prepared = warm }
        attempt = nil
        warm = nil
        #endif
        music.start(tracks, at: max(0, index), collection: collection, artist: artist,
                    shuffle: index == -1, prepared: prepared)
    }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 10) {
            if tracks.isEmpty {
                ContentUnavailableView("No songs available", systemImage: "music.note")
            } else if collection != nil {
                HStack(spacing: 16) {
                    Button { begin(0) } label: { Label("Play", systemImage: "play.fill").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent).accessibilityIdentifier("music.play")
                        #if os(tvOS)
                            .focused($playFocused)
                            .defaultFocus($playFocused, true)
                            .onAppear { playFocused = true }
                        #endif
                    Button { begin(-1) } label: { Label("Shuffle", systemImage: "shuffle").frame(maxWidth: .infinity) }
                        .buttonStyle(.bordered)
                }.controlSize(.large).padding(.bottom)
                #if !os(tvOS) && !KATER_IOS15 && (KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS))))
                if complete, let collection,
                   let selection = MusicDownload.Selection(id: collection.id, name: collection.name, tracks: tracks) {
                    MusicDownloadControl(selection: selection).frame(maxWidth: .infinity)
                }
                #endif
            }
            if let shelfInset {
                CatalogueRail(inset: shelfInset, spacing: 20, fitCaptions: tracks.count <= 30) {
                    ForEach(Array(stride(from: 0, to: tracks.count, by: 3)), id: \.self) { start in
                        VStack(alignment: .leading, spacing: 8) {
                            rows(start..<min(start + 3, tracks.count))
                        }
                        .shelfTile(preferred: 330, spacing: 20)
                    }
                }
            } else {
                rows(tracks.indices)
            }
        }
        #if KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS)))
        .task(id: opportunity) { [opportunity] in await prepareFirst(opportunity) }
        .songOptions($tool, accounts: music.accounts)
        .onChange(of: collection.flatMap { music.accounts.listRevisions[$0.id.scope] }) {
            guard let list = collection?.id, let row = music.accounts.editedRows[list.scope], row.list == list else { return }
            restore = row.index
        }
        .task(id: tool == nil ? restore : nil) {
            guard tool == nil, let index = restore else { return }
            // Give the native sheet transition time to restore its presenter first.
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled, tracks.indices.contains(index) else { return }
            restore = nil
            menuFocus = index
            spokenMenu = index
        }
        #endif
        .confirmationDialog("Replace Playing Next?", isPresented: Binding(
            get: { replace != nil }, set: { if !$0 { replace = nil } }
        ), titleVisibility: .visible, presenting: replace) { index in
            Button("Replace Queue", role: .destructive) { begin(index, confirmed: true) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Starting this collection removes the songs you added to Playing Next.")
        }
    }

    private func sourceName(_ track: MediaCore.MusicTrack) -> String? {
        music.accounts.connections.first { $0.scope == track.id.scope }?.name
    }

    private func subtitle(_ track: MediaCore.MusicTrack) -> String {
        [track.artist, selectCopy == nil ? nil : sourceName(track)].compactMap { $0 }.joined(separator: " · ")
    }

    @ViewBuilder private func rows(_ indices: Range<Int>) -> some View {
        ForEach(indices, id: \.self) { index in
            let track = tracks[index]
            if collection?.id.kind == .album, let disc = track.disc, disc > 0,
               (index == 0 || tracks[index - 1].disc != disc),
               (disc > 1 || tracks.contains { ($0.disc ?? 1) > 1 }) {
                Text("Disc \(disc)").font(.headline).padding(.top).accessibilityAddTraits(.isHeader)
            }
            HStack(spacing: 14) {
                Button { begin(index) } label: {
                    HStack(spacing: 12) {
                        if collection?.id.kind == .album {
                            Text(verbatim: String(track.number ?? (index + 1))).foregroundStyle(.secondary).monospacedDigit()
                        } else {
                            MusicCover(artwork: track.artwork).frame(width: 50)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: track.title).lineLimit(shelfInset == nil ? 2 : 1)
                            let detail = subtitle(track)
                            if !detail.isEmpty {
                                Text(verbatim: detail).font(.caption).foregroundStyle(.secondary)
                                    .lineLimit(selectCopy == nil ? 1 : 2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Spacer()
                        if let rating = track.rating { MusicRatingMark(rating: rating) }
                        #if KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS)))
                        if music.accounts.favourites[track.id.scope]?.contains(track.id) == true {
                            Image(systemName: "star.fill").foregroundStyle(.secondary).accessibilityLabel("Favourite")
                        }
                        #endif
                        if shelfInset == nil, let seconds = track.seconds {
                            Text(verbatim: musicTime(Double(seconds))).font(.callout).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }.frame(minHeight: 44).contentShape(Rectangle())
                }
                #if !os(tvOS)
                    .buttonStyle(.plain)
                #endif
                .contextMenu { actions(track, index: index) }
                Menu { actions(track, index: index) } label: {
                    Label("More", systemImage: "ellipsis").labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityIdentifier("music.more.\(index)")
                #if KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS)))
                .focused($menuFocus, equals: index)
                .accessibilityFocused($spokenMenu, equals: index)
                #endif
            }
            if shelfInset == nil || index < indices.upperBound - 1 { Divider() }
        }
    }

    @ViewBuilder private func actions(_ track: MediaCore.MusicTrack, index: Int) -> some View {
        if copies.indices.contains(index), !copies[index].alternatives.isEmpty, let selectCopy {
            let row = copies[index]
            Picker("Source", selection: Binding(get: { track.id }, set: { selectCopy(row.id, $0) })) {
                ForEach([row.selected] + row.alternatives) { copy in
                    if let name = sourceName(copy) { Text(verbatim: name).tag(copy.id) }
                }
            }
            .pickerStyle(.inline)
        }
        #if KATER_TEST || (DEBUG && (targetEnvironment(simulator) || os(macOS)))
        Button("Song Options", systemImage: "music.note.list") {
            if let playlist = collection?.id, playlist.kind == .playlist {
                tool = .init(track: track, occurrence: .init(playlist: playlist, index: index), displayed: tracks.map(\.id))
            } else {
                tool = .init(track: track)
            }
        }.accessibilityIdentifier("music.options")
        #endif
        if music.queue.scope == track.id.scope {
            Button("Play Next", systemImage: "text.insert") { music.edit { $0.insert(track, next: true) } }
            Button("Add to Queue", systemImage: "text.append") { music.edit { $0.insert(track, next: false) } }
        }
        if music.saved.contains(where: { $0.id == track.id }) {
            Button("Remove from Saved", systemImage: "bookmark.slash") { music.toggleSaved(track) }
        } else {
            Button("Save for Later", systemImage: "bookmark") { music.toggleSaved(track) }
        }
    }
}

struct MusicSearchResults: View {
    let source: MusicConnection
    let query: String
    @Environment(Library.self) private var library
    @State private var response: MusicResults?
    @State private var issue: MusicLibraryError?
    @State private var retry = UUID()
    @State private var limit = 12

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text(verbatim: source.name).font(.headline).accessibilityAddTraits(.isHeader)
            if let issue {
                MusicRecovery(issue: issue, scope: source.scope) { retry = UUID() }
            } else if let result = response {
                if result.artists.isEmpty && result.albums.isEmpty && result.tracks.isEmpty {
                    Text("No results").foregroundStyle(.secondary)
                }
                MusicShelf(title: "Artists", items: result.artists.map(MusicCollection.artist))
                MusicShelf(title: "Albums", items: result.albums.map(MusicCollection.album))
                if !result.tracks.isEmpty {
                    Text("Songs").font(.title2.bold())
                    MusicTracks(tracks: result.tracks, collection: nil)
                }
                if limit < 500 && max(result.tracks.count, result.albums.count, result.artists.count) >= limit {
                    Button("Show More") { limit = min(500, limit + 30); retry = UUID() }
                }
            } else { ProgressView("Searching…") }
        }
        .task(id: retry) {
            guard let client = library.music.accounts.client(for: source.id) else { return }
            issue = nil
            do {
                try await Task.sleep(for: .milliseconds(190))
                let page = try await client.browseSearch(query, limit: limit)
                try Task.checkCancellation()
                response = page
            } catch {
                if !Task.isCancelled { issue = error as? MusicLibraryError ?? .offline }
            }
        }
    }
}

/// This view is keyed by the local query and its readers. Arrival order
/// cannot change shelf order, or carry a result into a different profile.
struct MusicResultShelves: View {
    struct Query: Hashable {
        let term: String
        let readers: [UUID]
    }

    let term: String
    let sources: [MusicConnection]
    let hasOtherResults: Bool
    let inset: CGFloat?
    let filtered: Bool
    let reset: () -> Void
    @Environment(Library.self) private var library
    @State private var pages = [UUID: MusicResults]()
    @State private var matches: MusicMatches?
    @State private var choices: [MusicMatches.Row.ID: MusicID] = [:]
    @State private var issues = [UUID: MusicLibraryError]()
    @State private var loading = true
    @State private var limit = 12
    @State private var revision = UUID()

    var body: some View {
        let hits = sources.compactMap { pages[$0.id] }
        let artists = hits.flatMap(\.artists)
        let albums = hits.flatMap(\.albums)
        let rows = matches?.rows(preferred: library.music.accounts.selected?.scope, choices: choices) ?? []
        let tracks = rows.map(\.selected)
        Group {
            MusicShelf(title: "Artists", items: artists.map(MusicCollection.artist))
            MusicShelf(title: "Albums", items: albums.map(MusicCollection.album))
            if !tracks.isEmpty {
                VStack(alignment: .leading, spacing: MusicLayout.headingGap) {
                    Text("Songs").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    MusicTracks(tracks: tracks, collection: nil, shelfInset: inset, copies: rows,
                                selectCopy: sources.count > 1 ? { choices[$0] = $1 } : nil)
                }
            }
            if loading && !sources.isEmpty {
                ProgressView().accessibilityLabel("Searching…")
                    .task(id: revision) { await search() }
            } else if issues.isEmpty && !hasOtherResults && artists.isEmpty && albums.isEmpty && tracks.isEmpty {
                ContentUnavailableView {
                    Label("No results for “\(term)”", systemImage: "magnifyingglass")
                } actions: {
                    if filtered { Button("Reset Filters", action: reset) }
                }
            }
            ForEach(sources) { source in
                if let issue = issues[source.id] {
                    VStack(alignment: .leading, spacing: MusicLayout.headingGap) {
                        if sources.count > 1 { Text(verbatim: source.name).font(.headline) }
                        MusicRecovery(issue: issue, scope: source.scope) {
                            loading = true
                            revision = UUID()
                        }
                    }
                }
            }
            if !loading && limit < 500 && hits.contains(where: {
                max($0.tracks.count, $0.albums.count, $0.artists.count) >= limit
            }) {
                Button("Show More") {
                    limit = min(500, limit + 30)
                    loading = true
                    revision = UUID()
                }
            }
        }
    }

    private func search() async {
        guard loading else { return }
        do { try await Task.sleep(for: .milliseconds(190)) } catch { return }
        typealias Page = (UUID, Result<MusicResults, MusicLibraryError>)
        let request = revision
        let profile = library.profile.scopeID
        var incoming = [UUID: MusicResults]()
        var failures = [UUID: MusicLibraryError]()
        await withTaskGroup(of: Page.self) { group in
            for source in sources {
                let client = library.music.accounts.client(for: source.id)
                group.addTask { [term, limit] in
                    guard let client else { return (source.id, .failure(.reauthenticate)) }
                    do { return (source.id, .success(try await client.browseSearch(term, limit: limit))) }
                    catch { return (source.id, .failure(error as? MusicLibraryError ?? .offline)) }
                }
            }
            for await (id, result) in group {
                guard !Task.isCancelled, request == revision else { return }
                switch result {
                case .success(let page): incoming[id] = page
                case .failure(let issue): failures[id] = issue
                }
            }
        }
        guard !Task.isCancelled, request == revision else { return }
        let readers = sources.compactMap { source -> (OpenSubsonic, MusicResults)? in
            guard let page = incoming[source.id], let client = library.music.accounts.client(for: source.id),
                  client.scope == source.scope, client.scope.profileID == profile else { return nil }
            return (client, page)
        }
        guard let resolution = try? await MusicMatches.resolve(readers, profile: profile),
              !Task.isCancelled, request == revision, library.profile.scopeID == profile else { return }
        var visible = [UUID: MusicResults]()
        for (client, page) in readers {
            if let issue = resolution.issues[client.scope] {
                failures[client.scope.id] = issue
            } else {
                visible[client.scope.id] = page
            }
        }
        pages = visible
        issues = failures
        matches = resolution.matches
        loading = false
    }
}
