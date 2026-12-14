import MediaCore
import SwiftUI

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
    @State private var shows: Bool?
    @State private var newest = false
    @State private var filter = LibraryFilter()
    private var collections: [Jellyfin.Collection] { library.folders + library.boxSets }
    init(initialFolder: String = "") { _folder = State(initialValue: initialFolder) }
    @State private var folder = ""
    @State private var loadedFolder = ""
    @State private var members: Set<String>?
    @State private var failed = false

    private var catalogue: Catalogue {
        guard let members else { return library.catalogue }
        return Catalogue(
            library.films.filter { members.contains($0.itemID) || members.contains($0.titleItemID) },
            resumeIDs: library.shelves[.jellyfin]?.resumeIDs ?? [])
    }

    var body: some View {
        let index = catalogue
        let isTV = shows ?? index.movies.isEmpty
        let titles = sorted(isTV ? index.shows : index.movies)
        let active = collections.first { $0.id == folder }
        #if os(tvOS)
            let gap: CGFloat = 40
        #else
            let gap: CGFloat = 18
        #endif
        VStack(alignment: .leading, spacing: gap) {
            Picker("Library", selection: Binding(get: { isTV }, set: { shows = $0 })) {
                Text("Movies").tag(false)
                Text("TV Shows").tag(true)
            }
            .pickerStyle(.segmented).labelsHidden()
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
            if failed {
                ContentUnavailableView {
                    Label("Couldn’t open this library", systemImage: "books.vertical")
                } actions: {
                    Button("Show All Libraries") { folder = "" }
                }
            } else if active != nil && members == nil {
                ProgressView().frame(maxWidth: .infinity)
            } else if titles.isEmpty {
                ContentUnavailableView(
                    isTV ? "No TV shows" : "No movies", systemImage: isTV ? "tv" : "film",
                    description: Text(
                        filter != LibraryFilter() ? "Try clearing the filters." : "Try another library or category."))
            } else {
                PosterGrid(titles: titles)
            }
        }
        .task(id: folder) {
            if folder == loadedFolder && !failed { return }
            members = nil
            shows = nil
            loadedFolder = ""
            failed = false
            guard let active else { return }
            members = library.shelves[.jellyfin]?.membership?[active.id]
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

    private func sorted(_ titles: [Catalogue.Title]) -> [Catalogue.Title] {
        let items =
            filter == LibraryFilter()
            ? titles
            : titles.filter {
                filter.includes($0, metadata: library.discovery.metadata[$0.itemID])
            }
        return newest
            ? items.sorted {
                (library.discovery.metadata[$0.itemID]?.year ?? $0.year ?? 0)
                    > (library.discovery.metadata[$1.itemID]?.year ?? $1.year ?? 0)
            } : items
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
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: spacing) {
                content()
            }.scrollTargetLayout()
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

    var body: some View {
        CatalogueRail(inset: inset, spacing: posterGap) {
            ForEach(titles) { title in
                PosterLink(title: title, onShelf: true).shelfTile(preferred: posterSize, spacing: posterGap)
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
                        guard let art = library.artwork, titles.indices.contains(index + 4) else { return }
                        try? await Task.sleep(for: .milliseconds(150))
                        guard !Task.isCancelled else { return }
                        _ = await art.image(ArtworkKey.images(for: titles[index + 4].artwork))
                    }
            }
        }
    }
}

private struct PosterLink: View {
    @Environment(\.locale) private var locale
    let title: Catalogue.Title
    var onShelf = false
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
                if onShelf {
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
            .accessibilityValue(locale.detail(title) + (title.finished ? ", watched" : ""))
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
    @State private var saveFailed = false

    private var metadata: String {
        var labels = [String]()
        if title.series, let year = info?.year { labels.append(String(year)) }
        if !title.detail.isEmpty { labels.append(locale.detail(title)) }
        if let rating = info?.rating, !rating.isEmpty { labels.append(rating) }
        if let score = info?.score, score > 0 {
            labels.append("★ " + score.formatted(.number.precision(.fractionLength(1))) + "/10")
        }
        return labels.joined(separator: "  ·  ")
    }

    private var related: [Catalogue.Title] {
        let catalogue = library.catalogue
        let pool = title.series ? catalogue.shows : catalogue.movies
        return similar.compactMap { id in pool.first { $0.itemID == id && $0.id != title.id } }
    }

    private var bannerImages: [ArtworkKey] {
        let film = title.artwork
        let id = info?.backdrops?.isEmpty == false ? title.itemID : film.backdropID ?? film.seriesID
        var keys = [ArtworkKey]()
        if let id {
            keys.append(ArtworkKey(id, tag: info?.backdrops?.first ?? film.backdropTag, backdrop: true, width: 1440))
        }
        if let id = film.imageID { keys.append(ArtworkKey(id, tag: film.imageTag, width: 1280)) }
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
            LibraryImage(keys: bannerImages, seed: title.id, fitBackdrop: true)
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
        let saved = library.shelves[.jellyfin]?.savedTitles?.contains(title.itemID) == true
        return HStack(spacing: 12) {
            Button {
                play(title.suggested)
            } label: {
                Label(action, systemImage: "play.fill").font(.headline)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity).padding(.vertical, 4)
            }.buttonStyle(.glassProminent).controlSize(.large).accessibilityIdentifier("title.play")
                .contextMenu { FilmActions(film: title.suggested) }
            Button {
                Task {
                    do { try await library.toggleSaved(title) } catch { saveFailed = true }
                }
            } label: {
                Image(systemName: saved ? "checkmark" : "plus")
                    .font(.headline).frame(minWidth: 26, minHeight: 26)
                    .contentTransition(.symbolEffect(.replace))
            }.buttonStyle(.glass).controlSize(.large)
                .disabled(library.saving.contains(title.id))
                .accessibilityLabel(saved ? "Remove from Watchlist" : "Add to Watchlist")
                .accessibilityHint("Updates Jellyfin favourites")
                .accessibilityIdentifier("title.watchlist")
        }
        .alert("Couldn’t update your Jellyfin favourites", isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        }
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
                                LibraryImage(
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
                VStack(alignment: .leading, spacing: 48) {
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
                                    .buttonStyle(.glass)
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

                    if let people = info?.people, !people.isEmpty {
                        TVShelf(title: "Cast & Crew") {
                            TVRail {
                                ForEach(Array(people.prefix(18).enumerated()), id: \.offset) { _, person in
                                    VStack(spacing: 10) {
                                        LibraryImage(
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
                            Text(title.name).font(.title3.bold())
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
                        }
                        LazyVStack(alignment: .leading, spacing: 16) {
                            ForEach(season.episodes) { episode in
                                EpisodeRow(film: episode, play: play)
                                Divider()
                            }
                        }
                    }
                    extras
                }.padding(detailInset)
            }.frame(maxWidth: 1000, alignment: .leading).frame(maxWidth: .infinity)
        }
        #endif
    }

    var body: some View {
        page
        .task(id: title.id) {
            guard let account = library.accounts[.jellyfin], title.artwork.id.hasPrefix(account.id.uuidString + "/")
            else { return }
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

private struct EpisodeRow: View {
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
                        Text([film.episode, film.runningTime].compactMap { $0 }.joined(separator: " · "))
                    }.font(.subheadline).foregroundStyle(.primary.opacity(0.75))
                    Text(film.title).font(.headline).fixedSize(horizontal: false, vertical: true)
                    if !film.overview.isEmpty {
                        Text(film.overview).font(.subheadline).lineLimit(type.isAccessibilitySize ? nil : 3)
                            .foregroundStyle(.primary.opacity(0.75))
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.multilineTextAlignment(.leading).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .contextMenu { FilmActions(film: film) }
            .accessibilityLabel(film.subtitle)
            .accessibilityValue(
                film.hasProgress ? "Resume at \(film.position.timestamp)" : film.played == true ? "Replay" : "Play"
            )
            .accessibilityIdentifier("episode." + (film.episode ?? film.itemID))
    }
}
