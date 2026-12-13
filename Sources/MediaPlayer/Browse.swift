import MediaCore
import SwiftUI

/// Keep the launching list and the row to return to together for each tab.
@Observable @MainActor
final class GuideSelection {
    var lastChannel: String?
    var group = ""
    var onlyFavourites = false

    func channels(in library: Library) -> [Channel] {
        let options = onlyFavourites ? library.favourites : library.channels
        return group.isEmpty ? options : options.filter { $0.group == group }
    }

    func tune(_ channel: Channel, within choices: [Channel], library: Library, playback: Playback) {
        guard let account = library.account(for: channel) else { return }
        lastChannel = channel.id
        playback.channelOrder = ChannelOrder(choices)
        playback.play(.channel(channel, account))
    }
}

struct Browse: View {
    @Environment(Library.self) private var library
    @Environment(Playback.self) private var playback
    @State private var query = ""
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
                welcome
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
        .task(id: library.shelves[.jellyfin]?.updated) {
            if destination == .home, library.restored { await library.updateHome() }
        }
        .onChange(of: destination) { _, _ in query = "" }
        .task {
            while !Task.isCancelled {
                now = .now
                try? await Task.sleep(for: .seconds(30))
            }
        }
        #if !os(tvOS)
            .toolbar {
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
                    ArtworkPlaceholder(symbol: "play.circle.fill")
                        .containerRelativeFrame(.vertical) { height, _ in
                            compact ? max(54, min(height - 360, 152)) : min(220, height * 0.3)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: compact ? 16 : 24))
                        .accessibilityHidden(true)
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
                                    systemName: source == .jellyfin
                                        ? "film" : source == .playlist ? "list.bullet.rectangle" : "tv"
                                )
                                .font(.title2).foregroundStyle(.tint).frame(width: symbolWidth)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text(source == .playlist ? "M3U playlist" : source.rawValue).font(.headline)
                                Text(
                                    source == .jellyfin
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
                    // A remote or keyboard change can put the selected channel
                    // outside the guide's lazily instantiated rows.
                    reader.scrollTo(selected)
                    focused = selected
                }
        }
    }

    private var catalogue: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: compact ? 15 : 22) {
                if destination == .home, let history = library.history {
                    ForEach(history.positions) { position in
                        SavedPosition(position: position, onDisk: history.keepsOnDisk)
                    }
                }
                if destination == .home || destination == .live {
                    if destination == .home, let film = library.featuredFilm {
                        Hero(
                            title: film.name, detail: film.subtitle,
                            actionTitle: film.position > 0 ? "Resume  \(film.position.timestamp)" : "Play",
                            action: { play(film) }, compact: compact, featured: film
                        ) { Artwork(film: film, cinematic: true) }
                    } else if let channel = featured {
                        Hero(
                            title: channel.current(at: now)?.title ?? channel.name,
                            detail: channel.current(at: now).map {
                                "\(channel.name)  ·  \($0.start.formatted(date: .omitted, time: .shortened)) – \($0.end.formatted(date: .omitted, time: .shortened))"
                            } ?? "Live TV",
                            actionTitle: "Watch live",
                            action: { tune(channel, within: destination == .live ? guideChannels : homeChannels) },
                            live: true, compact: compact
                        ) { ArtworkPlaceholder(seed: channel.id) }
                    }
                }
                ForEach(Source.allCases) { source in
                    if source == .jellyfin, library.issues[source] == .rejected {
                        VStack(alignment: .leading, spacing: 8) {
                            Label(
                                "Your Jellyfin sign-in has expired",
                                systemImage: "person.crop.circle.badge.exclamationmark"
                            )
                            .font(.headline)
                            Button("Sign In Again") { manage(.jellyfin) }
                        }
                    } else if let issue = library.issues[source] {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("\(source.rawValue) unavailable", systemImage: "exclamationmark.triangle")
                                .font(.headline)
                            Text(issue.localizedDescription).foregroundStyle(detailColor)
                            HStack {
                                Button("Retry \(source.rawValue)") { Task { await library.refresh(source) } }
                                    .disabled(library.loading.contains(source))
                                Button("Manage") { manage(source) }
                            }
                        }
                    } else if let shelf = library.shelves[source], shelf.guideFailed, destination == .live {
                        VStack(alignment: .leading, spacing: 6) {
                            if let saved = shelf.guideLastUpdated {
                                Label("Showing saved \(source.rawValue) listings", systemImage: "clock")
                                    .font(.headline)
                                Text(
                                    "Guide update failed. Last updated \(saved.formatted(date: .abbreviated, time: .shortened))."
                                )
                                .foregroundStyle(detailColor)
                            } else {
                                Text("\(source.rawValue) guide unavailable. Channels are still playable.")
                                    .foregroundStyle(detailColor)
                            }
                            Button("Retry guide") { Task { await library.refresh(source) } }
                                .disabled(library.loading.contains(source))
                        }
                    }
                }
                switch destination {
                case .home: home
                case .live: live
                case .library:
                    if library.accounts[.jellyfin] == nil {
                        add(.jellyfin)
                    } else if library.films.isEmpty {
                        empty("No films or episodes yet")
                    } else {
                        LibraryGrid().id(library.accounts[.jellyfin]?.id)
                    }
                case .search: results
                }
            }.padding(compact ? 16 : 24).frame(maxWidth: 1320, alignment: .leading).frame(maxWidth: .infinity)
        }
        #if os(iOS)
            .scrollDismissesKeyboard(.immediately)
            .scrollEdgeEffectStyle(largeText || solid || contrast == .increased ? .hard : nil, for: .vertical)
            .navigationBarTitleDisplayMode(largeText ? .inline : .automatic)
        #endif
        .id(destination)
    }

    private var guideChannels: [Channel] { selection.channels(in: library) }

    private var homeChannels: [Channel] {
        let favourites = library.favourites
        return favourites.isEmpty ? Array(library.channels.prefix(3)) : favourites
    }

    private var featured: Channel? {
        let options = destination == .live ? guideChannels : homeChannels
        return options.first { $0.id == selection.lastChannel } ?? options.first { library.isFavourite($0) }
            ?? options.first
    }

    private func rail(_ films: [Film]) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 16) {
                ForEach(films) { film in
                    playable(film).frame(width: posterWidth)
                        .contextMenu {
                            if let title = library.catalogue.title(for: film) {
                                NavigationLink("Show Details", value: TitleRoute(id: title.id))
                            }
                        }
                }
            }.scrollTargetLayout()
        }.scrollIndicators(.hidden).scrollTargetBehavior(.viewAligned).scrollClipDisabled()
    }

    @ViewBuilder private var home: some View {
        let catalogue = library.catalogue
        let live = homeChannels
        let resume = library.continueWatching
        let featuredID = library.featuredFilm?.id
        let upcoming = catalogue.nextUp.filter { $0.id != featuredID }
        if resume.count > 1 {
            heading("Continue Watching")
            rail(Array(resume.dropFirst()))
        }
        if !upcoming.isEmpty {
            heading("Up Next")
            rail(upcoming)
        }
        if !live.isEmpty {
            heading(library.favourites.isEmpty ? "Live Now" : "Favourite Channels")
            channels(live)
        }
        if !library.watchlist.isEmpty {
            heading("Watchlist")
            PosterRail(titles: library.watchlist)
        }
        if !catalogue.recentlyAdded.isEmpty {
            heading("Recently Added")
            PosterRail(titles: catalogue.recentlyAdded)
        } else {
            if !catalogue.movies.isEmpty {
                heading("Movies")
                PosterRail(titles: catalogue.movies)
            }
            if !catalogue.shows.isEmpty {
                heading("TV Shows")
                PosterRail(titles: catalogue.shows)
            }
        }
        heading("Your sources")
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
            add(.playlist)
            add(.xtream)
            #if os(iOS)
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
            let groups = Set(library.channels.map(\.group).filter { !$0.isEmpty }).sorted()
            Group {
                if largeText {
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle("Favourites only", isOn: $selection.onlyFavourites)
                        groupPicker(groups)
                    }
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 16) {
                            filter
                            Spacer(minLength: 0)
                            groupPicker(groups)
                        }
                        VStack(alignment: .leading, spacing: 12) {
                            filter
                            groupPicker(groups)
                        }
                    }
                }
            }
            .onChange(of: groups) { _, available in
                if !selection.group.isEmpty, !available.contains(selection.group) { selection.group = "" }
            }
            let filtered = guideChannels
            if filtered.isEmpty {
                empty(selection.onlyFavourites ? "Star a channel to see it here" : "No channels in this group")
            }
            #if os(iOS)
                if !filtered.isEmpty {
                    NavigationLink {
                        TVGuide(selection: selection)
                    } label: {
                        Label("TV Guide", systemImage: "calendar.day.timeline.left")
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 36)
                    }.buttonStyle(.glass).accessibilityIdentifier("guide.open")
                }
            #endif
            channels(filtered)
        }
    }

    private var filter: some View {
        Picker("Channels", selection: $selection.onlyFavourites) {
            Text("All channels").tag(false)
            Text("Favourites").tag(true)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }

    @ViewBuilder private func groupPicker(_ groups: [String]) -> some View {
        if !groups.isEmpty {
            Picker("Group", selection: $selection.group) {
                Text("All").tag("")
                ForEach(groups, id: \.self) { Text($0).tag($0) }
            }
            .frame(minWidth: 120, maxWidth: largeText ? .infinity : 210, alignment: largeText ? .leading : .trailing)
        }
    }

    @ViewBuilder private var results: some View {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if term.isEmpty {
            empty("Search your library and live channels")
        } else {
            let titles = (library.catalogue.movies + library.catalogue.shows).filter {
                $0.name.localizedCaseInsensitiveContains(term)
            }
            let media = library.films.filter { $0.isEpisode && $0.subtitle.localizedCaseInsensitiveContains(term) }
            let matches = library.channels.filter {
                ($0.name + " " + ($0.current(at: now)?.title ?? "")).localizedCaseInsensitiveContains(term)
            }
            if titles.isEmpty && media.isEmpty && matches.isEmpty { ContentUnavailableView.search(text: term) }
            if !matches.isEmpty {
                heading("Live TV")
                channels(matches)
            }
            if !titles.isEmpty {
                heading("Library")
                PosterGrid(titles: titles)
            }
            if !media.isEmpty {
                heading("Episodes")
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: posterWidth), spacing: 24)], alignment: .leading, spacing: 24
                ) {
                    ForEach(media) { film in playable(film) }
                }
            }
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
    }

    private func empty(_ title: String) -> some View {
        Text(title).font(.headline).foregroundStyle(detailColor).padding(.vertical)
    }

    private func add(_ source: Source) -> some View {
        Button {
            manage(source)
        } label: {
            Label("Connect \(source.rawValue)", systemImage: "plus.circle")
        }
    }

    private func playable(_ film: Film) -> some View {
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
                Text(film.name).font(.headline).lineLimit(largeText ? nil : 2)
                Text(film.subtitle).foregroundStyle(detailColor)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityLabel("\(film.name), \(film.subtitle)")
            .accessibilityValue(film.position > 0 ? "Resume at \(film.position.timestamp)" : "Play")
    }

    @ViewBuilder private func channels(_ items: [Channel]) -> some View {
        LazyVStack(alignment: .leading, spacing: 12) {
            ForEach(items) { channel in
                HStack(spacing: stationGap) {
                    Button {
                        tune(channel, within: items)
                    } label: {
                        HStack(spacing: 12) {
                            #if os(iOS)
                                if channel.logo != nil && !largeText { StationMark(channel: channel) }
                            #endif
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 16) {
                                    Text(channel.name).font(.headline).frame(
                                        minWidth: 135, maxWidth: .infinity, alignment: .leading)
                                    schedule(channel).frame(minWidth: 170, maxWidth: .infinity, alignment: .leading)
                                    ZStack(alignment: .leading) {
                                        Color.clear.frame(height: 1)
                                        upcoming(channel)
                                    }.frame(minWidth: 170, maxWidth: .infinity, alignment: .leading)
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(channel.name).font(.headline)
                                    schedule(channel)
                                    upcoming(channel)
                                }
                            }
                        }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                    }.buttonStyle(.plain).focused($focused, equals: channel.id)
                        .accessibilityIdentifier("channel." + channel.name)
                        .accessibilityHint("Watch live")
                        .accessibilityAddTraits(selection.lastChannel == channel.id ? .isSelected : [])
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
                        .accessibilityLabel((saved ? "Remove from favourites, " : "Add to favourites, ") + channel.name)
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
                Text("Now · \(show.start.formatted(date: .omitted, time: .shortened))").font(.caption).foregroundStyle(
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
                Text("Next · \(show.start.formatted(date: .omitted, time: .shortened))").font(.caption).foregroundStyle(
                    detailColor)
                Text(show.title)
            }
        }
    }

    private func tune(_ channel: Channel, within items: [Channel]) {
        selection.tune(channel, within: items, library: library, playback: playback)
    }

    private func play(_ film: Film) {
        guard let account = library.accounts[.jellyfin] else { return }
        if library.issues[.jellyfin] == .rejected {
            manage(.jellyfin)
            return
        }
        selection.lastChannel = nil
        playback.play(.film(film, account))
    }
}

private struct SavedPosition: View {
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
        guard let film = library.shelves[.jellyfin]?.films.first(where: { $0.itemID == position.item }) else {
            return "Jellyfin title"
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
                    if library.issues[.jellyfin] != .rejected {
                        Button("Sync Now") { Task { await library.refresh(.jellyfin, resumeOnly: true) } }
                    }
                    Button("Discard…", role: .destructive) { discard = true }
                }
            }
            if !onDisk { Text("This position will be lost if you quit before syncing.").foregroundStyle(.secondary) }
        }
        .disabled(library.loading.contains(.jellyfin) || library.resolving)
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 16))
        .confirmationDialog("Discard the saved position for \(title)?", isPresented: $discard) {
            Button("Discard Position", role: .destructive) {
                Task { await library.resolve(position, preferLocal: false) }
            }
        }
    }

    @ViewBuilder private func choices(_ remote: WatchState) -> some View {
        Button("\(device) · \(position.local.timestamp)") {
            Task { await library.resolve(position, preferLocal: true) }
        }
        Button(remote.Played && remote.seconds == 0 ? "Jellyfin · Watched" : "Jellyfin · \(remote.seconds.timestamp)") {
            Task { await library.resolve(position, preferLocal: false) }
        }
    }
}
