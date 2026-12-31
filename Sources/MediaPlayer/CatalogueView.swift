import MediaCore
import SwiftUI

#if !KATER_IOS15
struct TitleRoute: Hashable {
    let id: String
}

#if os(tvOS)
    private let posterSize: CGFloat = 250
    private let posterGap: CGFloat = 40
#else
    private let posterSize: CGFloat = 138
    private let posterGap: CGFloat = 16
#endif

struct LibraryGrid: View {
    @Environment(\.locale) private var locale
    @Environment(Library.self) private var library
    @Environment(\.dynamicTypeSize) private var type
    @State var shows: Bool? = nil
    var fixedCategory = false
    @State private var listening = false
    private var showingBooks: Bool { library.hasListening && listening }
    @State private var randomSelection = false
    @State private var selectedSource: UUID?
    @State private var newest = false
    @State private var filter = LibraryFilter()
    private var collections: [Jellyfin.Collection] { library.folders + library.boxSets }
    #if os(macOS)
        @Binding var folder: String
    #else
        @State private var folder = ""
    #endif
    @State private var loadedFolder = ""
    @State private var members: Set<String>?
    @State private var failed = false

    private var catalogue: Catalogue {
        guard let members else { return library.catalogue }
        return Catalogue(
            library.films.filter { members.contains($0.id) || members.contains($0.scopedTitleID) },
            resumeIDs: library.resumeIDs)
    }

    var body: some View {
        let index = catalogue
        let isTV = shows ?? index.movies.isEmpty
        let filtered = sorted(isTV ? index.shows : index.movies)
        let titles = selectedSource == nil && members == nil ? library.unique(filtered) : filtered
        let active = collections.first { $0.id == folder }
        #if os(tvOS)
            let gap: CGFloat = 40
        #else
            let gap: CGFloat = 18
        #endif
        VStack(alignment: .leading, spacing: gap) {
            #if !os(iOS)
                if !showingBooks {
                    let header = type.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout())
                    header {
                        sourcePicker
                        if !type.isAccessibilitySize { Spacer(minLength: 4) }
                        libraryActions(series: isTV)
                    }
                }
            #endif
            if !fixedCategory && library.hasListening {
                let picker = Picker("Library", selection: Binding(
                    get: { showingBooks ? 2 : (isTV ? 1 : 0) },
                    set: { value in
                        listening = value == 2
                        if !listening { shows = value == 1 }
                    })
                ) {
                    Text("Movies").tag(0)
                    Text("TV Shows").tag(1)
                    Text("Audiobooks").tag(2)
                }
                if type.isAccessibilitySize {
                    picker.pickerStyle(.menu)
                } else {
                    picker.pickerStyle(.segmented).labelsHidden()
                }
                if showingBooks { ListeningShelf(audio: library.listening) }
            } else if !fixedCategory {
                Picker("Library", selection: Binding(get: { isTV }, set: { shows = $0 })) {
                    Text("Movies").tag(false)
                    Text("TV Shows").tag(true)
                }
                .pickerStyle(.segmented).labelsHidden()
            }
            if !showingBooks {
                #if os(iOS)
                    sourcePicker
                #endif
                let controls =
                    type.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                    : AnyLayout(HStackLayout(spacing: 10))
                controls {
                    if !collections.isEmpty {
                        Menu {
                            Picker("Jellyfin library", selection: $folder) {
                                Text("All Libraries").tag("")
                                Section("Libraries") {
                                    ForEach(library.folders) { item in Text(item.name).tag(item.id) }
                                }
                                if !library.boxSets.isEmpty {
                                    Section("Collections") {
                                        ForEach(library.boxSets) { item in Text(item.name).tag(item.id) }
                                    }
                                }
                            }
                        } label: {
                            Label(active?.name ?? locale.label("All Libraries"), systemImage: "books.vertical")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                        }.tint(.primary).accessibilityIdentifier("library.folders")
                    }
                    HStack(spacing: 8) {
                        if !type.isAccessibilitySize { Spacer(minLength: 0) }
                        if members != nil || folder.isEmpty {
                            let count = titles.count
                            let noun = isTV ? (count == 1 ? "show" : "shows") : (count == 1 ? "movie" : "movies")
                            Text("\(count) \(locale.label(noun))").font(.subheadline).monospacedDigit()
                                .foregroundStyle(.primary.opacity(0.75)).fixedSize(horizontal: false, vertical: true)
                        }
                        Menu {
                            Picker("Sort by", selection: $newest) {
                                Text("Title").tag(false)
                                Text("Release year").tag(true)
                            }
                            Divider()
                            Menu("Genre") {
                                Picker("Genre", selection: $filter.genre) {
                                    Text("All genres").tag("")
                                    ForEach(library.discovery.genres, id: \.self) { Text($0).tag($0) }
                                }
                            }
                            Menu("Year") {
                                Picker("Release year", selection: $filter.year) {
                                    Text("All years").tag(0)
                                    ForEach(library.discovery.years, id: \.self) { Text(String($0)).tag($0) }
                                }
                            }
                            Menu("Minimum rating") {
                                Picker("Minimum rating", selection: $filter.rating) {
                                    Text("All ratings").tag(0)
                                    ForEach(1...9, id: \.self) { Text("\($0)+ / 10").tag($0) }
                                }
                            }
                            Menu("Watched") {
                                Picker("Watched", selection: $filter.status) {
                                    ForEach(WatchedFilter.allCases) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                                }
                            }
                            Divider()
                            Button("Clear filters") {
                                filter = LibraryFilter()
                                newest = false
                            }
                        } label: {
                            Label(
                                "Sort and Filter",
                                systemImage: filter != LibraryFilter() || newest
                                    ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle"
                            )
                            .labelStyle(.iconOnly).font(.title2).frame(minWidth: 44, minHeight: 44)
                        }.accessibilityIdentifier("library.sort")
                    }
                }
                #if os(tvOS)
                    .focusSection()
                #endif
                if filter != LibraryFilter() || newest {
                    HStack {
                        Text([filter.genre, filter.year > 0 ? String(filter.year) : "",
                              filter.rating > 0 ? "\(filter.rating)+ / 10" : "",
                              filter.status == .any ? "" : locale.label(filter.status.rawValue),
                              newest ? locale.label("Release year") : ""]
                            .filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.subheadline.weight(.medium))
                        Spacer(minLength: 4)
                        Button { filter = LibraryFilter(); newest = false } label: {
                            Label("Clear filters", systemImage: "xmark.circle.fill")
                                .labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44)
                        }.accessibilityIdentifier("library.clear")
                    }
                }
                if failed {
                    ContentUnavailableView {
                        Label("Couldn’t open this library", systemImage: "books.vertical")
                    } actions: {
                        Button("Show All Libraries") { folder = "" }
                    }.centeredResult()
                } else if active != nil && members == nil {
                    ProgressView().centeredResult()
                } else if titles.isEmpty {
                    ContentUnavailableView(
                        isTV ? "No TV shows" : "No movies", systemImage: isTV ? "tv" : "film",
                        description: Text(
                            filter != LibraryFilter() ? "Try clearing the filters." : "Try another library or category."))
                        .centeredResult()
                } else {
                    PosterGrid(titles: titles)
                }
            }
        }
        .onChange(of: library.hasListening) { _, available in
            if !available { listening = false }
        }
        #if os(iOS)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if !showingBooks { libraryActions(series: isTV) }
                }
            }
        #endif
        .sheet(isPresented: $randomSelection) {
            SurpriseView(films: titles.map(\.suggested))
        }
        .onChange(of: selectedSource) { _, _ in folder = "" }
        .onChange(of: library.visibleServers.map(\.id)) { _, ids in
            if let selectedSource, !ids.contains(selectedSource) { self.selectedSource = nil; folder = "" }
        }
        .task(id: folder) {
            if folder == loadedFolder && !failed { return }
            members = nil
            shows = nil
            loadedFolder = ""
            failed = false
            guard let active else { return }
            members = library.cachedMembers(active)
            do {
                let ids = try await library.members(of: active)
                guard !Task.isCancelled else { return }
                members = ids
                loadedFolder = active.id
                shows = nil
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }

    @ViewBuilder private var sourcePicker: some View {
        if library.visibleServers.count > 1 {
            Picker("Source", selection: $selectedSource) {
                Text("All Sources").tag(nil as UUID?)
                ForEach(library.visibleServers) { account in Text(account.label).tag(Optional(account.id)) }
            }.pickerStyle(.menu)
        }
    }

    @ViewBuilder private func libraryActions(series: Bool) -> some View {
        NavigationLink {
            CollectionList(series: series, rule: filter, source: selectedSource)
        } label: { Label("Collections", systemImage: "square.stack") }
            .labelStyle(.iconOnly).accessibilityLabel("Collections")
        Button { randomSelection = true } label: {
            Label("Surprise Me", systemImage: "dice")
        }
        .accessibilityIdentifier("library.surprise")
    }

    private func sorted(_ titles: [Catalogue.Title]) -> [Catalogue.Title] {
        let items =
            filter == LibraryFilter() && selectedSource == nil
            ? titles
            : titles.filter {
                (selectedSource == nil || library.account(for: $0.artwork)?.id == selectedSource)
                    && filter.includes($0, metadata: library.discovery.metadata[$0.artwork.scopedTitleID])
            }
        return newest
            ? items.sorted {
                (library.discovery.metadata[$0.artwork.scopedTitleID]?.year ?? $0.year ?? 0)
                    > (library.discovery.metadata[$1.artwork.scopedTitleID]?.year ?? $1.year ?? 0)
            } : items
    }
}

#endif
struct CollectionList: View {
    #if KATER_IOS15
    @EnvironmentObject private var library: Library
    #else
    @Environment(Library.self) private var library
    #endif
    let series: Bool
    let rule: LibraryFilter
    let source: UUID?

    var body: some View {
        List {
            ForEach(library.visibleServers.filter { source == nil || source == $0.id }) { account in
                Section(account.label) {
                    NavigationLink {
                        GroupEditor(account: account, group: LibraryGroup(name: "", series: series, rule: rule))
                    } label: {
                        Label("Save Current Filters", systemImage: "line.3.horizontal.decrease.circle")
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    NavigationLink {
                        GroupEditor(account: account, group: LibraryGroup(name: "", series: series))
                    } label: {
                        Label("New Ordered Collection", systemImage: "text.badge.plus")
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach((library.libraries[account.id]?.groups ?? []).filter { $0.series == series }) { group in
                        NavigationLink {
                            GroupContents(account: account, group: group)
                        } label: {
                            Label(group.name, systemImage: group.rule == nil ? "list.number" : "line.3.horizontal.decrease")
                        }
                    }
                    if !series {
                        FranchiseList(account: account)
                    }
                }
            }
        }
        .navigationTitle("Collections")
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

private struct FranchiseList: View {
    #if KATER_IOS15
    @EnvironmentObject private var library: Library
    #else
    @Environment(Library.self) private var library
    #endif
    let account: Account
    @State private var suggestions: [LibraryGroup] = []
    var body: some View {
        ForEach(suggestions) { group in
            NavigationLink {
                GroupContents(account: account, group: group, suggested: true)
            } label: { Label(group.name, systemImage: "sparkles") }
        }
        .task(id: library.filmGeneration) {
            let movies = library.catalogue.movies.filter { account.owns($0.artwork.id) }
            let result = await Task.detached { LibraryGroup.franchises(in: movies) }.value
            if !Task.isCancelled { suggestions = result }
        }
    }
}

private struct GroupContents: View {
    #if KATER_IOS15
    @EnvironmentObject private var library: Library
    #else
    @Environment(Library.self) private var library
    #endif
    @Environment(\.dismiss) private var dismiss
    let account: Account
    let group: LibraryGroup
    var suggested = false

    var body: some View {
        let saved = library.libraries[account.id]?.groups?.first { $0.id == group.id }
        let current = saved ?? group
        let titles = current.series ? library.catalogue.shows : library.catalogue.movies
        let items = current.members(in: titles.filter { account.owns($0.artwork.id) }, metadata: library.discovery.metadata)
        CatalogueScrollView {
            VStack(alignment: .leading) {
                if suggested && saved == nil {
                    Text("Suggested from film names. Saving a copy keeps this order.").font(.caption)
                }
                NavigationLink(saved == nil ? "Save a Copy…" : "Edit Collection…") {
                    GroupEditor(account: account, group: current)
                }
                #if KATER_IOS15
                if items.isEmpty { Text("No matching titles") }
                ForEach(items) { title in
                    NavigationLink { TouchDetail(original: title.suggested) } label: {
                        TouchRow(title: title.name, detail: title.suggested.subtitle)
                    }
                    Divider()
                }
                #else
                if items.isEmpty { Text("No matching titles").centeredResult() }
                else { PosterGrid(titles: items) }
                #endif
            }.padding()
        }.navigationTitle(current.name)
            #if KATER_IOS15
            .onChange(of: saved?.id) { id in if id == nil { dismiss() } }
            #else
            .onChange(of: saved?.id) { _, id in if id == nil { dismiss() } }
            #endif
    }
}

private struct GroupEditor: View {
    @Environment(\.locale) private var locale
    #if KATER_IOS15
    @EnvironmentObject private var library: Library
    #else
    @Environment(Library.self) private var library
    #endif
    @Environment(\.dismiss) private var dismiss
    let account: Account
    @State var group: LibraryGroup
    @State private var query = ""
    @State private var removing = false

    var body: some View {
        let titles = (group.series ? library.catalogue.shows : library.catalogue.movies).filter { account.owns($0.artwork.id) }
        let existing = library.libraries[account.id]?.groups?.contains { $0.id == group.id } == true
        List {
            Section("Collection name") {
                TextField("Collection name", text: $group.name)
            }
            #if os(tvOS)
                saveButton
            #endif
            if let rule = group.rule {
                Text([rule.genre, rule.year == 0 ? "" : String(rule.year), rule.rating > 0 ? "\(rule.rating)+" : "",
                    locale.label(rule.status.rawValue)].filter { !$0.isEmpty }.joined(separator: " · "))
                Text("Matching titles update with the library. Save new filters from the library to create another collection.")
                    .font(.subheadline)
            } else {
                Section("Order") {
                    ForEach(group.order, id: \.self) { key in
                        if let index = group.order.firstIndex(of: key) {
                            Menu(titles.first { $0.itemID == key }?.name ?? locale.label("Unavailable")) {
                                Button("Move Up") { group.order.swapAt(index, index - 1) }.disabled(index == 0)
                                Button("Move Down") { group.order.swapAt(index, index + 1) }.disabled(index + 1 == group.order.count)
                                Button("Remove", role: .destructive) { group.order.removeAll { $0 == key } }
                            }
                        }
                    }
                }
                Section("Add Titles") {
                    TextField("Find a title", text: $query)
                    let results = titles.lazy.filter {
                        !group.order.contains($0.itemID) && (query.isEmpty || $0.name.searchKey.contains(query.searchKey))
                    }.prefix(100)
                    if results.isEmpty { Text("No matching titles").foregroundStyle(.secondary) }
                    ForEach(Array(results)) { item in
                        Button {
                            group.order.append(item.itemID)
                        } label: { Label(item.name, systemImage: "plus.circle") }
                    }
                }
            }
            if existing {
                Button("Delete Collection", role: .destructive) { removing = true }
                    .confirmationDialog("Delete this collection?", isPresented: $removing) {
                        Button("Delete Collection", role: .destructive) {
                            library.saveGroup(group, on: account.id, remove: true)
                            dismiss()
                        }
                    }
            }
        }
        .navigationTitle("Collection")
        #if !os(tvOS)
            .toolbar { ToolbarItem(placement: .confirmationAction) { saveButton } }
        #endif
    }

    private var saveButton: some View {
        let name = group.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return Button("Save") {
            group.name = name
            library.saveGroup(group, on: account.id)
            dismiss()
        }.disabled(name.isEmpty || library.connections[account.id] == nil)
    }
}

#if !KATER_IOS15
private struct SurpriseView: View {
    @Environment(\.locale) private var locale
    @Environment(Library.self) private var library
    @Environment(Playback.self) private var playback
    @Environment(\.dismiss) private var dismiss
    let films: [Film]
    @State private var filter = SurpriseFilter()
    @State private var pick: Film?

    @Environment(\.dynamicTypeSize) private var type
    @State private var canReroll = false
    @State private var hasLibraryTitles = false

    private func choose() {
        let eligible = films.filter { film in
            guard let account = library.account(for: film) else { return false }
            return library.failures[account.id] == nil
        }
        hasLibraryTitles = !eligible.isEmpty
        (pick, canReroll) = filter.selection(from: eligible, metadata: library.discovery.metadata, excluding: pick?.id)
    }

    var body: some View {
        NavigationStack {
            Form {
                if let pick, let account = library.account(for: pick) {
                    Section {
                        HStack(spacing: 16) {
                            if !type.isAccessibilitySize {
                                Artwork(film: pick).frame(width: 84, height: 126)
                                    .clipShape(RoundedRectangle(cornerRadius: 8)).accessibilityHidden(true)
                            }
                            VStack(alignment: .leading, spacing: 6) {
                                Text(verbatim: pick.name).font(.title3.bold())
                                Text([pick.episode, locale.runningTime(pick), account.label].compactMap { $0 }.joined(separator: " · "))
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        }.accessibilityElement(children: .combine)
                        Button { dismiss(); playback.play(.film(pick, account)) } label: {
                            Label("Play", systemImage: "play.fill").frame(maxWidth: .infinity, minHeight: 34)
                        }.buttonStyle(.borderedProminent)
                        if canReroll {
                            Button(action: choose) { Label("Pick Again", systemImage: "shuffle") }
                        }
                    }
                } else if hasLibraryTitles {
                    Section {
                        Text("No available titles match. Try a longer runtime, another genre or include watched titles.")
                        Button("Reset Filters") { filter = SurpriseFilter(); filter.unwatched = false }
                    }
                }
                if hasLibraryTitles {
                    Section("Pick from this library") {
                        Picker("Maximum runtime", selection: $filter.minutes) {
                            Text("Any length").tag(0)
                            ForEach([20, 30, 45, 60, 90, 120, 150, 180], id: \.self) { Text("\($0) min").tag($0) }
                        }
                        Picker("Genre", selection: $filter.genre) {
                            Text("All genres").tag("")
                            ForEach(library.discovery.genres, id: \.self) { Text($0).tag($0) }
                        }
                        Toggle("Unwatched only", isOn: $filter.unwatched)
                    }
                }
                #if os(tvOS)
                    Button("Done") { dismiss() }
                #endif
            }
            #if !os(tvOS)
                .formStyle(.grouped)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
            #endif
            .overlay {
                if !hasLibraryTitles {
                    ContentUnavailableView("No titles available", systemImage: "film",
                        description: Text("Check the connection to your library or choose another source."))
                        .allowsHitTesting(false)
                }
            }
            .navigationTitle("Surprise Me")
            .onChange(of: filter, initial: true) { _, _ in choose() }
            .onChange(of: library.failures) { _, _ in choose() }
        }
        #if os(macOS)
            .frame(minWidth: 420, minHeight: 470)
        #endif
    }
}

/// Measure the rail itself, so split views and sidebars get the same layout
/// as a window of that width. Captions must not compress the artwork.
private struct ShelfTile: ViewModifier {
    @Environment(\.dynamicTypeSize) private var type
    let preferred: CGFloat
    let spacing: CGFloat

    func body(content: Content) -> some View {
        #if os(tvOS)
            let peek: CGFloat = 0
        #else
            let peek: CGFloat = 0.30
        #endif
        let width = type.isAccessibilitySize ? preferred * 1.5 : preferred
        return content.fixedSize(horizontal: false, vertical: true)
            .containerRelativeFrame(.horizontal) { available, _ in
                CatalogueLayout.tileWidth(available: available, spacing: spacing, preferred: width, peek: peek)
            }
    }
}

extension View {
    func shelfTile(preferred: CGFloat, spacing: CGFloat) -> some View {
        modifier(ShelfTile(preferred: preferred, spacing: spacing))
    }
}

/// The horizontal scroll view must cover the visible gutters too. Letting
/// tiles draw outside an inset lazy stack makes them disappear at its bounds.
struct CatalogueRail<Content: View>: View {
    let inset: CGFloat
    let spacing: CGFloat
    var fitCaptions = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView(.horizontal) {
            if fitCaptions {
                // Short rows can measure the actual tallest caption. Longer lists
                // keep lazy loading and their reserved caption height.
                HStack(alignment: .top, spacing: spacing) { content() }.scrollTargetLayout()
            } else {
                LazyHStack(alignment: .top, spacing: spacing) { content() }.scrollTargetLayout()
            }
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.viewAligned)
        #if os(tvOS)
            .scrollClipDisabled() // Keep enlarged focus rings outside the rail.
        #else
            .contentMargins(.horizontal, inset, for: .scrollContent)
            .padding(.horizontal, -inset)
        #endif
    }
}

/// A lazy horizontal stack takes its height from the first visible cells.
/// Reserve the combined caption height independently of the visible text so
/// a short title and its subtitle stay together at the top of the space.
struct ShelfCaption: View {
    @Environment(\.dynamicTypeSize) private var type
    let title: String
    let detail: String
    var detailLines = 2
    var titleFont = Font.headline
    var detailFont = Font.subheadline
    var detailColor = Color.primary.opacity(0.75)
    var alignment = HorizontalAlignment.leading

    var body: some View {
        let lines = type.isAccessibilitySize ? 3 : 2
        let secondaryLines = type.isAccessibilitySize ? max(2, detailLines) : detailLines
        ZStack(alignment: .topLeading) {
            VStack(spacing: 4) {
                Text(verbatim: " ").font(titleFont).lineLimit(lines, reservesSpace: true)
                Text(verbatim: " ").font(detailFont).lineLimit(secondaryLines, reservesSpace: true)
            }.hidden().accessibilityHidden(true)
            VStack(alignment: alignment, spacing: 4) {
                Text(title).font(titleFont).lineLimit(lines)
                if !detail.isEmpty {
                    Text(detail).font(detailFont).foregroundStyle(detailColor).lineLimit(secondaryLines)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct PosterRail: View {
    let titles: [Catalogue.Title]
    var inset: CGFloat = 0
    var compact = false

    var body: some View {
        CatalogueRail(inset: inset, spacing: posterGap) {
            ForEach(titles) { title in
                PosterLink(title: title, onShelf: true, compact: compact)
                    .shelfTile(preferred: posterSize, spacing: posterGap)
            }
        }
    }
}

struct PosterGrid: View {
    @Environment(Library.self) private var library
    let titles: [Catalogue.Title]
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        let width = type.isAccessibilitySize ? posterSize * 1.7 : posterSize
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: width), spacing: posterGap, alignment: .top)],
            alignment: .leading, spacing: posterGap + 8
        ) {
            ForEach(Array(titles.enumerated()), id: \.element.id) { index, title in
                PosterLink(title: title)
                    .task(id: title.id) {
                        guard titles.indices.contains(index + 4), let art = library.artwork(for: titles[index + 4].artwork) else { return }
                        try? await Task.sleep(for: .milliseconds(150))
                        guard !Task.isCancelled else { return }
                        _ = await art.image(ArtworkKey.images(for: titles[index + 4].artwork))
                    }
            }
        }
    }
}

private struct PosterLink: View {
    @Environment(Library.self) private var library
    @Environment(\.locale) private var locale
    let title: Catalogue.Title
    var onShelf = false
    var compact = false
    var body: some View {
        #if os(tvOS)
            TVPoster(title: title)
        #else
        NavigationLink(value: TitleRoute(id: title.id)) {
            VStack(alignment: .leading, spacing: 5) {
                Artwork(film: title.artwork)
                    .aspectRatio(2.0 / 3, contentMode: .fit)
                    .overlay(alignment: .bottom) {
                        if !title.series { WatchProgress(film: title.suggested) }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(alignment: .topTrailing) {
                        if title.finished {
                            Image(systemName: "checkmark.circle.fill").symbolRenderingMode(.palette)
                                .foregroundStyle(.white, .black.opacity(0.8)).padding(8)
                        }
                    }
                    .padding(.bottom, 3)
                if library.servers.count > 1, let account = library.account(for: title.artwork) {
                    Text(account.label).font(.caption).foregroundStyle(.secondary)
                }
                if compact {
                    Text(title.name).font(.headline).lineLimit(1)
                    Text(locale.detail(title)).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                } else if onShelf {
                    ShelfCaption(title: title.name, detail: locale.detail(title), detailLines: 1)
                } else {
                    Text(title.name).font(.headline).fixedSize(horizontal: false, vertical: true)
                    if !title.detail.isEmpty {
                        Text(locale.detail(title)).font(.subheadline).foregroundStyle(.primary.opacity(0.75))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }.multilineTextAlignment(.leading).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .contextMenu { FilmActions(film: title.suggested) }
            .accessibilityLabel(title.name)
            .accessibilityValue(locale.detail(title) + (title.finished ? ", " + locale.label("Watched") : ""))
        #endif
    }
}

struct WatchProgress: View {
    let film: Film
    var body: some View {
        if film.hasProgress && film.duration > 0 {
            ProgressView(value: min(1, film.position / film.duration)).progressViewStyle(.linear)
                .tint(.orange).background(.black.opacity(0.6)).accessibilityHidden(true)
        }
    }
}

struct TitleDetail: View {
    @AppStorage("browse.hideSpoilers") private var hideSpoilers = false
    @Environment(\.locale) private var locale
    let title: Catalogue.Title
    let play: (Film) -> Void
    @State private var selectedSeason: Int?
    @Environment(\.dynamicTypeSize) private var type

    private var action: String {
        let film = title.suggested
        let prefix = film.hasProgress ? "Resume" : film.played == true ? "Replay" : "Play"
        return [locale.label(prefix), film.episode, film.hasProgress ? film.position.timestamp : nil].compactMap { $0 }
            .joined(separator: "  ")
    }

    @Environment(Library.self) private var library
    @State private var info: TitleInfo?
    @State private var similar: [String] = []
    @State private var expanded = false

    private func ratingLabel(_ score: LibraryScore) -> String {
        #if os(tvOS)
            let source: String
            switch score.source {
            case .imdb, .tmdb: source = score.source.rawValue
            case .library: source = locale.label("Library")
            case .critics: source = locale.label("Rotten Tomatoes · Critics")
            case .audience: source = locale.label("Rotten Tomatoes · Audience")
            }
            let value = score.value.formatted(.number.precision(.fractionLength(0...1)).locale(locale))
            return source + " " + value + "/" + String(score.scale)
        #else
            return score.label
        #endif
    }

    private var metadata: String {
        var labels = [String]()
        if title.series, let year = info?.year { labels.append(String(year)) }
        if !title.detail.isEmpty { labels.append(locale.detail(title)) }
        if let rating = info?.rating, !rating.isEmpty { labels.append(rating) }
        if let ratings = info?.ratings, !ratings.isEmpty {
            labels.append(contentsOf: ratings.map { ratingLabel($0) })
        } else if let score = LibraryScore.library(info?.score ?? library.discovery.metadata[title.artwork.scopedTitleID]?.rating) {
            labels.append(ratingLabel(score))
        }
        return labels.joined(separator: "  ·  ")
    }

    private var related: [Catalogue.Title] {
        let catalogue = library.catalogue
        let pool = title.series ? catalogue.shows : catalogue.movies
        let owner = library.account(for: title.artwork)
        return similar.compactMap { id in
            pool.first { $0.itemID == id && $0.id != title.id && owner?.owns($0.artwork.id) == true }
        }
    }

    private var bannerImages: [ArtworkKey] {
        let film = title.artwork
        let id = info?.backdrops?.isEmpty == false ? title.itemID : film.backdropID ?? film.seriesID
        var keys = [ArtworkKey]()
        if let id {
            keys.append(ArtworkKey(id, tag: info?.backdrops?.first ?? film.backdropTag, backdrop: true, width: 1440))
        }
        if let id = film.imageID, !(hideSpoilers && film.unwatchedEpisode && film.usesEpisodePoster) {
            keys.append(ArtworkKey(id, tag: film.imageTag, width: 1280))
        }
        return keys
    }

    private var banner: some View {
        VStack(alignment: .leading, spacing: 7) {
            Spacer(minLength: type.isAccessibilitySize ? 100 : 150)
            if let genres = info?.genres, !genres.isEmpty {
                Text(genres.prefix(3).joined(separator: "  ·  ")).font(.subheadline.weight(.semibold))
            }
            HeroTitle(text: title.name)
            if !metadata.isEmpty { Text(metadata).font(.subheadline.weight(.medium)) }
        }
        .padding(.horizontal, 22).padding(.bottom, 22)
        .frame(maxWidth: .infinity, minHeight: 340, alignment: .bottomLeading)
        .background {
            LibraryImage(film: title.artwork, keys: bannerImages, seed: title.id, fitBackdrop: true)
                .overlay {
                    LinearGradient(
                        stops: [
                            .init(color: .black.opacity(0.24), location: 0),
                            .init(color: .clear, location: 0.26),
                            .init(color: .black.opacity(0.65), location: 0.67),
                            .init(color: .black.opacity(0.94), location: 1),
                        ], startPoint: .top, endPoint: .bottom)
                }
        }
        .foregroundStyle(.white)
        #if !os(iOS)
            .clipShape(RoundedRectangle(cornerRadius: 22))
        #endif
    }

    private var actions: some View {
        HStack(spacing: 12) {
            Button {
                play(title.suggested)
            } label: {
                Label(action, systemImage: "play.fill").font(.headline)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity).padding(.vertical, 4)
            }.playbackButtonStyle(prominent: true).controlSize(.large).accessibilityIdentifier("title.play")
                .contextMenu { FilmActions(film: title.suggested) }
            #if !os(tvOS)
                SaveVideo(film: title.suggested)
            #endif
            TitleMenu(title: title)
        }
    }

    @ViewBuilder private var episodeAlerts: some View {
        #if !os(tvOS)
            if let series = title.suggested.seriesID, let account = library.account(for: title.suggested),
                !library.isTemporary(account.id) {
                let followed = library.shelf(for: title.suggested)?.followedShows?[series] != nil
                Button { Task { await library.follow(title.suggested) } } label: {
                    Label(followed ? "Stop Episode Alerts" : "Notify on New Episodes", systemImage: followed ? "bell.fill" : "bell")
                        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .labelStyle(.iconOnly).buttonStyle(.borderless)
                .accessibilityHint("Checks for new episodes during library refresh")
            }
        #endif
    }

    @ViewBuilder private var synopsis: some View {
        if title.series {
            Text(title.suggested.subtitle).font(.headline)
                .fixedSize(horizontal: false, vertical: true)
        }
        let summary = info?.overview ?? (title.series ? "" : title.artwork.overview)
        if !summary.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(summary).lineSpacing(3)
                    .lineLimit(expanded || type.isAccessibilitySize || summary.count < 105 ? nil : 3)
                    .fixedSize(horizontal: false, vertical: true)
                if !type.isAccessibilitySize && summary.count >= 105 {
                    Button(expanded ? "Show Less" : "Read More") { expanded.toggle() }
                        .font(.subheadline.weight(.semibold))
                }
            }
        }
    }

    private let detailInset: CGFloat = 20

    @ViewBuilder private var extras: some View {
        if let people = info?.people, !people.isEmpty {
            Text("Cast & Crew").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            CatalogueRail(inset: detailInset, spacing: 18) {
                ForEach(Array(people.prefix(18).enumerated()), id: \.offset) { _, person in
                    VStack(spacing: 6) {
                        Group {
                            if person.image != nil {
                                LibraryImage(film: title.artwork,
                                    keys: [ArtworkKey(person.id, tag: person.image, width: 240)], seed: person.id,
                                    symbol: "person.fill")
                            } else {
                                Circle().fill(.quaternary).overlay {
                                    Image(systemName: "person.fill").font(.largeTitle).foregroundStyle(.secondary)
                                }
                            }
                        }.aspectRatio(1, contentMode: .fit).clipShape(Circle()).accessibilityHidden(true)
                        ShelfCaption(title: person.name, detail: person.role ?? person.kind ?? "",
                            titleFont: .subheadline.bold(), detailFont: .caption, detailColor: .secondary, alignment: .center)
                    }.multilineTextAlignment(.center).shelfTile(preferred: posterSize * 0.8, spacing: 18)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(person.name)
                        .accessibilityValue(person.role ?? person.kind ?? "")
                }
            }
        }
        if !related.isEmpty {
            Text("More Like This").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            PosterRail(titles: related, inset: detailInset)
        }
    }

    #if os(tvOS)
        private var television: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 40) {
                    TVStage(film: title.suggested, title: title, detail: true, info: info,
                        images: bannerImages, play: play) { EmptyView() }

                    if let season = title.seasons.first(where: { $0.id == (selectedSeason ?? title.startingSeason) })
                        ?? title.seasons.first {
                        VStack(alignment: .leading, spacing: 36) {
                            HStack {
                                if title.seasons.count > 1 {
                                    Menu {
                                        Picker("Season", selection: Binding(
                                            get: { season.id }, set: { selectedSeason = $0 }
                                        )) {
                                            ForEach(title.seasons) { item in Text(locale.season(item)).tag(item.id) }
                                        }
                                    } label: {
                                        HStack {
                                            Text(locale.season(season)).font(.headline)
                                            Image(systemName: "chevron.down").font(.caption).accessibilityHidden(true)
                                        }
                                    }
                                    .playbackButtonStyle()
                                    .accessibilityLabel(locale.season(season))
                                    .accessibilityIdentifier("season.picker")
                                } else {
                                    Text(locale.season(season)).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                                }
                                Spacer()
                                let count = season.episodes.count
                                Text(count == 1 ? locale.label("1 episode") : String(format: locale.label("%lld episodes"), Int64(count)))
                                    .font(.callout).foregroundStyle(.secondary)
                            }
                            TVFilmRail(films: season.episodes, season: true, play: play).id(season.id)
                        }.focusSection()
                    }

                    if let source = library.account(for: title.artwork) {
                        BonusFeatures(film: title.artwork, account: source)
                    }
                    if let people = info?.people, !people.isEmpty {
                        TVShelf(title: "Cast & Crew") {
                            TVRail {
                                ForEach(Array(people.prefix(18).enumerated()), id: \.offset) { _, person in
                                    VStack(spacing: 10) {
                                        LibraryImage(film: title.artwork,
                                            keys: person.image.map { [ArtworkKey(person.id, tag: $0, width: 240)] } ?? [],
                                            seed: person.id, symbol: "person.fill"
                                        ).aspectRatio(1, contentMode: .fit).clipShape(Circle()).padding(.horizontal, 32)
                                        Text(person.name).font(.callout.weight(.semibold)).lineLimit(1)
                                        Text(person.role ?? person.kind ?? "").font(.caption)
                                            .foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    .shelfTile(preferred: posterSize, spacing: TVLayout.gap)
                                    .accessibilityElement(children: .combine).focusable()
                                }
                            }
                        }
                    }
                    if !related.isEmpty {
                        TVShelf(title: "More Like This") { PosterRail(titles: related) }
                    }
                    TVShelf(title: "About") {
                        VStack(alignment: .leading, spacing: 18) {
                            Text(title.name).font(.headline)
                            if !metadata.isEmpty { Text(metadata).font(.callout).foregroundStyle(.secondary) }
                            synopsis
                        }
                        .frame(maxWidth: 1300, alignment: .leading).padding(36)
                        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 24))
                        .focusable()
                    }
                }
                .padding(.horizontal, TVLayout.margin).padding(.bottom, 80)
            }
            .modifier(TVStageScroll())
            .background(Color.black.ignoresSafeArea())
            .scrollIndicators(.hidden)
            .ignoresSafeArea(.container, edges: [.top, .horizontal])
        }
    #endif

    @ViewBuilder private var page: some View {
        #if os(tvOS)
            television
        #else
        ScrollView {
            VStack(spacing: 0) {
                banner
                VStack(alignment: .leading, spacing: 16) {
                    actions
                    synopsis
                    if let season = title.seasons.first(where: { $0.id == (selectedSeason ?? title.startingSeason) })
                        ?? title.seasons.first
                    {
                        Divider()
                        HStack {
                            if title.seasons.count > 1 {
                                Menu {
                                    Picker(
                                        "Season", selection: Binding(get: { season.id }, set: { selectedSeason = $0 })
                                    ) {
                                        ForEach(title.seasons) { item in Text(locale.season(item)).tag(item.id) }
                                    }
                                } label: {
                                    HStack {
                                        Text(locale.season(season)).font(.title3.bold())
                                        Image(systemName: "chevron.up.chevron.down").font(.subheadline)
                                    }.frame(minHeight: 44)
                                }.accessibilityIdentifier("season.picker")
                            } else {
                                Text(locale.season(season)).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                            }
                            Spacer()
                            let count = season.episodes.count
                            Text(count == 1 ? locale.label("1 episode") : String(format: locale.label("%lld episodes"), Int64(count)))
                                .font(.subheadline).foregroundStyle(.primary.opacity(0.75))
                            episodeAlerts
                        }
                        LazyVStack(alignment: .leading, spacing: 16) {
                            ForEach(season.episodes) { episode in
                                HStack(alignment: .center, spacing: 8) {
                                    EpisodeRow(film: episode, play: play)
                                    SaveVideo(film: episode, compact: true)
                                }
                                Divider()
                            }
                        }
                    }
                    extras
                    if let source = library.account(for: title.artwork) {
                        BonusFeatures(film: title.artwork, account: source)
                    }
                }.padding(detailInset)
            }.frame(maxWidth: 1000, alignment: .leading).frame(maxWidth: .infinity)
        }
        #endif
    }

    var body: some View {
        page
        .task(id: title.id) {
            guard let account = library.account(for: title.artwork), title.artwork.id.hasPrefix(account.id.uuidString + "/")
            else { return }
            if account.source == .plex {
                let details = try? await PlexServer(account).titleInfo(title.itemID)
                if !Task.isCancelled { info = details; similar = [] }
                return
            }
            let client = Jellyfin(account, metadataLanguage: library.presentation.language)
            async let matches = try? client.similar(to: title.itemID)
            let details = try? await client.titleInfo(title.itemID)
            guard !Task.isCancelled else { return }
            info = details
            let ids = await matches
            if !Task.isCancelled { similar = ids ?? [] }
        }
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .ignoresSafeArea(edges: .top)
        #elseif os(macOS)
            .navigationTitle(title.name)
        #endif
    }
}

private struct BonusFeatures: View {
    @Environment(Library.self) private var library
    @Environment(Playback.self) private var playback
    let film: Film
    let account: Account
    @State private var extras = [Jellyfin.Extra]()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if library.account(for: film) == account {
                ForEach(Jellyfin.Extra.Kind.allCases, id: \.self) { kind in
                    let videos = extras.filter { $0.kind == kind }
                    if !videos.isEmpty {
                        Text(LocalizedStringKey(kind.rawValue)).font(.headline)
                        ForEach(videos) { video in
                            Button {
                                guard library.account(for: film) == account else { return }
                                playback.play(.film(video.film, account))
                            } label: { Label(video.film.title, systemImage: "play.rectangle") }
                        }
                    }
                }
            }
        }
        .task(id: film.scopedTitleID) {
            extras = []
            guard account.source != .plex else { return }
            do {
                let items = try await Jellyfin(account).extras(for: film)
                if !Task.isCancelled { extras = items }
            } catch PlaybackIssue.rejected {
                library.requestLogin(for: account)
            } catch { /* Optional endpoint on older servers. */ }
        }
    }
}

#if !os(tvOS)
private struct DownloadPrompt: ViewModifier {
    @Environment(Library.self) private var library
    let film: Film
    @Binding var confirming: Bool
    @Binding var download: Bool

    func body(content: Content) -> some View {
        content
            .confirmOriginalDownload(film, showing: $confirming) {
                library.download(film)
                download = true
            }
            .sheet(isPresented: $download) {
                NavigationStack {
                    Form {
                        Section {
                            DownloadControls(film: film, grouped: true) { download = false }
                        } header: {
                            Text(verbatim: film.isEpisode ? film.subtitle : film.name).textCase(nil)
                        }
                    }
                    .formStyle(.grouped)
                    .navigationTitle("Downloads")
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { download = false } }
                    }
                }
                #if os(macOS)
                    .frame(minWidth: 450, minHeight: 260)
                #else
                    .presentationDetents([.medium, .large])
                #endif
            }
    }
}

private struct SaveVideo: View {
    @Environment(Library.self) private var library
    @State private var confirming = false
    @State private var download = false
    let film: Film
    var compact = false

    private var state: (LocalizedStringKey, String) {
        if let received = library.received[film.id] {
            if let copy, received >= copy.bytes { return ("Verifying…", "clock") }
            return ("Downloading", "arrow.down.to.line.circle")
        }
        if let copy {
            if library.isAvailable(copy) { return ("Available Offline", "checkmark.circle.fill") }
            if copy.digest == nil { return ("Paused", "pause.circle") }
            return ("Unavailable on this device", "exclamationmark.triangle")
        }
        if library.downloadErrors[film.id] != nil { return ("Download Options", "exclamationmark.triangle") }
        return ("Download Original", "arrow.down.circle")
    }

    private var copy: OfflineCopy? { library.shelf(for: film)?.downloads?[film.itemID] }

    var body: some View {
        if let account = library.account(for: film), account.source == .jellyfin, !library.isTemporary(account.id) {
            let (label, symbol) = state
            let button = Button {
                if copy == nil && library.received[film.id] == nil && library.downloadErrors[film.id] == nil {
                    confirming = true
                } else {
                    download = true
                }
            } label: {
                Label(label, systemImage: symbol)
                    .labelStyle(.iconOnly).font(.title3)
                    .frame(minWidth: compact ? 44 : 26, minHeight: compact ? 44 : 26)
                    .contentShape(Rectangle())
            }
            Group {
                if compact {
                    button.buttonStyle(.borderless)
                } else {
                    button.buttonBorderShape(.circle).playbackButtonStyle().controlSize(.large)
                }
            }
            .help(Text(label))
            .accessibilityValue(Text(verbatim: film.isEpisode ? film.subtitle : film.name))
            .accessibilityIdentifier(compact ? "episode.save" : "title.save")
            .modifier(DownloadPrompt(film: film, confirming: $confirming, download: $download))
        }
    }
}
#endif

#endif
struct TitleMenu: View {
    let title: Catalogue.Title

    var body: some View {
        Label("More", systemImage: "ellipsis")
            .labelStyle(.iconOnly)
            .font(.headline)
            .frame(minWidth: 26, minHeight: 26)
            .modifier(TitleOptions(film: title.suggested, title: title))
    }
}

/// Keep presentation state on the detail page or episode row. A menu's contents
/// are discarded as soon as the viewer picks an action.
struct TitleOptions: ViewModifier {
    #if KATER_IOS15
    @EnvironmentObject private var library: Library
    #else
    @Environment(Library.self) private var library
    #endif
    @State private var showing = false
    @State private var changing: Catalogue.Title?
    @State private var query = ""
    @State private var saveFailed = false
    #if !os(tvOS)
        @State private var confirming = false
        @State private var download = false
    #endif
    let film: Film
    var title: Catalogue.Title?

    private var potentialMatches: [Catalogue.Title] {
        let term = query.searchKey
        let all = film.isEpisode ? library.catalogue.shows : library.catalogue.movies
        return all.filter { candidate in
            candidate.id != changing?.id && (term.isEmpty || candidate.name.searchKey.contains(term))
        }
    }

    @ViewBuilder private var mediaActions: some View {
        #if !os(tvOS) && !KATER_IOS15
            if let source = library.account(for: film), source.source == .jellyfin,
                !library.isTemporary(source.id) {
                let copy = library.shelf(for: film)?.downloads?[film.itemID]
                if copy != nil || library.received[film.id] != nil || library.downloadErrors[film.id] != nil {
                    let ready = copy.map { library.isAvailable($0) } == true
                    Button { download = true } label: {
                        Label("Download Options", systemImage: ready ? "checkmark.circle" : "arrow.down.circle")
                        if ready { Text("Available Offline") }
                        else if copy?.digest != nil { Text("Unavailable on this device") }
                        else if library.received[film.id] != nil { Text("Downloading") }
                        else if copy != nil { Text("Paused") }
                    }
                    .accessibilityIdentifier("title.download")
                } else {
                    Button { confirming = true } label: {
                        Label("Download Original", systemImage: "arrow.down.circle")
                    }.accessibilityIdentifier("download.original")
                }
            }
        #endif
        Button { showing = true } label: {
            Label("Sources & Versions", systemImage: "square.stack")
        }.accessibilityIdentifier("title.versions")
    }

    func body(content: Content) -> some View {
        Group {
            if let title {
                Menu {
                    #if KATER_IOS15
                    FilmActions(film: film)
                    #else
                    let saved = library.isSaved(title)
                    Button {
                        Task {
                            do { try await library.toggleSaved(title) } catch { saveFailed = true }
                        }
                    } label: {
                        Label(saved ? "Remove from Watchlist" : "Add to Watchlist", systemImage: saved ? "checkmark" : "plus")
                    }
                    .disabled(library.saving.contains(title.id))
                    .accessibilityHint("Updates Jellyfin favourites")
                    .accessibilityIdentifier("title.watchlist")
                    SaveForLaterButton(film: film)
                    #endif
                    if film.isEpisode {
                        Section { mediaActions } header: { Text(verbatim: film.subtitle) }
                    } else {
                        mediaActions
                    }
                } label: { content }
                #if KATER_IOS15
                .buttonStyle(.borderless)
                .frame(minWidth: 44, minHeight: 44)
                #else
                #if !os(tvOS)
                    .menuStyle(.button).menuIndicator(.hidden)
                #endif
                .buttonBorderShape(.circle).playbackButtonStyle().controlSize(.large)
                #endif
                .accessibilityLabel("More")
                .accessibilityValue(Text(verbatim: film.isEpisode ? film.subtitle : film.name))
                .accessibilityIdentifier("title.more")
            } else {
                content.contextMenu {
                    Section { mediaActions } header: { Text(verbatim: film.subtitle) }
                    FilmActions(film: film)
                }
            }
        }
        .alert("Couldn’t update your Jellyfin favourites", isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        }
        #if !os(tvOS) && !KATER_IOS15
            .modifier(DownloadPrompt(film: film, confirming: $confirming, download: $download))
        #endif
        .sheet(isPresented: $showing) {
            NavigationStack {
                List {
                    ForEach(library.matches.versions(of: film)) { film in
                        if let account = library.account(for: film), let copy = library.catalogue.title(for: film) {
                            Section {
                                FileChoices(film: film, original: self.film, account: account) { showing = false }
                                if library.visibleServers.count > 1 {
                                    Menu {
                                        Button("Keep Separate") { library.correct(copy, as: .separate) }
                                        Button("Match to Another Title…") { query = copy.name; changing = copy }
                                        Button("Restore Automatic Match") { library.correct(copy, as: nil) }
                                    } label: {
                                        Label("Match Title", systemImage: "link")
                                    }
                                }
                            } header: {
                                Label(account.label, systemImage: "server.rack").textCase(nil)
                            }
                        }
                    }
                }
                .navigationTitle("Sources & Versions")
                #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                #endif
                #if !os(tvOS)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { showing = false } }
                    }
                #endif
            }
            #if os(macOS)
                .frame(minWidth: 480, idealWidth: 560, minHeight: 380, idealHeight: 540)
            #elseif os(iOS) && !KATER_IOS15
                .presentationDetents([.medium, .large])
            #endif
            .sheet(item: $changing) { copy in matchPicker(copy) }
        }
    }

    private func matchPicker(_ copy: Catalogue.Title) -> some View {
        NavigationStack {
            let matches = potentialMatches
            List {
                #if os(tvOS)
                    Button("Cancel") { changing = nil }
                #endif
                ForEach(matches) { candidate in
                    Button {
                        library.link(copy, to: candidate)
                        changing = nil
                    } label: {
                        VStack(alignment: .leading) {
                            Text(candidate.name)
                            Text([candidate.year.map(String.init), library.account(for: candidate.artwork)?.label]
                                .compactMap { $0 }.joined(separator: " · ")).font(.caption)
                        }
                    }
                }
            }
            .overlay {
                if matches.isEmpty {
                    #if KATER_IOS15
                    VStack(spacing: 12) {
                        Label("No matching titles", systemImage: "magnifyingglass")
                        Text("Try a different title or check the connected libraries.")
                        if !query.isEmpty { Button("Clear Search") { query = "" } }
                    }.padding()
                    #else
                    ContentUnavailableView {
                        Label("No matching titles", systemImage: "magnifyingglass")
                    } description: {
                        Text("Try a different title or check the connected libraries.")
                    } actions: {
                        if !query.isEmpty { Button("Clear Search") { query = "" } }
                    }
                    #endif
                }
            }
            .searchable(text: $query, prompt: "Find the correct title")
            .navigationTitle("Match Title")
            #if !os(tvOS)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { changing = nil } } }
            #endif
        }
        #if os(macOS)
            .frame(minWidth: 450, minHeight: 450)
        #endif
    }
}

private struct FileChoices: View {
    #if KATER_IOS15
    @EnvironmentObject private var library: Library
    #else
    @Environment(Library.self) private var library
    #endif
    @Environment(\.locale) private var locale
    #if KATER_IOS15
    @EnvironmentObject private var playback: Playback
    #else
    @Environment(Playback.self) private var playback
    #endif
    let film: Film
    let original: Film
    let account: Account
    let close: () -> Void
    @State private var choosing: PlaybackVersion?
    @State private var versions: [PlaybackVersion]?
    @State private var problem: PlaybackIssue?
    @State private var retry = 0

    private func start(_ file: PlayableFile, at seconds: Double?) {
        guard library.account(for: file.film) == account, file.version.route != nil else { return }
        close()
        playback.play(.film(file.film, account), at: seconds, versionID: file.version.id)
    }

    @ViewBuilder private func options(_ version: PlaybackVersion) -> some View {
        let file = PlayableFile(film: film, version: version)
        let position = original.position
        let confirmed = library.shelf(for: film)?.selectedVersions?[film.itemID]
        let sameFile = film.id == original.id && (confirmed == version.id || (confirmed == nil && versions?.count == 1))
        Button {
            if position > 0 && !sameFile {
                choosing = version
            } else {
                start(file, at: nil)
            }
        } label: { fileLabel(version, selected: confirmed == version.id) }
        .confirmationDialog("Choose Position", isPresented: Binding(
            get: { choosing?.id == version.id },
            set: { if !$0 { choosing = nil } }
        ), titleVisibility: .visible) {
            Button("Start Over") { start(file, at: 0) }
            if let duration = version.duration, duration > position {
                Button("Carry Position · \(position.timestamp)") { start(file, at: position) }
            }
            if film.id != original.id, film.position > 0 {
                Button("Resume This Source · \(film.position.timestamp)") { start(file, at: nil) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text(verbatim: version.name ?? film.name) }
    }

    private func fileLabel(_ version: PlaybackVersion, selected: Bool) -> some View {
        let title = version.name?.isEmpty == false ? version.name : nil
        let formats = [version.videoLabel, version.container.uppercased(), version.duration?.timestamp]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        let tracks = version.audio.prefix(3).map { track in
            let language = track.Language.map { locale.localizedString(forLanguageCode: $0) ?? $0.uppercased() }
            return [language, track.Codec?.uppercased()].compactMap { $0 }.joined(separator: " ")
        }.filter { !$0.isEmpty }
        return HStack(spacing: 12) {
            Image(systemName: version.route == nil ? "exclamationmark.circle" : selected ? "checkmark.circle.fill" : "play.circle.fill")
                .font(.title2).foregroundStyle(.tint).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                if let title { Text(verbatim: title).font(.headline) }
                if !formats.isEmpty { Text(formats).font(title == nil ? .headline : .subheadline) }
                if !tracks.isEmpty { Text(tracks.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary) }
                if let route = version.route { Text(route.descriptionKey).font(.subheadline) }
                if let reason = version.explanation {
                    Text(LocalizedStringKey(reason)).font(.caption).foregroundStyle(.secondary)
                } else if version.route == nil {
                    Text("Unavailable with current settings").font(.caption)
                }
            }
        }
        .multilineTextAlignment(.leading).frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .padding(.vertical, 6).contentShape(Rectangle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            #if !os(tvOS)
                let canSave = account.source == .jellyfin && !library.isTemporary(account.id)
                let hasCopy = library.shelf(for: film)?.downloads?[film.itemID] != nil
            #endif
            if let versions {
                if versions.isEmpty { Text("No versions available") }
                ForEach(versions) { version in
                    if version.id != versions.first?.id { Divider() }
                    options(version).disabled(version.route == nil)
                        #if !os(tvOS)
                            .buttonStyle(.plain)
                        #endif
                    #if !os(tvOS)
                        if canSave, version.id == film.itemID, version.route == .direct || hasCopy {
                            DownloadControls(film: film, started: close)
                        }
                    #endif
                }
            } else if let problem {
                Label(LocalizedStringKey(problem.localizedDescription), systemImage: "exclamationmark.triangle")
                    .font(.subheadline)
                Button("Retry") { retry += 1 }
            } else {
                ProgressView("Checking versions…")
            }
            #if !os(tvOS)
                // Keep a saved file reachable even if the server is offline or the original disappeared.
                if canSave, hasCopy, versions?.contains(where: { $0.id == film.itemID }) != true {
                    DownloadControls(film: film, started: close)
                }
            #endif
        }
        .task(id: film.id + "/" + String(retry)) {
            versions = nil
            problem = nil
            do {
                let ticket = try await Jellyfin(account).prepare(film, policy: ViewingPreferences.policy,
                    maxBitrate: ViewingPreferences.maxBitrate, preferredSource: library.shelf(for: film)?.selectedVersions?[film.itemID],
                    enableMPV: ViewingPreferences.enableMPV)
                guard !Task.isCancelled, library.account(for: film) == account else { return }
                versions = ticket.versions
            } catch let choice as VersionChoiceRequired {
                if !Task.isCancelled { versions = choice.versions }
            } catch {
                guard !Task.isCancelled else { return }
                let issue = error as? PlaybackIssue ?? .offline
                if issue == .rejected { library.requestLogin(for: account) }
                problem = issue
            }
        }
    }
}

#if !KATER_IOS15
private struct EpisodeRow: View {
    @Environment(\.locale) private var locale
    let film: Film
    let play: (Film) -> Void
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        Button {
            play(film)
        } label: {
            let layout =
                type.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                : AnyLayout(HStackLayout(spacing: 14))
            layout {
                Artwork(film: film, still: true)
                    .aspectRatio(16.0 / 9, contentMode: .fit).frame(maxWidth: posterSize)
                    .overlay(alignment: .bottom) { WatchProgress(film: film) }
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 5) {
                        if film.played == true { Image(systemName: "checkmark.circle.fill") }
                        Text([film.episode, locale.runningTime(film)].compactMap { $0 }.joined(separator: " · "))
                    }.font(.subheadline).foregroundStyle(.primary.opacity(0.75))
                    Text(film.title).font(.headline).fixedSize(horizontal: false, vertical: true)
                    if !film.overview.isEmpty {
                        Text(film.overview).spoiler(for: film).font(.subheadline).lineLimit(type.isAccessibilitySize ? nil : 3)
                            .foregroundStyle(.primary.opacity(0.75))
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.multilineTextAlignment(.leading).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .modifier(TitleOptions(film: film))
            .accessibilityLabel(film.subtitle)
            .accessibilityValue(
                film.hasProgress ? "Resume at \(film.position.timestamp)" : film.played == true ? "Replay" : "Play"
            )
            .accessibilityIdentifier("episode." + (film.episode ?? film.itemID))
    }
}
#endif
