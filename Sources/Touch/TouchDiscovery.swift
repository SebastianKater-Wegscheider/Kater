// SPDX-License-Identifier: MPL-2.0
import MediaCore
import SwiftUI

struct TouchServerFolder: View {
    @EnvironmentObject private var library: Library
    let folder: MediaCollection
    @State private var members: Set<String>?
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        Group {
            if let members {
                let index = Catalogue(library.films.filter { members.contains($0.id) || members.contains($0.scopedTitleID) },
                                      resumeIDs: library.resumeIDs)
                TouchCollection(titles: index.movies + index.shows)
            } else if failed {
                Text("Source unavailable")
                Button("Retry") { attempt += 1 }
            } else { ProgressView() }
        }
        .navigationTitle(folder.name)
        .task(id: attempt) {
            failed = false
            members = library.cachedMembers(folder)
            do {
                let updated = try await library.members(of: folder)
                if !Task.isCancelled { members = updated }
            } catch { if !Task.isCancelled { failed = true } }
        }
    }
}

struct TouchCatalogue: View {
    @EnvironmentObject private var library: Library
    let series: Bool
    @State private var filter = LibraryFilter()
    @State private var source: UUID?
    @State private var newest = false
    @State private var query = ""
    @State private var surprise: Film?
    @State private var pick = SurpriseFilter()
    @State private var empty = false

    var body: some View {
        let results = library.compactTitles(series: series, filter: filter, source: source,
                                            newest: newest, query: query)
        List {
            Section {
                DisclosureGroup("Filters") { filters }.accessibilityIdentifier("touch.filters")
                NavigationLink("Collections") {
                    CollectionList(series: series, rule: filter, source: source)
                }
                DisclosureGroup("Surprise Me") {
                    Toggle("Unwatched", isOn: $pick.unwatched)
                    Picker("Maximum duration", selection: $pick.minutes) {
                        Text("Unlimited").tag(0)
                        ForEach([30, 60, 90, 120, 150], id: \.self) { Text("\($0) min").tag($0) }
                    }
                    Button("Surprise Me") {
                        surprise = pick.pick(from: results.map(\.suggested), metadata: library.discovery.metadata,
                                             excluding: surprise?.id)
                        empty = surprise == nil
                    }
                    if let surprise { TouchFilmLink(film: surprise) }
                    if empty { Text("No matching titles") }
                }
            }
            if results.isEmpty { Text("No matching titles") }
            if !query.isEmpty || source != nil || filter != LibraryFilter() || newest {
                Button("Clear filters") {
                    query = ""
                    source = nil
                    filter = LibraryFilter()
                    newest = false
                }
            }
            ForEach(results) { TouchFilmLink(film: $0.suggested) }
        }
        .navigationTitle(series ? "Series" : "Movies")
        .searchable(text: $query)
        .onChange(of: results.map(\.id)) { _ in surprise = nil; empty = false }
        .onChange(of: library.visibleServers.map(\.id)) { ids in
            if let source, !ids.contains(source) { self.source = nil }
        }
    }

    @ViewBuilder private var filters: some View {
        if library.visibleServers.count > 1 {
            Picker("Source", selection: $source) {
                Text("All Sources").tag(nil as UUID?)
                ForEach(library.visibleServers) { Text(verbatim: $0.label).tag(Optional($0.id)) }
            }
        }
        Picker("Sort by", selection: $newest) {
            Text("Title").tag(false)
            Text("Release year").tag(true)
        }
        Picker("Genre", selection: $filter.genre) {
            Text("All genres").tag("")
            ForEach(library.discovery.genres, id: \.self) { Text(verbatim: $0).tag($0) }
        }
        Picker("Year", selection: $filter.year) {
            Text("All years").tag(0)
            ForEach(library.discovery.years, id: \.self) { Text(verbatim: String($0)).tag($0) }
        }
        Picker("Minimum rating", selection: $filter.rating) {
            Text("All ratings").tag(0)
            ForEach(1...9, id: \.self) { Text("\($0)+ / 10").tag($0) }
        }
        Picker("Watched", selection: $filter.status) {
            ForEach(WatchedFilter.allCases) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
        }
    }
}

struct TouchSearch: View {
    @EnvironmentObject private var library: Library
    @AppStorage("browse.search") private var preferred = SearchScope.all
    @State private var chosen: SearchScope?
    @State private var connection: UUID?
    @State private var query = ""
    @State private var results = LibraryDiscovery.Results()
    @State private var matches = [StationIndex.Match]()
    @State private var looking = false

    private struct Request: Equatable {
        let text: String
        let scope: SearchScope
        let connection: UUID?
        let films: UUID
        let stations: UUID
    }

    var body: some View {
        let scope = chosen ?? preferred
        let request = Request(text: query.trimmingCharacters(in: .whitespacesAndNewlines), scope: scope,
                              connection: connection, films: library.filmGeneration, stations: library.stations.revision)
        List {
            Picker("Search", selection: Binding(get: { scope }, set: { chosen = $0; connection = nil })) {
                ForEach(SearchScope.allCases) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
            }
            let sources = library.ordered.filter { scope.accepts($0.source) }
            if sources.count > 1 {
                Picker("Source", selection: $connection) {
                    Text("All Sources").tag(nil as UUID?)
                    ForEach(sources) { Text(verbatim: $0.label).tag(Optional($0.id)) }
                }
            }
            if request.text.isEmpty { Text("Search your library") }
            else if looking { ProgressView() }
            else { found(request) }
        }
        .searchable(text: $query)
        .onChange(of: preferred) { _ in chosen = nil; connection = nil }
        .onChange(of: library.ordered.map(\.id)) { ids in
            if let connection, !ids.contains(connection) { self.connection = nil }
        }
        .task(id: request) { await search(request) }
    }

    @ViewBuilder private func found(_ request: Request) -> some View {
        let includeLocal = request.scope == .all && request.connection == nil
        let audio = includeLocal ? library.matchingBooks(request.text) : nil
        let books = audio?.books ?? []
        let series = audio?.series ?? []
        let folders = includeLocal ? library.fileLibraries.filter { folder in
            folder.index.videos.contains { $0.title.localizedStandardContains(request.text) }
        } : []
        let channels = matches.map(\.channel)
        if results.titles.isEmpty && results.episodes.isEmpty && results.people.isEmpty
            && channels.isEmpty && books.isEmpty && series.isEmpty && folders.isEmpty {
            Text("No results")
            Button("Clear search") { query = ""; chosen = .all; connection = nil }
        }
        ForEach(library.unique(results.titles)) { TouchFilmLink(film: $0.suggested) }
        ForEach(results.episodes) { TouchFilmLink(film: $0) }
        ForEach(results.people) { person in
            NavigationLink(person.name) { TouchCollection(titles: person.titles).navigationTitle(person.name) }
        }
        ForEach(series) { TouchSeriesLink(series: $0) }
        ForEach(books) { TouchBookLink(book: $0) }
        ForEach(matches) { hit in
            TouchChannel(channel: hit.channel, order: channels, match: hit.shows.first)
        }
        ForEach(folders) { folder in
            NavigationLink(folder.name) { TouchFolder(folder: folder, query: request.text) }
        }
    }

    private func search(_ request: Request) async {
        results = .init()
        matches = []
        looking = !request.text.isEmpty
        guard looking else { return }
        defer { if !Task.isCancelled { looking = false } }
        do {
            try await Task.sleep(nanoseconds: 180_000_000)
            let titles = try await library.discovery.search(request.text, scope: request.scope, connection: request.connection)
            var found = [StationIndex.Match]()
            if request.scope.includes(.channels) || request.scope.includes(.programmes) {
                let subset = request.connection.map { id in library.channels.filter { library.account(for: $0)?.id == id } }
                found = try await library.stations.search(request.text, in: subset, programmes: request.scope.includes(.programmes))
                if request.scope == .programmes { found.removeAll { $0.shows.isEmpty } }
            }
            try Task.checkCancellation()
            results = titles
            matches = found
        } catch {}
    }
}

extension Library {
    func compactTitles(series: Bool, filter: LibraryFilter = .init(), source: UUID? = nil,
                       newest: Bool = false, query: String = "") -> [Catalogue.Title] {
        let all = series ? catalogue.shows : catalogue.movies
        let metadata = discovery.metadata
        let prefix = source.map { $0.uuidString + "/" }
        let filtered = filter != LibraryFilter()
        let rows: [Catalogue.Title]
        if prefix == nil, !filtered, query.isEmpty {
            rows = all
        } else {
            rows = all.filter { title in
                if let prefix, !title.artwork.id.hasPrefix(prefix) { return false }
                if !query.isEmpty, !title.name.localizedStandardContains(query) { return false }
                return !filtered || filter.includes(title, metadata: metadata[title.artwork.scopedTitleID])
            }
        }
        let result = source != nil || (!series && separateMovies) ? rows : unique(rows)
        guard newest else { return result }
        // Look up each release year once instead of twice per comparison.
        return result.map { ($0, metadata[$0.artwork.scopedTitleID]?.year ?? $0.year ?? 0) }
            .sorted { $0.1 > $1.1 }.map(\.0)
    }
}
