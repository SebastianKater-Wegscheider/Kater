// SPDX-License-Identifier: MPL-2.0
import MediaCore
import SwiftUI

struct TouchFilmLink: View {
    let film: Film

    var body: some View {
        NavigationLink {
            TouchDetail(original: film)
        } label: {
            HStack(spacing: 12) {
                TouchPoster(film: film)
                TouchRow(title: film.name, detail: film.subtitle,
                         progress: film.duration > 0 && film.hasProgress ? film.position / film.duration : nil)
            }
        }
    }
}

struct TouchPoster: View {
    private struct Request: Equatable {
        let filmID: String
        let keys: [ArtworkKey]
    }

    @EnvironmentObject private var library: Library
    @State private var bitmap: CGImage?
    @AppStorage("browse.hideSpoilers") private var hideSpoilers = false
    let film: Film

    var body: some View {
        let keys = ArtworkKey.compactPosters(for: film, hideSpoilers: hideSpoilers)
        ZStack {
            Color.secondary.opacity(0.12)
            if let bitmap { Image(decorative: bitmap, scale: 1).resizable().scaledToFill() }
            else { Image(systemName: film.isEpisode ? "tv" : "film").foregroundColor(.secondary) }
        }
        .frame(width: 46, height: 66).cornerRadius(6).accessibilityHidden(true)
        .task(id: Request(filmID: film.id, keys: keys)) {
            bitmap = nil
            let image = await library.artwork(for: film)?.image(keys)
            if !Task.isCancelled { bitmap = image }
        }
    }
}

struct TouchDetail: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var playback: Playback
    @Environment(\.locale) private var locale
    @AppStorage("browse.hideSpoilers") private var hideSpoilers = false
    let original: Film

    var body: some View {
        let film = library.compactFilm(original.id) ?? original
        let title = library.catalogue.title(for: film)
        List {
            Section {
                HStack(spacing: 12) {
                    TouchPoster(film: film)
                    TouchRow(title: film.name, detail: film.subtitle)
                }
                if let account = library.account(for: film) {
                    Button { playback.play(.film(film, account)) } label: {
                        HStack {
                            Label(film.hasProgress ? "Resume" : "Play", systemImage: "play.fill")
                            Spacer()
                            if film.hasProgress { Text(verbatim: touchTime(film.position)).monospacedDigit() }
                        }.frame(minHeight: 44)
                            .modifier(TouchPlaybackLabel())
                    }.buttonStyle(.borderedProminent)
                    if let title {
                        Label("More", systemImage: "ellipsis.circle")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                            .modifier(TitleOptions(film: film, title: title))
                    }
                    if account.source == .jellyfin && !library.isTemporary(account.id) {
                        DownloadControls(film: film)
                    }
                } else { Text("Source unavailable") }
            }
            if !film.overview.isEmpty && !(hideSpoilers && film.unwatchedEpisode) { Text(verbatim: film.overview) }
            if let title, title.series {
                ForEach(title.seasons) { season in
                    Section {
                        ForEach(season.episodes) { episode in
                            if let account = library.account(for: episode) {
                                Button { playback.play(.film(episode, account)) } label: {
                                    TouchRow(title: episode.title, detail: episode.subtitle,
                                             progress: episode.hasProgress && episode.duration > 0
                                                ? episode.position / episode.duration : nil)
                                }.modifier(TitleOptions(film: episode))
                            }
                        }
                    } header: { Text(verbatim: locale.season(season)) }
                }
            }
        }.navigationTitle(film.name)
    }
}

struct TouchDownloads: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var audio: Listening

    var body: some View {
        List {
            if library.offlineCopies.isEmpty && audio.downloads.isEmpty {
                Text("No downloads")
            }
            ForEach(library.offlineCopies) { copy in
                Section {
                    Text(verbatim: copy.film.name).font(.headline)
                    TouchCopy(copy: copy)
                }
            }
            ForEach(audio.books) { book in
                if let copy = audio.downloads[book.id] {
                    TouchBookLink(book: audio.savedBook(copy), downloadID: copy.id)
                }
            }
        }
        .navigationTitle("Downloads")
        .background(TouchBackTitle())
        .task { await library.checkDownloads() }
    }
}

struct DownloadControls: View {
    @EnvironmentObject private var library: Library
    let film: Film
    var started: () -> Void = {}
    @State private var confirm = false

    var body: some View {
        if let copy = library.shelf(for: film)?.downloads?[film.itemID] {
            TouchCopy(copy: copy, started: started)
        } else {
            Button("Download Original") { confirm = true }
                .disabled(library.received[film.id] != nil)
                .confirmationDialog(Text(verbatim: film.name), isPresented: $confirm, titleVisibility: .visible) {
                    Button("Download Original") { library.download(film); started() }
                    Button("Cancel", role: .cancel) {}
                } message: { Text("Keep Kater open while downloading. Only embedded audio and subtitles are included.") }
            if let error = library.downloadErrors[film.id] { Text(verbatim: Languages.current.label(error)) }
        }
    }
}

private struct TouchCopy: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var playback: Playback
    @State private var confirm = false
    let copy: OfflineCopy
    var started: () -> Void = {}

    var body: some View {
        if library.isAvailable(copy) {
            Button("Play Download") {
                Task {
                    do {
                        let file = try await library.openDownload(copy)
                        started()
                        playback.play(.file(file))
                    }
                    catch { library.actionError = touchMessage(error) }
                }
            }
        } else if let bytes = library.received[copy.film.id] {
            ProgressView(value: Double(bytes), total: Double(max(copy.bytes, 1)))
            Button("Pause Download") { library.pauseDownload(copy.film) }
        } else if copy.digest == nil {
            Button("Resume Download") { library.download(copy.film) }
        } else {
            Text("Download unavailable")
            Button("Check Again") { Task { await library.checkDownloads() } }
        }
        if let message = library.downloadErrors[copy.film.id] { Text(verbatim: Languages.current.label(message)) }
        Button("Remove Download", role: .destructive) { confirm = true }
            .confirmationDialog("Remove Download?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Remove Download", role: .destructive) {
                    Task {
                        do { try await library.removeDownload(copy) }
                        catch { library.actionError = touchMessage(error) }
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
    }
}

struct TouchLive: View {
    @EnvironmentObject private var library: Library
    @Environment(\.locale) private var locale
    @State private var query = ""
    @State private var results = StationIndex.LiveResults()
    @State private var searching = false

    private struct Request: Equatable {
        let term: String
        let scope: String
        let revision: UUID
        let favourites: Set<String>
        let recent: [String]
    }

    private func title(_ scope: String) -> String {
        switch scope {
        case LivePreferences.favourites: locale.label("Favourites")
        case LivePreferences.recent: locale.label("Recent")
        default: library.stations.visibleGroups.first { $0.id == scope }.map { library.groupTitle($0, locale: locale) }
            ?? locale.label("All channels")
        }
    }

    var body: some View {
        let prefs = library.live
        let request = Request(term: query.trimmingCharacters(in: .whitespacesAndNewlines), scope: prefs.scope,
                              revision: library.stations.revision, favourites: library.favouriteIDs, recent: prefs.recentIDs)
        let channels = request.term.isEmpty ? library.stations.liveChannels(in: request.scope,
            favourites: request.favourites, recent: request.recent) : results.stations
        List {
            NavigationLink {
                TouchGroups { scope in
                    query = ""
                    library.updateLive { $0.scope = scope }
                }
            } label: {
                Label(title(prefs.scope), systemImage: "line.3.horizontal.decrease.circle")
                    .frame(minHeight: 44)
            }.accessibilityIdentifier("touch.groups")
            if !request.term.isEmpty {
                ForEach(results.groups) { group in
                    Button(library.groupTitle(group, locale: locale)) {
                        query = ""
                        library.updateLive { $0.scope = group.id }
                    }
                }
            }
            if searching { ProgressView() }
            else if channels.isEmpty {
                Text("No results")
                if library.channels.isEmpty { NavigationLink("Add source") { TouchSetup() } }
                else {
                    Button("Clear filters") {
                        query = ""
                        library.updateLive { $0.scope = "" }
                    }
                }
            }
            ForEach(channels) { channel in
                TouchChannel(channel: channel, order: channels,
                             match: request.term.isEmpty ? nil : results.programmes[channel.id])
            }
        }
        .searchable(text: $query)
        .refreshable { await library.refreshDueGuides() }
        .task(id: request) {
            results = .init()
            searching = !request.term.isEmpty
            guard searching else { return }
            defer { if !Task.isCancelled { searching = false } }
            do {
                try await Task.sleep(nanoseconds: 160_000_000)
                let matches = try await library.stations.liveSearch(request.term, scope: request.scope,
                    preferences: prefs, favourites: request.favourites, now: .now)
                try Task.checkCancellation()
                results = matches
            } catch {}
        }
    }
}

private struct TouchGroups: View {
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: String?
    let choose: (String) -> Void

    var body: some View {
        LiveGroups(focus: $focus) { key in choose(key); dismiss() }
            .navigationTitle("Channel groups")
    }
}

struct TouchChannel: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var playback: Playback
    let channel: Channel
    let order: [Channel]
    var match: Programme?

    private func tune(_ target: Channel) {
        guard let account = library.account(for: target) else { return }
        playback.channelOrder = ChannelOrder(order)
        playback.play(.channel(target, account))
    }

    var body: some View {
        NavigationLink {
            List {
                Button {
                    tune(channel)
                } label: {
                    Label("Watch Live", systemImage: "play.fill").frame(maxWidth: .infinity, minHeight: 44)
                        .modifier(TouchPlaybackLabel())
                }.buttonStyle(.borderedProminent)
                Button(library.isFavourite(channel) ? "Remove from Favourites" : "Add to Favourites") {
                    Task { await library.toggle(channel) }
                }
                let variants = library.stations.versions(of: channel)
                if !variants.isEmpty {
                    Menu("Watch another version") {
                        ForEach(variants) { version in
                            Button(version.name) { tune(version) }
                        }
                    }
                }
                if channel.catchUp != nil {
                    if let show = channel.current(at: .now), let replay = channel.replay(show) {
                        Button("Restart · \(show.title)") { tune(replay) }
                    }
                    let earlier = channel.programmes.filter { $0.end <= Date.now && channel.replay($0) != nil }
                    if !earlier.isEmpty {
                        Menu("Catch Up") {
                            ForEach(earlier.reversed(), id: \.self) { show in
                                Button(show.start.formatted(.dateTime.day().month().hour().minute().locale(Languages.current))
                                       + " · " + show.title) {
                                    if let replay = channel.replay(show) { tune(replay) }
                                }
                            }
                        }
                    }
                }
                Section("Guide") {
                    let guide = channel.programmes.filter { $0.end > Date.now }
                    if guide.isEmpty { Text("No programme information") }
                    ForEach(guide, id: \.start) { show in
                        VStack(alignment: .leading) {
                            Text(verbatim: show.title).font(.headline)
                            Text(show.start, style: .time) + Text(verbatim: " – ") + Text(show.end, style: .time)
                            if show.start > .now {
                                Button {
                                    Task { await library.toggleReminder(channel, show) }
                                } label: {
                                    Text(library.reminder(channel, show) == nil ? "Remind Me" : "Remove Reminder")
                                        .frame(minHeight: 44).contentShape(Rectangle())
                                }.buttonStyle(.borderless)
                            }
                        }
                    }
                }
            }.navigationTitle(channel.name)
        } label: {
            HStack {
                StationMark(channel: channel)
                TouchRow(title: channel.name, detail: match?.title ?? channel.current(at: .now)?.title ?? "")
                if library.isFavourite(channel) { Image(systemName: "star.fill").foregroundColor(.orange) }
            }.accessibilityElement(children: .combine)
        }
    }
}
