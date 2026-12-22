import MediaCore
import SwiftUI

struct PlayerBrowser: View {
    #if KATER_IOS15
    @EnvironmentObject private var playback: Playback
    #else
    @Environment(Playback.self) private var playback
    #endif
    #if KATER_IOS15
    @EnvironmentObject private var library: Library
    #else
    @Environment(Library.self) private var library
    #endif
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.locale) private var locale
    @State private var season: Int?
    @State private var search = ""
    @State private var filtered = [Channel]()
    @State private var options = [Channel]()
    @State private var favouritesOnly = false
    @State private var now = Date()
    private struct SearchRequest: Equatable {
        let query: String
        let revision: UUID
        let count: Int
    }

    private var stillWidth: CGFloat {
        #if os(tvOS)
            148
        #else
            98
        #endif
    }

    var body: some View {
        NavigationStack {
            Group {
                switch playback.choice {
                case .film(let film, _):
                    if let title = library.catalogue.title(for: film) {
                        episodes(of: title, playing: film)
                    }
                case .channel(let channel, _):
                    channels(playing: channel)
                case .file, nil: EmptyView()
                }
            }
            .navigationTitle(playback.choice?.isLive == true ? "Channels" : "Episodes")
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
            #if os(tvOS)
                .onExitCommand { dismiss() }
            #else
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            #endif
        }
    }

    @ViewBuilder private func episodes(of title: Catalogue.Title, playing: Film) -> some View {
        if let selected = title.seasons.first(where: { $0.id == (season ?? playing.seasonIndex) }) {
            VStack(spacing: 0) {
                if title.seasons.count > 1 {
                    let picker = Picker("Season", selection: Binding(get: { selected.id }, set: { season = $0 })) {
                        ForEach(title.seasons) { Text($0.name).tag($0.id) }
                    }
                    if title.seasons.count <= 3 && type <= .large {
                        picker.pickerStyle(.segmented).padding(.horizontal).padding(.bottom, 8)
                    } else {
                        picker.pickerStyle(.menu).accessibilityIdentifier("switch.season")
                    }
                }
                ScrollViewReader { reader in
                    List(selected.episodes) { episode in
                        let current = playing.id == episode.id
                        Button {
                            dismiss()
                            if !current { playback.switchEpisode(to: episode, in: library.catalogue) }
                        } label: {
                            HStack(spacing: 12) {
                                if !type.isAccessibilitySize {
                                    #if KATER_IOS15
                                    TouchPoster(film: episode)
                                    #else
                                    Artwork(film: episode, still: true)
                                        .aspectRatio(16.0 / 9, contentMode: .fit).frame(width: stillWidth)
                                        .overlay(alignment: .bottom) { WatchProgress(film: episode) }
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                    #endif
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(episode.title)
                                        #if os(tvOS)
                                            .font(.body.weight(.semibold)).lineLimit(2)
                                        #else
                                            .font(.headline)
                                        #endif
                                    Text(
                                        [episode.episode, current ? locale.label("Playing") : locale.runningTime(episode)]
                                            .compactMap { $0 }.joined(separator: " · ")
                                    )
                                    .font(.subheadline).foregroundStyle(current ? Color.primary : .secondary)
                                }
                                Spacer(minLength: 0)
                                if current {
                                    Image(systemName: "speaker.wave.2.fill").foregroundStyle(.tint)
                                } else if episode.played == true {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.secondary)
                                }
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                            .accessibilityAddTraits(current ? .isSelected : [])
                            .contextMenu { if !current { QueueActions(film: episode) } }
                            .accessibilityIdentifier("switch." + (episode.episode ?? episode.itemID))
                    }.listStyle(.plain)
                        #if KATER_IOS15
                        .task(id: selected.id) {
                            let id = selected.id
                            await Task.yield()
                            if playing.seasonIndex == id {
                                reader.scrollTo(playing.id, anchor: .center)
                            } else if let first = selected.episodes.first {
                                reader.scrollTo(first.id, anchor: .top)
                            }
                        }
                        #else
                        .onChange(of: selected.id, initial: true) { _, id in
                            if playing.seasonIndex == id {
                                reader.scrollTo(playing.id, anchor: .center)
                            } else if let first = selected.episodes.first {
                                reader.scrollTo(first.id, anchor: .top)
                            }
                        }
                        #endif
                }
            }
        }
    }

    private func channels(playing: Channel) -> some View {
        let candidates = search.isEmpty ? options : filtered
        let stations = favouritesOnly ? candidates.filter { library.isFavourite($0) } : candidates
        return ScrollViewReader { reader in
            List {
                if let original = library.stations[playing.id], let account = library.account(for: original),
                    original.catchUp != nil {
                    if playing.replayTitle != nil {
                        Button("Return to Live") {
                            dismiss()
                            playback.queueChannel(original, account: account)
                        }
                    }
                    if let show = original.current(at: now), let start = original.replay(show, now: now) {
                        Button("Restart · \(show.title)") {
                            dismiss()
                            playback.queueChannel(start, account: account)
                        }.disabled(playing.url == start.url)
                    }
                    let earlier = original.programmes.filter { $0.end <= now && original.replay($0, now: now) != nil }
                    if !earlier.isEmpty {
                        Menu("Catch Up") {
                            ForEach(earlier.reversed(), id: \.self) { broadcast in
                                Button(broadcast.start.formatted(.dateTime.day().month().year().hour().minute().locale(locale)) + " · " + broadcast.title) {
                                    guard let replay = original.replay(broadcast) else { return }
                                    dismiss()
                                    playback.queueChannel(replay, account: account)
                                }
                            }
                        }
                    }
                }
                if let other = playback.secondChannel {
                    let audio: LocalizedStringKey = playback.secondAudio ? "Listen to main channel" : "Listen to \(other.name)"
                    Button(audio) {
                        playback.selectTileAudio(second: !playback.secondAudio)
                    }.disabled(playback.secondPlayer == nil)
                    Button("Close Second Channel") { playback.closeTile() }
                } else if case .channel(_, let account) = playback.choice, account.source == .xtream,
                    playing.url.pathExtension == "m3u8" {
                    Text("Open a channel’s context menu to watch two channels. This requires a second HLS slot on the same account.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Toggle("Favourites only", isOn: $favouritesOnly)
                if stations.isEmpty { Text("No matching channels").foregroundStyle(.secondary) }
                ForEach(stations) { station in
                let current = station.id == playing.id
                Button {
                    dismiss()
                    if !current, let account = library.account(for: station) {
                        playback.queueChannel(station, account: account)
                    }
                } label: {
                    HStack(spacing: 12) {
                        StationMark(channel: station)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(station.name)
                                    #if os(tvOS)
                                        .font(.body.weight(.semibold)).lineLimit(2)
                                    #else
                                        .font(.headline)
                                    #endif
                                if library.isFavourite(station) { Image(systemName: "star.fill").foregroundStyle(.yellow) }
                            }
                            if let account = library.account(for: station) {
                                Text(account.label).font(.caption).foregroundStyle(.secondary)
                            }
                            if !station.group.isEmpty, !search.isEmpty {
                                Text(station.group).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            if let show = station.current(at: now) {
                                Text("Now · \(show.title)").font(.subheadline)
                                ProgressView(value: show.fraction(at: now)).frame(maxWidth: 260)
                            }
                            if let next = station.next(at: now) {
                                Text("\(next.start.formatted(.dateTime.hour().minute().locale(locale))) · \(next.title)")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 0)
                        if current { Image(systemName: "speaker.wave.2.fill").foregroundStyle(.tint) }
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityAddTraits(current ? .isSelected : [])
                    .accessibilityIdentifier("switch." + station.name)
                    .contextMenu {
                        if let owner = library.account(for: station), playback.canAddTile(station, account: owner) {
                            Button("Watch Both Channels") {
                                playback.addTile(station, account: owner)
                                dismiss()
                            }
                        }
                        Button(library.isFavourite(station) ? "Remove Favourite" : "Add Favourite") {
                            Task { await library.toggle(station) }
                        }
                    }
                }
            }.listStyle(.plain)
                .task {
                    while !Task.isCancelled {
                        now = .now
                        do { try await Task.sleep(for: .seconds(15)) } catch { break }
                    }
                }
                .task(id: library.stations.revision) {
                    let ordered = playback.channelOrder.ordered(in: library.stations)
                    options = ordered.isEmpty ? library.channels : ordered
                    await Task.yield()
                    reader.scrollTo(playing.id, anchor: .center)
                }
                .task(id: SearchRequest(query: search, revision: library.stations.revision, count: options.count)) {
                    guard !search.isEmpty else { return }
                    do {
                        try await Task.sleep(for: .milliseconds(130))
                        let found = try await library.stations.findChannels(search, in: options)
                        try Task.checkCancellation()
                        filtered = found
                    } catch {}
                }
        }.searchable(text: $search, prompt: "Find a channel")
    }
}
