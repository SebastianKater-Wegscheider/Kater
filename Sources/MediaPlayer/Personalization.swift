import MediaCore
import SwiftUI

enum ShelfRow: String, CaseIterable, Identifiable {
    case resume = "Continue Watching"
    case next = "Up Next"
    case live = "Live Now"
    case saved = "Watchlist"
    case picks = "For You"
    case movies = "New Movies"
    case shows = "New TV Shows"
    case episodes = "Recently Added Episodes"
    var id: String { rawValue }

    static func ordered(_ setting: String) -> [Self] {
        var seen = Set<String>()
        let list = setting.split(separator: "|").compactMap { Self(rawValue: String($0)) }
        return (list + allCases).filter { seen.insert($0.id).inserted }
    }
}

struct BrowseSettings: View {
    @AppStorage("browse.search") private var scope = SearchScope.all
    @AppStorage("browse.rows") private var order = ""
    @AppStorage("browse.rotate") private var rotate = true
    var body: some View {
        Form {
            Section("Search") {
                Picker("Default Search Focus", selection: $scope) {
                    ForEach(SearchScope.allCases) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                }
            }
            Section {
                Toggle("Rotate highlights", isOn: $rotate)
                let rows = ShelfRow.ordered(order)
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    HStack {
                        Text(LocalizedStringKey(row.rawValue))
                        Spacer()
                        Button {
                            move(index, -1)
                        } label: {
                            Image(systemName: "chevron.up").frame(minWidth: 42, minHeight: 44)
                        }
                        .disabled(index == 0).accessibilityLabel("Move \(row.rawValue) up")
                        Button {
                            move(index, 1)
                        } label: {
                            Image(systemName: "chevron.down").frame(minWidth: 42, minHeight: 44)
                        }
                        .disabled(index + 1 == rows.count).accessibilityLabel("Move \(row.rawValue) down")
                    }
                    #if !os(tvOS)
                        .buttonStyle(.borderless)
                    #endif
                }
                Button("Restore Default Order") { order = "" }
            } header: {
                Text("Home")
            } footer: {
                Text("Empty rows stay hidden. For You uses the genres of your saved and watched titles on this device.")
            }
        }
        #if !os(tvOS)
            .formStyle(.grouped)
        #endif
        .navigationTitle("Home & Search")
    }
    private func move(_ source: Int, _ offset: Int) {
        var rows = ShelfRow.ordered(order)
        guard rows.indices.contains(source + offset) else { return }
        rows.swapAt(source, source + offset)
        order = rows.map(\.rawValue).joined(separator: "|")
    }
}

struct FilmActions: View {
    @Environment(Library.self) private var library
    @Environment(Playback.self) private var playback
    let film: Film

    var body: some View {
        if let title = library.catalogue.title(for: film), let account = library.accounts[.jellyfin] {
            let saved = library.shelves[.jellyfin]?.savedTitles?.contains(title.itemID) == true
            Button {
                playback.play(.film(film, account), at: 0)
            } label: {
                Label("Play from Beginning", systemImage: "gobackward")
            }
            Button {
                Task {
                    do { try await library.toggleSaved(title) } catch {
                        library.actionError = error.localizedDescription
                    }
                }
            } label: {
                Label(saved ? "Remove from Watchlist" : "Add to Watchlist", systemImage: saved ? "minus" : "plus")
            }
            .disabled(library.saving.contains(title.id))
            let action = film.played == true ? "Mark as Unwatched" : "Mark as Watched"
            Button {
                Task { await library.toggleWatched(film) }
            } label: {
                Label(
                    film.episode.map { action + " · " + $0 } ?? action,
                    systemImage: film.played == true ? "eye.slash" : "eye")
            }.disabled(library.saving.contains(film.id) || playback.choice != nil)
        }
    }
}

/// One text treatment on every device. The background never dictates title size.
struct HeroTitle: View {
    @Environment(\.dynamicTypeSize) private var type
    let text: String
    var body: some View {
        Text(verbatim: text)
            #if os(tvOS)
                .font(type.isAccessibilitySize ? .largeTitle.bold() : .system(size: 84, weight: .bold))
            #else
                .font(type.isAccessibilitySize ? .headline : .largeTitle.bold())
            #endif
            .lineLimit(type.isAccessibilitySize ? nil : 2)
            .minimumScaleFactor(type.isAccessibilitySize ? 1 : 0.58)
            .accessibilityAddTraits(.isHeader)
    }
}

struct Highlights: View {
    @Environment(\.locale) private var locale
    @Environment(Library.self) private var library
    @Environment(Playback.self) private var playback
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.scenePhase) private var phase
    @AppStorage("browse.rotate") private var rotate = true
    @Environment(\.dynamicTypeSize) private var type
    @State private var offset = 0
    @State private var manual = false
    @State private var visible = true
    let first: Film
    let compact: Bool
    let play: (Film) -> Void
    var body: some View {
        let candidates = library.discovery.recommendations + library.catalogue.recentlyAdded
        let films =
            [first]
            + candidates.filter { $0.itemID != first.titleItemID }
            .reduce(into: [Film]()) { result, title in
                if result.count < 4 && !result.contains(where: { $0.titleItemID == title.itemID }) {
                    result.append(title.suggested)
                }
            }
        let index = offset % films.count
        let film = films[index]
        let next = films[(index + 1) % films.count]
        Group {
            #if os(tvOS)
                TVStage(film: film, title: library.catalogue.title(for: film), play: play) {
                    if films.count > 1 {
                        TVPages(index: index, count: films.count) { change in
                            manual = true
                            offset = (index + films.count + change) % films.count
                        }
                    }
                }
                .onScrollVisibilityChange(threshold: 0.6) { visible = $0 }
            #else
                Hero(
                    title: film.name, detail: film.subtitle,
                    actionTitle: film.hasProgress ? locale.label("Resume") + "  " + film.position.timestamp : locale.label("Play"),
                    action: { play(film) }, compact: compact, featured: film
                ) {
                    LibraryImage(keys: ArtworkKey.images(for: film, cinematic: true), seed: film.titleItemID,
                        fitBackdrop: true).id(film.id).transition(.opacity)
                }
                .overlay(alignment: .topTrailing) {
                    if films.count > 1 && type <= .large {
                        HStack(spacing: 0) {
                            Button {
                                manual = true
                                offset = (index + films.count - 1) % films.count
                            } label: {
                                Image(systemName: "chevron.left").frame(minWidth: 44, minHeight: 44)
                            }.accessibilityLabel("Previous highlight")
                            Text("\(index + 1)/\(films.count)").font(.caption.monospacedDigit())
                            Button {
                                manual = true
                                offset = (index + 1) % films.count
                            } label: {
                                Image(systemName: "chevron.right").frame(minWidth: 44, minHeight: 44)
                            }.accessibilityLabel("Next highlight").accessibilityIdentifier("highlight.next")
                        }.foregroundStyle(.white)
                            .buttonStyle(.plain)
                            .background(.black.opacity(0.55), in: Capsule()).padding(14)
                    }
                }
            #endif
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: index)
        .contextMenu { FilmActions(film: film) }
        .task(id: next.id) {
            guard films.count > 1, type <= .large else { return }
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, playback.choice == nil, let store = library.artwork else { return }
            _ = await store.image(ArtworkKey.images(for: next, cinematic: true))
        }
        .task(id: visible && rotate && !manual && !voiceOver && !reduceMotion && phase == .active && playback.choice == nil) {
            guard visible, type <= .large, rotate, !manual, !voiceOver, !reduceMotion, phase == .active, playback.choice == nil,
                films.count > 1
            else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(first.hasProgress && offset == 0 ? 30 : 12)) } catch { return }
                offset += 1
            }
        }
    }
}
