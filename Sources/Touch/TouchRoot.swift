// SPDX-License-Identifier: MPL-2.0
import MediaCore
import SwiftUI

extension Library: ObservableObject {}
extension Playback: ObservableObject {}
extension Listening: ObservableObject {}

struct TouchRoot: View {
    @ObservedObject var library: Library
    let playback: Playback
    @AppStorage(Languages.interfaceKey) private var interface = ""
    @AppStorage(Languages.metadataKey) private var metadata = ""
    @AppStorage(Languages.originalsKey) private var originals = false
    @State private var movie = false

    var body: some View {
        let app = Languages.interface(interface)
        let language = MediaLanguage(language: metadata.isEmpty ? app : metadata, originalTitles: originals)
        Group {
            if !library.restored && !library.selectingProfile {
                ProgressView()
            } else if library.selectingProfile {
                NavigationView { TouchProfiles(locked: true) }.navigationViewStyle(.stack)
            } else {
                TouchTabs()
                    .id(library.profile.id)
                    .environmentObject(library.listening)
            }
        }
        .onAppear { library.configure(language) }
        .onChange(of: language) { library.configure($0) }
        .onReceive(playback.$choice.map { $0 != nil }.removeDuplicates()) { movie = $0 }
        .fullScreenCover(isPresented: $movie) { TouchMovie().touchReviewSize() }
        .environmentObject(library)
        .environmentObject(playback)
        .environment(\.locale, Languages.locale(app))
    }
}

private struct TouchTabs: View {
    @EnvironmentObject private var library: Library
    @State private var listening = false
    @State private var connected = false

    var body: some View {
        Group {
            if library.ordered.isEmpty && library.fileLibraries.isEmpty && !connected {
                NavigationView { TouchSetup() }.navigationViewStyle(.stack)
            } else {
                TabView {
                    stack("Home", "house") { TouchHome() }
                    stack("Library", "books.vertical") { TouchLibrary() }
                    stack("Live TV", "tv") { TouchLive() }
                    stack("Search", "magnifyingglass") { TouchSearch() }
                }
            }
        }
        .onReceive(library.listening.$enabled.removeDuplicates()) { connected = $0 }
        .onReceive(library.listening.$expanded.removeDuplicates()) { listening = $0 }
        .sheet(isPresented: $listening, onDismiss: { library.listening.expanded = false }) {
            TouchBookPlayer().touchReviewSize()
        }
        .alert("Kater", isPresented: Binding(get: { library.actionError != nil },
            set: { if !$0 { library.actionError = nil } })) {
            Button("OK") { library.actionError = nil }
        } message: { Text(verbatim: Languages.current.label(library.actionError ?? "")) }
    }

    private func stack<Screen: View>(_ title: LocalizedStringKey, _ symbol: String,
                                      @ViewBuilder content: () -> Screen) -> some View {
        NavigationView {
            content()
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    NavigationLink(destination: TouchSettings()) {
                        Label("Settings", systemImage: "gearshape").labelStyle(.iconOnly)
                    }
                }
        }
        .navigationViewStyle(.stack)
        .safeAreaInset(edge: .bottom, spacing: 0) { TouchMiniPlayer() }
        .tabItem { Label(title, systemImage: symbol) }
    }
}

struct TouchRow: View {
    let title: String
    var detail = ""
    var progress: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: title).font(.headline).fixedSize(horizontal: false, vertical: true)
            if !detail.isEmpty {
                Text(verbatim: detail).font(.subheadline).foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let progress, progress.isFinite { ProgressView(value: min(1, max(0, progress))) }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

func touchTime(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds >= 0, seconds < 1e10 else { return "–" }
    let time = Int(seconds)
    return time >= 3600
        ? String(format: "%d:%02d:%02d", time / 3600, time / 60 % 60, time % 60)
        : String(format: "%d:%02d", time / 60, time % 60)
}

func touchMessage(_ error: Error) -> String {
    if let issue = error as? PlaybackIssue { return Languages.current.label(issue.localizedDescription) }
    if let issue = error as? ProfileError { return Languages.current.label(issue.localizedDescription) }
    return Languages.current.label(PlaybackIssue.offline.localizedDescription)
}

private struct TouchHome: View {
    @EnvironmentObject private var library: Library

    var body: some View {
        List {
            if !library.failures.isEmpty || library.listening.catalogueIssue != nil {
                Section {
                    Label("Offline", systemImage: "wifi.slash")
                    Button("Retry") { Task { await library.retryUnavailableSources() } }
                    NavigationLink("Downloads", destination: TouchDownloads())
                }
            }
            ForEach(library.journals.values.flatMap(\.positions).filter { $0.remote != nil }) { pending in
                Section("Choose a position") {
                    Text(verbatim: library.films.first(where: { $0.itemID == pending.item })?.name ?? "")
                    Button { Task { await library.resolve(pending, preferLocal: true) } } label: {
                        Text("On this device") + Text(verbatim: " · " + touchTime(pending.local))
                    }
                    Button { Task { await library.resolve(pending, preferLocal: false) } } label: {
                        Text("On server") + Text(verbatim: " · " + touchTime(pending.remote?.seconds ?? 0))
                    }
                }
            }
            let watching = library.continueWatching
            if !watching.isEmpty {
                Section("Continue Watching") {
                    ForEach(watching.prefix(8)) { TouchFilmLink(film: $0) }
                }
            }
            TouchContinueBooks()
            let favourites = library.favourites
            let channels = favourites.isEmpty ? library.channels : favourites
            if !channels.isEmpty {
                Section("Live TV") {
                    ForEach(channels.prefix(3)) { TouchChannel(channel: $0, order: channels) }
                }
            }
            Section {
                NavigationLink("Downloads", destination: TouchDownloads())
                NavigationLink("Files and folders", destination: TouchFiles())
                NavigationLink("Sources", destination: TouchSources())
            }
            let recent = library.catalogue.recentlyAdded
            if !recent.isEmpty {
                Section("Recently Added") { ForEach(recent.prefix(12)) { TouchFilmLink(film: $0.suggested) } }
            }
        }.refreshable { await library.refreshServers() }
    }
}

private struct TouchLibrary: View {
    @EnvironmentObject private var library: Library

    var body: some View {
        List {
            Section {
                NavigationLink("Watchlist") { TouchCollection(titles: library.watchlist).navigationTitle("Watchlist") }
                NavigationLink("Movies") { TouchCollection(titles: library.catalogue.movies).navigationTitle("Movies") }
                NavigationLink("Series") { TouchCollection(titles: library.catalogue.shows).navigationTitle("Series") }
                NavigationLink("Audiobooks") { TouchBooks() }
                NavigationLink("Files and folders") { TouchFiles() }
                NavigationLink("Downloads") { TouchDownloads() }
            }
            Section("Sources") {
                ForEach(library.ordered.filter { $0.source.isMediaServer }) { account in
                    NavigationLink {
                        TouchCollection(titles: (library.catalogue.movies + library.catalogue.shows)
                            .filter { account.owns($0.artwork.id) }).navigationTitle(account.label)
                    } label: { TouchRow(title: account.label, detail: account.source.rawValue) }
                }
                NavigationLink("Add source") { TouchSetup() }
            }
        }.refreshable { await library.refreshServers() }
    }
}

private struct TouchCollection: View {
    let titles: [Catalogue.Title]
    @State private var filter = ""
    var body: some View {
        let matches = filter.isEmpty ? titles : titles.filter { $0.name.localizedStandardContains(filter) }
        List {
            if matches.isEmpty { Text("No results") }
            ForEach(matches) { TouchFilmLink(film: $0.suggested) }
        }.searchable(text: $filter)
    }
}

private struct TouchSearch: View {
    @EnvironmentObject private var library: Library
    @State private var query = ""

    var body: some View {
        List {
            if query.isEmpty { Text("Search your library") }
            else {
                let catalogue = library.catalogue
                let titles = (catalogue.movies + catalogue.shows).filter { $0.name.localizedStandardContains(query) }
                let books = library.matchingBooks(query).books
                let channels = library.channels.filter { $0.name.localizedStandardContains(query) }
                let folders = library.fileLibraries.filter { folder in
                    folder.index.videos.contains { $0.title.localizedStandardContains(query) }
                }
                if titles.isEmpty && books.isEmpty && channels.isEmpty && folders.isEmpty {
                    Text("No results")
                    Button("Clear search") { query = "" }
                }
                ForEach(titles) { TouchFilmLink(film: $0.suggested) }
                ForEach(books) { TouchBookLink(book: $0) }
                ForEach(channels) { TouchChannel(channel: $0, order: channels) }
                ForEach(folders) { folder in
                    NavigationLink(folder.name) { TouchFolder(folder: folder, query: query) }
                }
            }
        }.searchable(text: $query)
    }
}

extension View {
    @ViewBuilder func touchReviewSize() -> some View {
        #if DEBUG && targetEnvironment(simulator)
        modifier(TouchReviewSize())
        #else
        self
        #endif
    }
}

#if DEBUG && targetEnvironment(simulator)
/// Reserve the twenty-point status bar above the portrait content. This
/// measures compact layout on a newer simulator, never OS compatibility.
struct TouchReviewSize: ViewModifier {
    @Environment(\.verticalSizeClass) private var height

    func body(content: Content) -> some View {
        if ProcessInfo.processInfo.arguments.contains("--ipod-layout") {
            let landscape = height == .compact
            content.frame(width: landscape ? 568 : 320, height: landscape ? 320 : 548).clipped()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        } else { content }
    }
}
#endif
