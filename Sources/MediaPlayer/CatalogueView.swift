import MediaCore
import SwiftUI

struct TitleRoute: Hashable {
    let id: String
}

#if os(tvOS)
    private let posterSize: CGFloat = 260
    private let posterGap: CGFloat = 40
#else
    private let posterSize: CGFloat = 138
    private let posterGap: CGFloat = 16
#endif

struct LibraryGrid: View {
    @Environment(Library.self) private var library
    @Environment(\.dynamicTypeSize) private var type
    @State private var shows: Bool?
    @State private var newest = false
    @State private var hideWatched = false
    @State private var collections: [Jellyfin.Collection] = []
    @State private var folder = ""
    @State private var loadedFolder = ""
    @State private var members: Set<String>?
    @State private var failed = false

    private var catalogue: Catalogue {
        guard let members else { return library.catalogue }
        return Catalogue(
            library.films.filter { members.contains($0.itemID) },
            resumeIDs: library.shelves[.jellyfin]?.resumeIDs ?? [])
    }

    var body: some View {
        let index = catalogue
        let isTV = shows ?? index.movies.isEmpty
        let titles = sorted(isTV ? index.shows : index.movies)
        let active = collections.first { $0.id == folder }
        VStack(alignment: .leading, spacing: 18) {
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
                if collections.count > 1 {
                    Menu {
                        Picker("Jellyfin library", selection: $folder) {
                            Text("All Libraries").tag("")
                            ForEach(collections) { item in Text(item.name).tag(item.id) }
                        }
                    } label: {
                        Label(active?.name ?? "All Libraries", systemImage: "books.vertical")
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
                        Text("\(count) \(noun)").font(.subheadline).monospacedDigit()
                            .foregroundStyle(.primary.opacity(0.75)).fixedSize(horizontal: false, vertical: true)
                    }
                    Menu {
                        Picker("Sort by", selection: $newest) {
                            Text("Title").tag(false)
                            Text("Release year").tag(true)
                        }
                        Toggle("Hide watched", isOn: $hideWatched)
                    } label: {
                        Label(
                            "Sort and Filter",
                            systemImage: hideWatched || newest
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
                        hideWatched ? "Try turning off Hide watched." : "Try another library or category."))
            } else {
                PosterGrid(titles: titles)
            }
        }
        .task {
            guard let account = library.accounts[.jellyfin], collections.isEmpty else { return }
            if let views = try? await Jellyfin(account).collections(), !Task.isCancelled {
                collections = views
            }
        }
        .task(id: folder) {
            if folder == loadedFolder && !failed { return }
            members = nil
            shows = nil
            loadedFolder = ""
            failed = false
            guard let active, let account = library.accounts[.jellyfin] else { return }
            do {
                let ids = try await Jellyfin(account).members(of: active)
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
        let items = hideWatched ? titles.filter { !$0.finished } : titles
        return newest ? items.sorted { ($0.year ?? 0) > ($1.year ?? 0) } : items
    }
}

struct PosterRail: View {
    let titles: [Catalogue.Title]
    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: posterGap) {
                ForEach(titles) { title in
                    PosterLink(title: title).frame(width: posterSize)
                }
            }.scrollTargetLayout()
        }.scrollIndicators(.hidden).scrollTargetBehavior(.viewAligned).scrollClipDisabled()
    }
}

struct PosterGrid: View {
    let titles: [Catalogue.Title]
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        let width = type.isAccessibilitySize ? posterSize * 1.7 : posterSize
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: width), spacing: posterGap, alignment: .top)],
            alignment: .leading, spacing: posterGap + 8
        ) {
            ForEach(titles) { title in PosterLink(title: title) }
        }
    }
}

private struct PosterLink: View {
    let title: Catalogue.Title
    var body: some View {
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
                Text(title.name).font(.headline).fixedSize(horizontal: false, vertical: true)
                if !title.detail.isEmpty {
                    Text(title.detail).font(.subheadline).foregroundStyle(.primary.opacity(0.75))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }.multilineTextAlignment(.leading).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityLabel(title.name)
            .accessibilityValue(title.detail + (title.finished ? ", watched" : ""))
    }
}

private struct WatchProgress: View {
    let film: Film
    var body: some View {
        if film.hasProgress && film.duration > 0 {
            ProgressView(value: min(1, film.position / film.duration)).progressViewStyle(.linear)
                .tint(.orange).background(.black.opacity(0.6)).accessibilityHidden(true)
        }
    }
}

struct TitleDetail: View {
    let title: Catalogue.Title
    let play: (Film) -> Void
    @State private var selectedSeason: Int?
    @Environment(\.dynamicTypeSize) private var type

    private var action: String {
        let film = title.suggested
        let prefix = film.hasProgress ? "Resume" : film.played == true ? "Replay" : "Play"
        return [prefix, film.episode, film.hasProgress ? film.position.timestamp : nil].compactMap { $0 }
            .joined(separator: "  ")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                let layout =
                    type.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
                    : AnyLayout(HStackLayout(spacing: 18))
                layout {
                    Artwork(film: title.artwork).aspectRatio(2.0 / 3, contentMode: .fit)
                        .frame(maxWidth: posterSize).clipShape(RoundedRectangle(cornerRadius: 14))
                        .shadow(color: .black.opacity(0.18), radius: 10, y: 5)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(title.name).font(.title.bold()).accessibilityAddTraits(.isHeader)
                        if !title.detail.isEmpty { Text(title.detail).foregroundStyle(.primary.opacity(0.75)) }
                        if title.series {
                            Text(title.suggested.title).font(.subheadline.weight(.medium))
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.fixedSize(horizontal: false, vertical: true)
                Button {
                    play(title.suggested)
                } label: {
                    Label(action, systemImage: "play.fill").font(.headline)
                        .frame(maxWidth: .infinity).padding(.vertical, 4)
                }.buttonStyle(.glassProminent).controlSize(.large).accessibilityIdentifier("title.play")
                if !title.series && !title.artwork.overview.isEmpty {
                    Text(title.artwork.overview).lineSpacing(4)
                        #if !os(tvOS)
                            .textSelection(.enabled)
                        #endif
                }
                if let season = title.seasons.first(where: { $0.id == (selectedSeason ?? title.startingSeason) })
                    ?? title.seasons.first
                {
                    Divider()
                    HStack {
                        if title.seasons.count > 1 {
                            Menu {
                                Picker("Season", selection: Binding(get: { season.id }, set: { selectedSeason = $0 })) {
                                    ForEach(title.seasons) { item in Text(item.name).tag(item.id) }
                                }
                            } label: {
                                HStack {
                                    Text(season.name).font(.title3.bold())
                                    Image(systemName: "chevron.up.chevron.down").font(.subheadline)
                                }.frame(minHeight: 44)
                            }.accessibilityIdentifier("season.picker")
                        } else {
                            Text(season.name).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                        }
                        Spacer()
                        let count = season.episodes.count
                        Text(count == 1 ? "1 episode" : "\(count) episodes")
                            .font(.subheadline).foregroundStyle(.primary.opacity(0.75))
                    }
                    LazyVStack(alignment: .leading, spacing: 16) {
                        ForEach(season.episodes) { episode in
                            EpisodeRow(film: episode, play: play)
                            Divider()
                        }
                    }
                }
            }.padding(20).frame(maxWidth: 940, alignment: .leading).frame(maxWidth: .infinity)
        }
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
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
            .accessibilityLabel(film.subtitle)
            .accessibilityValue(
                film.hasProgress ? "Resume at \(film.position.timestamp)" : film.played == true ? "Replay" : "Play"
            )
            .accessibilityIdentifier("episode." + (film.episode ?? film.itemID))
    }
}
