// SPDX-License-Identifier: MPL-2.0
import MediaCore
import SwiftUI

struct TouchFilmLink: View {
    @EnvironmentObject private var library: Library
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

private struct TouchPoster: View {
    @EnvironmentObject private var library: Library
    @State private var bitmap: CGImage?
    let film: Film

    var body: some View {
        ZStack {
            Color.secondary.opacity(0.12)
            if let bitmap { Image(decorative: bitmap, scale: 1).resizable().scaledToFill() }
            else { Image(systemName: film.isEpisode ? "tv" : "film").foregroundColor(.secondary) }
        }
        .frame(width: 46, height: 66).cornerRadius(6).accessibilityHidden(true)
        .task(id: film.id) {
            let image = await library.artwork(for: film)?.image(ArtworkKey.images(for: film))
            if !Task.isCancelled { bitmap = image }
        }
    }
}

private struct TouchDetail: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var playback: Playback
    @Environment(\.locale) private var locale
    let original: Film

    var body: some View {
        let film = library.films.first(where: { $0.id == original.id }) ?? original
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
                    }.buttonStyle(.borderedProminent)
                    if film.hasProgress {
                        Button("Play from Beginning") { playback.play(.film(film, account), at: 0) }
                    }
                    if let title {
                        Button(library.isSaved(title) ? "Remove from Watchlist" : "Add to Watchlist") {
                            Task {
                                do { try await library.toggleSaved(title) }
                                catch { library.actionError = touchMessage(error) }
                            }
                        }
                    }
                    Button(film.played == true ? "Mark as Unwatched" : "Mark as Watched") {
                        Task { await library.toggleWatched(film) }
                    }
                    if let copy = library.offlineCopies.first(where: { $0.film.id == film.id }) {
                        TouchCopy(copy: copy)
                    } else if account.source == .jellyfin && !library.isTemporary(account.id) {
                        Button("Download") { library.download(film) }.disabled(library.received[film.id] != nil)
                        if let issue = library.downloadErrors[film.id] { Text(verbatim: locale.label(issue)) }
                    }
                } else { Text("Source unavailable") }
            }
            if !film.overview.isEmpty { Text(verbatim: film.overview) }
            if let title, title.series {
                ForEach(title.seasons) { season in
                    Section {
                        ForEach(season.episodes) { episode in
                            if let account = library.account(for: episode) {
                                Button { playback.play(.film(episode, account)) } label: {
                                    TouchRow(title: episode.title, detail: episode.subtitle,
                                             progress: episode.hasProgress && episode.duration > 0
                                                ? episode.position / episode.duration : nil)
                                }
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
            ForEach(audio.books.filter { audio.downloads[$0.id] != nil }) { TouchBookLink(book: $0) }
        }
        .navigationTitle("Downloads")
        .task { await library.checkDownloads() }
    }
}

private struct TouchCopy: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var playback: Playback
    @State private var confirm = false
    let copy: OfflineCopy

    var body: some View {
        if library.isAvailable(copy) {
            Button("Play Download") {
                Task {
                    do { playback.play(.file(try await library.openDownload(copy))) }
                    catch { library.actionError = touchMessage(error) }
                }
            }
        } else if let bytes = library.received[copy.film.id] {
            ProgressView(value: Double(bytes), total: Double(max(copy.bytes, 1)))
            Button("Pause Download") { library.pauseDownload(copy.film) }
        } else if copy.digest == nil {
            Button("Resume Download") { library.download(copy.film) }
        } else { Text("Download unavailable") }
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
    @State private var favourites = false
    @State private var query = ""

    var body: some View {
        let lineup = favourites ? library.favourites : library.channels
        let shown = query.isEmpty ? lineup : lineup.filter { $0.name.localizedStandardContains(query) }
        List {
            Toggle("Favourites", isOn: $favourites)
            if shown.isEmpty {
                Text("No results")
                NavigationLink("Add source") { TouchSetup() }
            }
            ForEach(shown) { TouchChannel(channel: $0, order: shown) }
        }
        .searchable(text: $query)
        .refreshable { await library.refreshDueGuides() }
    }
}

struct TouchChannel: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var playback: Playback
    let channel: Channel
    let order: [Channel]

    var body: some View {
        NavigationLink {
            List {
                Button {
                    if let account = library.account(for: channel) {
                        playback.channelOrder = ChannelOrder(order)
                        playback.play(.channel(channel, account))
                    }
                } label: {
                    Label("Watch Live", systemImage: "play.fill").frame(maxWidth: .infinity, minHeight: 44)
                }.buttonStyle(.borderedProminent)
                Button(library.isFavourite(channel) ? "Remove from Favourites" : "Add to Favourites") {
                    Task { await library.toggle(channel) }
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
            TouchRow(title: channel.name, detail: channel.current(at: .now)?.title ?? "")
        }
    }
}
