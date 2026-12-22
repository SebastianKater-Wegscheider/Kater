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
                Color.black.ignoresSafeArea()
            } else if library.selectingProfile {
                NavigationView { TouchProfiles(locked: true) }.navigationViewStyle(.stack)
            } else {
                TouchTabs()
                    .id(library.profile.id)
                    .environmentObject(library.listening)
            }
        }
        .overlay { KaterLaunch(ready: library.restored || library.selectingProfile) }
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
                    }.accessibilityIdentifier("touch.settings")
                }
        }
        .navigationViewStyle(.stack)
        .safeAreaInset(edge: .bottom, spacing: 0) { TouchMiniPlayer() }
        .tabItem { Label(title, systemImage: symbol) }
    }
}

// The native blue fill becomes pale when dark appearance and increased
// contrast are combined. Keep the system button's shape and press feedback.
struct TouchPlaybackLabel: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    @ViewBuilder func body(content: Content) -> some View {
        if scheme == .dark && contrast == .increased {
            content.foregroundStyle(.black)
        } else {
            content
        }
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

    @AppStorage("browse.rows") private var order = ""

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
            if let first = library.featuredFilm {
                let pool = library.discovery.recommendations + library.catalogue.recentlyAdded
                let alternatives = library.unique(pool).lazy.filter {
                    $0.itemID != first.titleItemID && !library.isDismissed($0.suggested)
                }
                TouchHighlights(films: [first] + alternatives.prefix(4).map(\.suggested))
            }
            ForEach(ShelfRow.ordered(order, listening: library.hasListening)) { row in
                switch row {
                case .resume: shelf(row, library.continueWatching)
                case .listening: TouchContinueBooks()
                case .next: shelf(row, library.nextUp)
                case .live:
                    let favourites = library.favourites
                    let channels = favourites.isEmpty ? library.channels : favourites
                    if !channels.isEmpty {
                        Section(favourites.isEmpty ? "Live TV" : "Favourite Channels") {
                            ForEach(channels.prefix(3)) { TouchChannel(channel: $0, order: channels) }
                        }
                    }
                case .saved: shelf(row, library.watchlist.map(\.suggested))
                case .picks: shelf(row, library.unique(library.discovery.recommendations).map(\.suggested))
                case .movies: shelf(row, library.unique(library.discovery.movies).map(\.suggested))
                case .shows: shelf(row, library.unique(library.discovery.shows).map(\.suggested))
                case .episodes: shelf(row, library.discovery.episodes)
                case .history: shelf(row, library.recentlyWatched)
                }
            }
            Section {
                NavigationLink("Downloads", destination: TouchDownloads())
                NavigationLink("Files and folders", destination: TouchFiles())
                NavigationLink("Sources", destination: TouchSources())
            }
        }.refreshable { await library.refreshServers() }
    }

    @ViewBuilder private func shelf(_ row: ShelfRow, _ films: [Film]) -> some View {
        if !films.isEmpty {
            Section(LocalizedStringKey(row.title)) {
                ForEach(films.prefix(3)) { TouchFilmLink(film: $0) }
                if films.count > 3 {
                    NavigationLink("Show All") {
                        List(films) { TouchFilmLink(film: $0) }.navigationTitle(LocalizedStringKey(row.title))
                    }
                }
            }
        }
    }
}

private struct TouchHighlights: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var playback: Playback
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var type
    @AppStorage("browse.rotate") private var rotate = true
    @State private var offset = 0
    @State private var manual = false
    let films: [Film]

    var body: some View {
        let index = offset % films.count
        let current = films[index]
        let automatic = rotate && !manual && !voiceOver && !reduceMotion && phase == .active
            && type <= .large && playback.choice == nil && films.count > 1
        VStack(alignment: .leading, spacing: 8) {
            TouchFilmLink(film: current)
            HStack {
                if let account = library.account(for: current) {
                    Button { playback.play(.film(current, account)) } label: {
                        Label(current.hasProgress ? "Resume" : "Play", systemImage: "play.fill")
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .modifier(TouchPlaybackLabel())
                    }.buttonStyle(.borderedProminent)
                }
                if films.count > 1 {
                    TouchIcon(name: "chevron.left", label: "Previous highlight") {
                        manual = true
                        offset = (index + films.count - 1) % films.count
                    }
                    TouchIcon(name: "chevron.right", label: "Next highlight") {
                        manual = true
                        offset = (index + 1) % films.count
                    }
                }
            }.buttonStyle(.borderless)
        }
        .onChange(of: films.first?.id) { _ in manual = false; offset = 0 }
        .task(id: automatic ? films.count : 0) {
            guard automatic else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 8_000_000_000) } catch { return }
                offset = (offset + 1) % films.count
            }
        }
    }
}

private struct TouchLibrary: View {
    @EnvironmentObject private var library: Library

    var body: some View {
        List {
            Section {
                NavigationLink("Watchlist") { TouchCollection(titles: library.watchlist).navigationTitle("Watchlist") }
                QueueButton()
                NavigationLink("Movies") { TouchCatalogue(series: false) }
                    .accessibilityIdentifier("touch.movies")
                NavigationLink("Series") { TouchCatalogue(series: true) }
                NavigationLink("Audiobooks") { TouchBooks() }
                NavigationLink("Files and folders") { TouchFiles() }
                NavigationLink("Downloads") { TouchDownloads() }
            }
            let collections = library.folders + library.boxSets
            if !collections.isEmpty {
                Section("Collections") {
                    ForEach(collections) { folder in
                        NavigationLink(folder.name) { TouchServerFolder(folder: folder) }
                    }
                }
            }
            Section("Sources") {
                ForEach(library.visibleServers) { account in
                    NavigationLink {
                        TouchCollection(titles: (library.catalogue.movies + library.catalogue.shows)
                            .filter { account.owns($0.artwork.id) }).navigationTitle(account.label)
                    } label: { TouchRow(title: account.label, detail: account.source.rawValue) }
                }
                NavigationLink("Add source") { TouchSetup() }
            }
        }
        .background(TouchBackTitle())
        .refreshable { await library.refreshServers() }
    }
}

struct TouchCollection: View {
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
