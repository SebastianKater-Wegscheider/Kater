// SPDX-License-Identifier: MPL-2.0
#if !KATER_IOS15
import MediaCore
import SwiftUI

/// The active profile already owns browse preferences. This key is outside
/// both the configuration export and the cloud preference allowlist.
@MainActor private struct SavedReferences: DynamicProperty {
    @Environment(Library.self) var library
    @AppStorage("browse.savedForLater") private var data = Data()

    var items: [LibraryBookmark] {
        LibraryBookmark.read(data, profile: library.profile.id)
    }

    var empty: Bool {
        let music = library.music
        return items.isEmpty && music.saved.isEmpty && music.savedAlbums.isEmpty && music.savedGroups.isEmpty
    }

    func set(_ item: LibraryBookmark, saved: Bool) {
        guard !library.switching, !library.selectingProfile, item.profile == library.profile.id else { return }
        do { data = try item.updating(data, saved: saved) }
        catch { library.actionError = PlaybackIssue.invalidData.localizedDescription }
    }
}

struct SaveForLaterButton: View {
    private enum Item {
        case video(Film), book(Audiobook), live(Channel, Programme?)
    }
    private let item: Item
    private var saves = SavedReferences()

    init(film: Film) { item = .video(film) }
    init(book: Audiobook) { item = .book(book) }
    init(channel: Channel, show: Programme? = nil) { item = .live(channel, show) }

    private var reference: LibraryBookmark? {
        let library = saves.library
        let profile = library.profile.id
        switch item {
        case .video(let film):
            guard library.account(for: film) != nil else { return nil }
            return .video(film, profile: profile)
        case .book(let book):
            guard let source = library.listening.connection?.connection, library.hasListening,
                  library.listening.catalogueIssue != .rejected, library.listening.listed(book) else { return nil }
            return .book(book, library: source, profile: profile)
        case .live(let channel, let show):
            guard library.account(for: channel) != nil else { return nil }
            return .station(channel, show: show, profile: profile)
        }
    }

    var body: some View {
        if let reference {
            let saved = saves.items.contains(reference)
            Button { saves.set(reference, saved: !saved) } label: {
                Label(saved ? "Remove from Saved" : "Save for Later", systemImage: saved ? "bookmark.fill" : "bookmark")
            }
            .accessibilityHint("Only on this device for this profile.")
            .accessibilityIdentifier("saved.toggle")
        }
    }
}

struct SavedForLaterLink: View {
    private var saves = SavedReferences()

    var body: some View {
        if !saves.empty {
            NavigationLink(value: SavedListRoute()) {
                Label("Saved for Later", systemImage: "bookmark")
            }
            .accessibilityIdentifier("saved.open")
        }
    }
}

struct SavedListRoute: Hashable {}

extension View {
    @ViewBuilder func librarySaves(_ active: Bool) -> some View {
        #if os(tvOS)
            safeAreaInset(edge: .top) {
                if active { SavedForLaterLink() }
            }
        #else
            toolbar {
                if active { SavedForLaterLink() }
            }
        #endif
    }
}

struct SavedForLater: View {
    private var saves = SavedReferences()
    private var music: MusicPlayback { saves.library.music }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: MusicLayout.gap) {
                Text("Only on this device for this profile.").foregroundStyle(.secondary)
                if saves.empty { ContentUnavailableView("No results", systemImage: "bookmark") }
                if !saves.items.isEmpty { SavedLibraryRows() }
                ForEach(music.accounts.connections) { source in
                    let albums = music.savedAlbums.filter { $0.id.scope == source.scope }
                    let songs = music.saved.filter { $0.id.scope == source.scope }
                    let groups = music.savedGroups.filter { $0.id.scope == source.scope }
                    if !albums.isEmpty || !songs.isEmpty || !groups.isEmpty {
                        if music.accounts.connections.count > 1 {
                            Text(verbatim: source.name).font(.headline).accessibilityAddTraits(.isHeader)
                        }
                        MusicShelf(title: "Albums", items: albums.map(MusicCollection.album))
                        MusicShelf(title: "Artists", items: groups.filter { $0.id.kind == .artist })
                        MusicShelf(title: "Playlists", items: groups.filter { $0.id.kind == .playlist })
                        if !songs.isEmpty {
                            Text("Songs").font(.title2.bold())
                            MusicTracks(tracks: songs, collection: nil)
                        }
                    }
                }
            }.padding()
        }.navigationTitle("Saved for Later").musicInset()
    }
}

private struct SavedLibraryRows: View {
    private struct Revision: Equatable {
        let profile: UUID
        let films, stations: UUID
        let bookLibrary: UUID?
        let books: [Audiobook]
        let items: [LibraryBookmark]
    }
    @Environment(Playback.self) private var playback
    @Environment(\.locale) private var locale
    private var saves = SavedReferences()
    private var library: Library { saves.library }
    @State private var resolved: Revision?
    @State private var matches: [LibraryBookmark: LibraryBookmark.Match] = [:]
    @State private var removing: LibraryBookmark?

    var body: some View {
        let listening = library.listening
        let source = library.hasListening && listening.catalogueIssue != .rejected ? listening.connection?.connection : nil
        let revision = Revision(profile: library.profile.id, films: library.filmGeneration, stations: library.stations.revision,
                                bookLibrary: source, books: source == nil ? [] : listening.books, items: saves.items)
        VStack(spacing: 12) {
            if resolved != revision {
                ProgressView("Checking library…")
            } else {
                ForEach(revision.items, id: \.self) { item in
                    HStack {
                        Group {
                            if let match = matches[item] { open(match) }
                            else { Label("Unavailable", systemImage: "questionmark.circle") }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("saved.item")
                        Button { removing = item } label: {
                            Label("Remove from Saved", systemImage: "bookmark.slash").labelStyle(.iconOnly)
                                .frame(minWidth: 44, minHeight: 44)
                        }
                        .accessibilityValue(Text(verbatim: removalTitle(matches[item])))
                        .accessibilityIdentifier("saved.remove")
                    }
                    Divider()
                }
            }
        }
        .confirmationDialog("Remove from Saved", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }
        ), titleVisibility: .visible, presenting: removing) { item in
            Button("Remove", role: .destructive) { saves.set(item, saved: false) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Only the bookmark is removed.")
        }
        .task(id: revision) {
            let films = library.films
            let channels = library.channels
            let result = await Task.detached(priority: .userInitiated) {
                LibraryBookmark.resolve(revision.items, profile: revision.profile, films: films, books: revision.books,
                                        bookLibrary: revision.bookLibrary, channels: channels)
            }.value
            guard !Task.isCancelled else { return }
            matches = result
            resolved = revision
        }
    }

    private func removalTitle(_ item: LibraryBookmark.Match?) -> String {
        switch item {
        case .video(let film):
            guard let source = library.account(for: film), library.failures[source.id] != .rejected else { return "" }
            return film.isEpisode ? film.name + " · " + film.subtitle : film.name
        case .station(let channel, let show):
            guard let source = library.account(for: channel), library.failures[source.id] != .rejected else { return "" }
            return show?.title ?? channel.name
        case .book(let book): return book.title
        case nil: return ""
        }
    }

    @ViewBuilder private func open(_ item: LibraryBookmark.Match) -> some View {
        switch item {
        case .video(let film):
            if let account = library.account(for: film), library.failures[account.id] != .rejected {
                if film.isEpisode {
                    Button {
                        guard let current = library.films.first(where: { $0.id == film.id }) else { return }
                        playback.play(.film(current, account))
                    } label: {
                        label(film.name, film.subtitle, symbol: "play.circle")
                    }
                } else {
                    NavigationLink(value: TitleRoute(id: film.id)) {
                        label(film.name, [locale.label("Movie"), film.year.map(String.init)].compactMap { $0 }.joined(separator: " · "),
                              symbol: "film")
                    }
                }
            } else { Text("Unavailable") }
        case .book(let book):
            NavigationLink { BookDetail(audio: library.listening, book: book) } label: {
                label(book.title, [locale.label("Audiobook"), book.narrator].compactMap { $0 }.joined(separator: " · "),
                      symbol: "book.closed")
            }
        case .station(let channel, let show):
            if let account = library.account(for: channel), library.failures[account.id] != .rejected {
                if let show {
                    NavigationLink {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 16) {
                                Text(show.title).font(.title2.bold())
                                Text(channel.name)
                                Text(show.start, style: .date)
                                Text((show.start..<show.end).formatted(.interval.hour().minute().locale(locale)))
                                if let summary = show.summary { Text(summary) }
                            }.padding()
                        }.navigationTitle("Programme details")
                    } label: {
                        label(show.title, channel.name, symbol: "calendar")
                    }
                } else {
                    Button {
                        playback.channelOrder = ChannelOrder(library.channels)
                        playback.play(.channel(channel, account))
                    } label: { label(channel.name, locale.label("Live TV"), symbol: "tv") }
                }
            } else { Text("Unavailable") }
        }
    }

    private func label(_ name: String, _ detail: String, symbol: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: name).font(.headline)
                Text(verbatim: detail).font(.subheadline).foregroundStyle(.secondary)
            }
        } icon: { Image(systemName: symbol) }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}
#endif
