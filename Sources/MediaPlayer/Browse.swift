import MediaCore
import SwiftUI

struct Browse: View {
    @Environment(Library.self) private var library
    @Environment(Playback.self) private var playback
    @State private var query = ""
    @State private var group = ""
    @State private var onlyFavourites = false
    @State private var lastChannel: String?
    @FocusState private var focused: String?
    @State private var now = Date()
    let destination: Destination
    let manage: (Source?) -> Void

    var body: some View {
        Group {
            if !library.restored {
                ProgressView()
            } else if library.accounts.isEmpty && library.issues.isEmpty {
                welcome
            } else if destination == .search {
                content.searchable(text: $query, prompt: "Films, episodes and channels")
            } else {
                content
            }
        }
        .onChange(of: destination) { _, _ in query = "" }
        .onChange(of: playback.choice != nil) { _, playing in
            if !playing, lastChannel != nil, let selected = playback.selectedChannelID {
                lastChannel = selected
                focused = selected
            }
        }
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

    private var welcome: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Landscape().frame(height: 220).clipShape(RoundedRectangle(cornerRadius: 24))
                Text("What do you want to watch?").font(.largeTitle.bold())
                Text("Connect a media library or add live TV. You can always add another source later.")
                    .font(.title3).foregroundStyle(.secondary)
                ForEach(Source.allCases) { source in
                    Button {
                        manage(source)
                    } label: {
                        HStack(spacing: 16) {
                            Image(
                                systemName: source == .jellyfin
                                    ? "film" : source == .playlist ? "list.bullet.rectangle" : "tv"
                            )
                            .font(.title2).foregroundStyle(.tint).frame(width: 38)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(source == .playlist ? "M3U playlist" : source.rawValue).font(.headline)
                                Text(
                                    source == .jellyfin
                                        ? "Films and series from your server"
                                        : source == .playlist
                                            ? "Live TV from a playlist URL" : "Live TV with a provider sign-in"
                                )
                                .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                        }.padding(.vertical, 8).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    Divider()
                }
            }.frame(maxWidth: 680, alignment: .leading).padding(24).frame(maxWidth: .infinity)
        }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if destination == .home, let history = library.history {
                    ForEach(history.positions) { position in
                        SavedPosition(position: position, onDisk: history.keepsOnDisk)
                    }
                }
                if destination == .home || destination == .live {
                    if destination == .home, let film = library.resumed.first ?? library.films.first {
                        Hero(
                            title: film.name, detail: film.subtitle,
                            actionTitle: film.position > 0 ? "Resume  \(film.position.timestamp)" : "Play",
                            action: { play(film) }
                        ) { Artwork(film: film) }
                    } else if let channel = featured {
                        Hero(
                            title: channel.current(at: now)?.title ?? channel.name,
                            detail: channel.current(at: now).map {
                                "\(channel.name)  ·  \($0.start.formatted(date: .omitted, time: .shortened)) – \($0.end.formatted(date: .omitted, time: .shortened))"
                            } ?? "Live TV",
                            actionTitle: "Watch live", action: { tune(channel) }
                        ) { Landscape(live: true) }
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
                            Text(issue.localizedDescription).foregroundStyle(.secondary)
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
                                .foregroundStyle(.secondary)
                            } else {
                                Text("\(source.rawValue) guide unavailable. Channels are still playable.")
                                    .foregroundStyle(.secondary)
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
                        films(library.films)
                    }
                case .search: results
                }
            }.padding(24).frame(maxWidth: 1320, alignment: .leading).frame(maxWidth: .infinity)
        }.id(destination)
    }

    private var guideChannels: [Channel] {
        let options = onlyFavourites ? library.favourites : library.channels
        return group.isEmpty ? options : options.filter { $0.group == group }
    }

    private var featured: Channel? {
        let options = destination == .live ? guideChannels : library.channels
        return options.first { $0.id == lastChannel } ?? options.first { library.isFavourite($0) } ?? options.first
    }

    @ViewBuilder private var home: some View {
        let live = library.favourites.isEmpty ? Array(library.channels.prefix(3)) : library.favourites
        if !live.isEmpty {
            heading(library.favourites.isEmpty ? "Live now" : "Favourite channels")
            channels(live)
        }
        if library.resumed.count > 1 {
            heading("Continue watching")
            films(Array(library.resumed.dropFirst()))
        }
        if !library.films.isEmpty {
            heading("In your library")
            films(Array(library.films.prefix(6)))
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
        }
    }

    @ViewBuilder private var live: some View {
        if library.accounts[.playlist] == nil && library.accounts[.xtream] == nil {
            add(.playlist)
            add(.xtream)
        } else {
            let groups = Set(library.channels.map(\.group).filter { !$0.isEmpty }).sorted()
            HStack {
                Button(onlyFavourites ? "All channels" : "Favourites") { onlyFavourites.toggle() }
                if !groups.isEmpty {
                    Picker("Group", selection: $group) {
                        Text("All").tag("")
                        ForEach(groups, id: \.self) { Text($0).tag($0) }
                    }.frame(maxWidth: 340)
                }
            }
            let filtered = guideChannels
            if filtered.isEmpty {
                empty(onlyFavourites ? "Star a channel to see it here" : "No channels in this group")
            }
            channels(filtered)
        }
    }

    @ViewBuilder private var results: some View {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if term.isEmpty {
            empty("Search your library and live channels")
        } else {
            let media = library.films.filter { ($0.name + " " + $0.subtitle).localizedCaseInsensitiveContains(term) }
            let matches = library.channels.filter {
                ($0.name + " " + ($0.current(at: now)?.title ?? "")).localizedCaseInsensitiveContains(term)
            }
            if media.isEmpty && matches.isEmpty { ContentUnavailableView.search(text: term) }
            if !matches.isEmpty {
                heading("Live TV")
                channels(matches)
            }
            if !media.isEmpty {
                heading("Library")
                films(media)
            }
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
    }

    private func empty(_ title: String) -> some View {
        Text(title).font(.headline).foregroundStyle(.secondary).padding(.vertical)
    }

    private func add(_ source: Source) -> some View {
        Button {
            manage(source)
        } label: {
            Label("Connect \(source.rawValue)", systemImage: "plus.circle")
        }
    }

    private func films(_ items: [Film]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 18)], alignment: .leading, spacing: 24) {
            ForEach(items) { film in
                Button {
                    play(film)
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Artwork(film: film)
                            .aspectRatio(16 / 9, contentMode: .fit)
                            .overlay(alignment: .bottomLeading) {
                                if film.position > 0 {
                                    ProgressView(value: min(1, film.position / max(1, film.duration)))
                                        .progressViewStyle(.linear).tint(.orange)
                                }
                            }.clipShape(RoundedRectangle(cornerRadius: 14))
                        Text(film.name).font(.headline).lineLimit(1)
                        Text(film.subtitle).foregroundStyle(.secondary).lineLimit(1)
                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityHint(
                    film.position > 0 ? "Resume at \(film.position.timestamp)" : "Play")
            }
        }
    }

    @ViewBuilder private func channels(_ items: [Channel]) -> some View {
        LazyVStack(alignment: .leading, spacing: 12) {
            ForEach(items) { channel in
                HStack(spacing: 16) {
                    Button {
                        tune(channel)
                    } label: {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 16) {
                                Text(channel.name).font(.headline).frame(
                                    minWidth: 135, maxWidth: .infinity, alignment: .leading)
                                schedule(channel).frame(minWidth: 170, maxWidth: .infinity, alignment: .leading)
                                upcoming(channel).frame(minWidth: 170, maxWidth: .infinity, alignment: .leading)
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text(channel.name).font(.headline)
                                schedule(channel)
                                upcoming(channel)
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }.buttonStyle(.plain).focused($focused, equals: channel.id)
                        .accessibilityHint("Watch live")
                    let saved = library.isFavourite(channel)
                    Button {
                        Task { await library.toggle(channel) }
                    } label: {
                        Image(systemName: saved ? "star.fill" : "star")
                            .foregroundStyle(saved ? Color.orange : .secondary).frame(minWidth: 38, minHeight: 40)
                    }.buttonStyle(.plain)
                        .accessibilityLabel((saved ? "Remove from favourites, " : "Add to favourites, ") + channel.name)
                }
                Divider()
            }
        }
    }

    private func schedule(_ channel: Channel) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if let show = channel.current(at: now) {
                Text("Now · \(show.start.formatted(date: .omitted, time: .shortened))").font(.caption).foregroundStyle(
                    .secondary)
                Text(show.title)
            } else {
                Text("Live · Guide unavailable").foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private func upcoming(_ channel: Channel) -> some View {
        if let show = channel.next(at: now) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Next · \(show.start.formatted(date: .omitted, time: .shortened))").font(.caption).foregroundStyle(
                    .secondary)
                Text(show.title)
            }
        }
    }

    private func tune(_ channel: Channel) {
        guard let account = library.account(for: channel) else { return }
        lastChannel = channel.id
        playback.channelOrder = ChannelOrder(destination == .live ? guideChannels : library.channels)
        playback.play(.channel(channel, account))
    }

    private func play(_ film: Film) {
        guard let account = library.accounts[.jellyfin] else { return }
        if library.issues[.jellyfin] == .rejected {
            manage(.jellyfin)
            return
        }
        lastChannel = nil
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
