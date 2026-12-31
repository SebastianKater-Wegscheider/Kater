import MediaCore
import SwiftUI
#if os(iOS)
    import UIKit
#endif

enum ShelfRow: String, CaseIterable, Identifiable {
    case resume = "Continue Watching"
    case listening = "Audiobooks"
    case next = "Up Next"
    case live = "Live Now"
    case saved = "Watchlist"
    case picks = "For You"
    case movies = "New Movies"
    case shows = "New TV Shows"
    case episodes = "Recently Added Episodes"
    case history = "Recently Watched"
    var id: String { rawValue }
    // Keep the original raw value in saved row orders.
    var title: String { self == .live ? "Favourite Channels" : rawValue }

    static func ordered(_ setting: String, listening: Bool = false, mixedPhone: Bool = false) -> [Self] {
        var seen = Set<String>()
        var list = setting.split(separator: "|").compactMap { Self(rawValue: String($0)) }
        // Preserve every explicit preference. With no saved order, keep a
        // new choice near the top of mixed Home below the active sessions.
        if list.isEmpty && mixedPhone { list = [.resume, .listening, .picks, .movies, .shows] }
        // Place the new row alongside Continue Watching in an older saved order.
        if listening, !list.contains(.listening), let resume = list.firstIndex(of: .resume) {
            list.insert(.listening, at: resume + 1)
        }
        return (list + allCases).filter { row in
            if row == .listening && !listening { return false }
            return seen.insert(row.id).inserted
        }
    }
}

struct BrowseSettings: View {
    #if os(tvOS)
        @AppStorage("browse.topShelf") private var showShelf = false
        @Environment(\.tvShelfStatus) private var shelfStatus

        private var shelfHint: LocalizedStringKey {
            if library.profiles.count != 1 || library.profile.protected {
                return "Home Screen previews require one profile without a PIN."
            }
            guard showShelf else {
                return "Place Kater in the top row. Anyone can see your progress and suggestions. Requires a single profile without a PIN."
            }
            switch shelfStatus {
            case .preparing: return "Preparing Home Screen previews…"
            case .ready: return "Previews saved. Highlight Kater in the top row of the Apple TV Home Screen. Anyone can see these titles."
            case .empty: return "No movies or series available for preview. Check your saved media servers."
            case .unavailable: return "Could not save previews in shared storage. Try turning previews off and on again."
            }
        }
    #endif
    #if KATER_IOS15
    @EnvironmentObject private var library: Library
    #else
    @Environment(Library.self) private var library
    #endif
    @Environment(\.locale) private var locale
    @AppStorage("browse.hideSpoilers") private var hideSpoilers = false
    @AppStorage("browse.search") private var scope = SearchScope.all
    #if !KATER_IOS15
        @AppStorage(Destination.openOnKey) private var openOn = ""
        private var selection: Binding<String> {
            Binding {
                if openOn.isEmpty { return library.defaultTab.rawValue }
                if openOn == Destination.lastUsed { return openOn }
                return library.startTabs.first { $0.rawValue == openOn }?.rawValue ?? Destination.home.rawValue
            } set: { openOn = $0 }
        }
    #endif
    private var mixedPhone: Bool {
        #if os(iOS) && !KATER_IOS15
            library.usesMusicTabs && (!library.accounts.isEmpty || library.hasListening)
        #else
            false
        #endif
    }
    @AppStorage("browse.rows") private var order = ""
    @AppStorage("browse.rotate") private var rotate = true
    var body: some View {
        Form {
            #if os(tvOS)
                Section {
                    Toggle("Show Movies & Series on the Home Screen", isOn: $showShelf)
                        .accessibilityIdentifier("settings.topShelf")
                        .disabled(!showShelf && (library.profiles.count != 1 || library.profile.protected))
                } header: {
                    Text("Apple TV")
                } footer: {
                    Text(shelfHint)
                        .foregroundStyle(.white.opacity(0.90)).font(.callout)
                }
            #endif
            #if !KATER_IOS15
                Section {
                    Picker("Open on", selection: selection) {
                        Text("Home").tag(Destination.home.rawValue)
                        Text("Last Used Tab").tag(Destination.lastUsed)
                        ForEach(library.startTabs.filter { $0 != .home }) { tab in
                            let music = library.usesMusicTabs && tab == .listen
                            Text(music ? "Music" : LocalizedStringKey(tab.rawValue)).tag(tab.rawValue)
                        }
                    }
                    .accessibilityIdentifier("settings.openOn")
                } footer: {
                    Text("Only for this profile.")
                }
            #endif
            Section("Search") {
                Picker("Default Search Focus", selection: $scope) {
                    ForEach(SearchScope.allCases) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                }
            }
            Section {
                Toggle("Hide Spoilers", isOn: $hideSpoilers)
                    .accessibilityIdentifier("settings.hideSpoilers")
                Toggle("Rotate highlights", isOn: $rotate)
            } header: {
                Text("Home")
            }
            Section {
                let rows = ShelfRow.ordered(order, listening: library.hasListening, mixedPhone: mixedPhone)
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    HStack {
                        Text(LocalizedStringKey(row.title))
                        Spacer()
                        Button {
                            move(index, -1)
                        } label: {
                            Image(systemName: "chevron.up").frame(minWidth: 44, minHeight: 44)
                        }
                        .disabled(index == 0).accessibilityLabel("Move \(locale.label(row.title)) up")
                        Button {
                            move(index, 1)
                        } label: {
                            Image(systemName: "chevron.down").frame(minWidth: 44, minHeight: 44)
                        }
                        .disabled(index + 1 == rows.count).accessibilityLabel("Move \(locale.label(row.title)) down")
                    }
                    #if !os(tvOS)
                        .buttonStyle(.borderless)
                    #endif
                }
                Button("Restore Default Order") { order = "" }
            } header: {
                Text("Row Order")
            } footer: {
                Text("Empty rows stay hidden. For You uses the genres of your saved and watched titles on this device.")
            }
        }
        #if !os(tvOS)
            #if !KATER_IOS15
            .formStyle(.grouped)
            #endif
        #endif
        .navigationTitle("Home & Search")
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
    }
    private func move(_ source: Int, _ offset: Int) {
        let visible = ShelfRow.ordered(order, listening: library.hasListening, mixedPhone: mixedPhone)
        // Keep a previously positioned, now hidden listening row in its saved slot.
        var rows = visible
        if !library.hasListening, order.split(separator: "|").contains(Substring(ShelfRow.listening.rawValue)) {
            rows = ShelfRow.ordered(order, listening: true)
        }
        guard visible.indices.contains(source), visible.indices.contains(source + offset),
              let from = rows.firstIndex(of: visible[source]), let to = rows.firstIndex(of: visible[source + offset]) else { return }
        rows.swapAt(from, to)
        order = rows.map(\.rawValue).joined(separator: "|")
    }
}

struct FilmActions: View {
    @Environment(\.locale) private var locale
    #if KATER_IOS15
    @EnvironmentObject private var library: Library
    #else
    @Environment(Library.self) private var library
    #endif
    #if KATER_IOS15
    @EnvironmentObject private var playback: Playback
    #else
    @Environment(Playback.self) private var playback
    #endif
    let film: Film

    var body: some View {
        if let title = library.catalogue.title(for: film), let account = library.account(for: film) {
            let saved = library.isSaved(title)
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
            #if !KATER_IOS15
                SaveForLaterButton(film: film)
            #endif
            #if !os(tvOS) && !KATER_IOS15
                if let link = CatalogueLink(action: .open, connection: account.id, item: film.itemID) {
                    ShareLink(item: link.url) { Label("Share Local Link", systemImage: "link") }
                }
            #endif
            QueueActions(film: film)
            if let item = library.traktTitle(film) {
                TraktRating(session: library.trakt, title: item, episode: film.episode)
            }
            Button("Hide from This Profile") {
                for queued in playback.queue.items where queued.scopedTitleID == film.scopedTitleID {
                    playback.queue.remove(queued.id)
                }
                library.hide(film, hidden: true)
            }
            if library.isDismissed(film) {
                Button("Restore to Continue Watching") { library.dismiss(film, hidden: false) }
            } else if film.hasProgress || library.continueWatching.contains(where: { $0.scopedTitleID == film.scopedTitleID }) {
                Button("Remove from Continue Watching") { library.dismiss(film, hidden: true) }
                    .accessibilityIdentifier("resume.dismiss")
            }
            let action = locale.label(film.played == true ? "Mark as Unwatched" : "Mark as Watched")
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

#if !KATER_IOS15
/// One text treatment on every device. The background never dictates title size.
struct HeroTitle: View {
    @Environment(\.dynamicTypeSize) private var type
    let text: String
    var body: some View {
        Text(verbatim: text)
            #if os(tvOS)
                .font(type.isAccessibilitySize ? .largeTitle.bold() : .system(size: 76, weight: .bold))
            #else
                .font(type.isAccessibilitySize ? .headline : .largeTitle.bold())
            #endif
            .lineLimit(type.isAccessibilitySize ? nil : 2)
            .minimumScaleFactor(type.isAccessibilitySize ? 1 : 0.58)
            .accessibilityAddTraits(.isHeader)
    }
}

struct HighlightPages: View {
    let index: Int
    let count: Int
    let move: (Int) -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button { move(-1) } label: {
                Image(systemName: "chevron.left").frame(minWidth: 44, minHeight: 44)
            }.accessibilityLabel("Previous highlight")
            Text("\(index + 1)/\(count)").font(.caption.monospacedDigit())
                .accessibilityLabel("\(index + 1) of \(count)")
            Button { move(1) } label: {
                Image(systemName: "chevron.right").frame(minWidth: 44, minHeight: 44)
            }.accessibilityLabel("Next highlight").accessibilityIdentifier("highlight.next")
        }
        .fixedSize()
        .foregroundStyle(.white)
        .buttonStyle(.plain)
        .background(.black.opacity(0.55), in: Capsule())
    }
}

#if os(iOS)
    private struct HighlightDots: UIViewRepresentable {
        let index: Int
        let count: Int
        let select: (Int) -> Void

        @MainActor final class Coordinator: NSObject {
            var select: (Int) -> Void
            init(select: @escaping (Int) -> Void) { self.select = select }

            @objc func changed(_ sender: UIPageControl) { select(sender.currentPage) }
        }

        func makeCoordinator() -> Coordinator { Coordinator(select: select) }

        func makeUIView(context: Context) -> UIPageControl {
            let control = UIPageControl()
            control.backgroundStyle = .minimal
            control.pageIndicatorTintColor = .tertiaryLabel
            control.currentPageIndicatorTintColor = .label
            control.accessibilityIdentifier = "highlight.pages"
            control.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
            return control
        }

        func updateUIView(_ control: UIPageControl, context: Context) {
            context.coordinator.select = select
            control.numberOfPages = count
            control.currentPage = index
        }
    }
#endif

struct Highlights: View {
    @AppStorage("browse.hideSpoilers") private var hideSpoilers = false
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

    #if !os(tvOS)
        private func card(_ film: Film, pages: HighlightPages? = nil) -> some View {
            Hero(
                title: film.name, detail: film.subtitle,
                actionTitle: film.hasProgress ? locale.label("Resume") + "  " + film.position.timestamp : locale.label("Play"),
                action: { play(film) }, compact: compact, featured: film, pages: pages
            ) {
                LibraryImage(film: film, keys: ArtworkKey.images(for: film, cinematic: true, hideSpoilers: hideSpoilers), seed: film.titleItemID,
                    fitBackdrop: true).id(film.id).transition(.opacity)
            }
            .contextMenu { FilmActions(film: film) }
        }
    #endif

    #if os(iOS)
        private func carousel(_ films: [Film], index: Int) -> some View {
            VStack(spacing: 0) {
                if films.count == 1 || type.isAccessibilitySize {
                    // Let unlimited accessibility text determine the active card's height.
                    card(films[index])
                } else {
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: 0) {
                            ForEach(films.indices, id: \.self) { position in
                                card(films[position])
                                    .containerRelativeFrame(.horizontal)
                                    .accessibilityHidden(position != index)
                            }
                        }.scrollTargetLayout()
                    }
                    .scrollIndicators(.hidden)
                    .scrollTargetBehavior(.paging)
                    .scrollPosition(id: Binding<Int?>(
                        get: { index },
                        set: { if let page = $0, films.indices.contains(page) { offset = page } }
                    ), anchor: .center)
                    .onScrollPhaseChange { _, phase in
                        if phase == .interacting { manual = true }
                    }
                }
                if films.count > 1 {
                    HighlightDots(index: index, count: films.count) { page in
                        manual = true
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) { offset = page }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(height: 44)
                }
            }
        }
    #endif

    var body: some View {
        let candidates = library.discovery.recommendations + library.catalogue.recentlyAdded
        let films =
            [first]
            + candidates.filter { $0.itemID != first.titleItemID && !library.isDismissed($0.suggested) }
            .reduce(into: [Film]()) { result, title in
                if result.count < 4 && !result.contains(where: { $0.titleItemID == title.itemID }) {
                    result.append(title.suggested)
                }
            }
        let index = offset % films.count
        let next = films[(index + 1) % films.count]
        Group {
            #if os(iOS)
                carousel(films, index: index)
            #else
                let film = films[index]
                let move: (Int) -> Void = { change in
                    manual = true
                    offset = (index + films.count + change) % films.count
                }
                #if os(tvOS)
                    TVStage(film: film, title: library.catalogue.title(for: film), play: play) {
                        if films.count > 1 {
                            TVPages(index: index, count: films.count, move: move)
                        }
                    }
                    .contextMenu { FilmActions(film: film) }
                #else
                    card(film, pages: films.count > 1 && type <= .large
                        ? HighlightPages(index: index, count: films.count, move: move) : nil)
                #endif
            #endif
        }
        .onScrollVisibilityChange(threshold: 0.6) { visible = $0 }
        #if !os(iOS)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: index)
        #endif
        .task(id: visible ? next.id : nil) {
            guard visible, films.count > 1, type <= .large else { return }
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, playback.choice == nil, let store = library.artwork(for: next) else { return }
            _ = await store.image(ArtworkKey.images(for: next, cinematic: true))
        }
        .task(id: visible && rotate && !manual && !voiceOver && !reduceMotion && phase == .active
            && playback.choice == nil && type <= .large ? films.count : 0) {
            guard visible, type <= .large, rotate, !manual, !voiceOver, !reduceMotion, phase == .active, playback.choice == nil,
                films.count > 1
            else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(first.hasProgress && offset == 0 ? 30 : 12)) } catch { return }
                let target = (offset + 1) % films.count
                // Don't animate a rewind through all the intervening cards.
                withAnimation(target == 0 ? nil : .easeInOut(duration: 0.35)) { offset = target }
            }
        }
    }
}
#endif

#if os(iOS) && !KATER_IOS15
    /// The cover opens the title. A direct playback action belongs on the resume row.
    struct HomeBackdrop: View {
        let title: Catalogue.Title
        @Environment(\.locale) private var locale
        @Environment(\.dynamicTypeSize) private var type
        @Environment(\.colorSchemeContrast) private var contrast
        @AppStorage("browse.hideSpoilers") private var hideSpoilers = false

        private var detail: String {
            if title.series { return locale.detail(title) }
            return [locale.label("Movie"), title.year.map(String.init)].compactMap { $0 }.joined(separator: " · ")
        }

        private var artwork: some View {
            let film = title.artwork
            return LibraryImage(film: film, keys: ArtworkKey.images(for: film, cinematic: true, hideSpoilers: hideSpoilers),
                                seed: film.titleItemID, symbol: title.series ? "tv" : "film", fitBackdrop: true)
                .aspectRatio(16 / 9, contentMode: .fit)
        }

        var body: some View {
            NavigationLink(value: TitleRoute(id: title.id)) {
                if type > .xLarge {
                    VStack(alignment: .leading, spacing: 6) {
                        artwork.clipShape(RoundedRectangle(cornerRadius: 16))
                        Text(title.name).font(.title3.bold()).lineLimit(3, reservesSpace: false)
                        Text(detail).font(.subheadline).foregroundStyle(.secondary)
                    }
                } else {
                    artwork
                        .overlay {
                            LinearGradient(stops: [
                                .init(color: .clear, location: 0.18),
                                .init(color: .black.opacity(contrast == .increased ? 0.88 : 0.65), location: 0.73),
                                .init(color: .black.opacity(0.86), location: 1),
                            ], startPoint: .top, endPoint: .bottom)
                        }
                        .overlay(alignment: .bottomLeading) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(title.name).font(.title2.bold()).lineLimit(2)
                                Text(detail).font(.subheadline).lineLimit(1)
                            }
                            .foregroundStyle(.white).padding(16)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                }
            }
            .buttonStyle(.plain)
            .multilineTextAlignment(.leading)
            .accessibilityLabel(title.name)
            .accessibilityValue(detail)
            .contextMenu { FilmActions(film: title.suggested) }
        }
    }
#endif
